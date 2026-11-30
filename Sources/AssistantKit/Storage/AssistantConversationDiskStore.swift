//
//  AssistantConversationDiskStore.swift
//  AssistantKit
//
//  Two-tier atomic disk persistence (index.json + per-conversation JSON) with
//  background full-text search across titles, summaries, messages, tool reasons,
//  and targets.
//

import Foundation

public nonisolated final class AssistantConversationDiskStore: @unchecked Sendable {
    private let baseDirectory: URL
    private let conversationsDirectory: URL
    private let indexURL: URL
    private let ioQueue: DispatchQueue
    private let searchQueue: DispatchQueue
    private let stateLock = NSLock()
    private var pendingIndexWork: DispatchWorkItem?
    private var latestIndexSnapshot: [AssistantConversation]?

    public init(
        baseDirectory: URL? = nil,
        directoryName: String = "AssistantKit",
        storageNamespace: String = AssistantConfiguration.default.storageNamespace
    ) {
        let base: URL
        if let baseDirectory {
            base = baseDirectory
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let bundleID = Bundle.main.bundleIdentifier ?? storageNamespace
            base = support
                .appendingPathComponent(bundleID, isDirectory: true)
                .appendingPathComponent(directoryName, isDirectory: true)
        }
        self.baseDirectory = base
        self.conversationsDirectory = base.appendingPathComponent("conversations", isDirectory: true)
        self.indexURL = base.appendingPathComponent("index.json")
        self.ioQueue = DispatchQueue(label: "\(storageNamespace).disk", qos: .utility)
        self.searchQueue = DispatchQueue(label: "\(storageNamespace).disk.search", qos: .utility, attributes: .concurrent)
        try? FileManager.default.createDirectory(at: conversationsDirectory, withIntermediateDirectories: true)
    }

    private func messagesURL(for id: UUID) -> URL {
        conversationsDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    public func loadIndex() -> [AssistantConversation] {
        ioQueue.sync {
            guard let data = try? Data(contentsOf: indexURL) else { return [] }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode([AssistantConversation].self, from: data)) ?? []
        }
    }

    public func saveIndex(_ conversations: [AssistantConversation], immediate: Bool = false) {
        stateLock.lock()
        latestIndexSnapshot = conversations
        pendingIndexWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let snapshot = self.latestIndexSnapshot
            self.latestIndexSnapshot = nil
            self.pendingIndexWork = nil
            self.stateLock.unlock()
            guard let snapshot else { return }
            try? FileManager.default.createDirectory(at: self.conversationsDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(snapshot) else { return }
            try? data.write(to: self.indexURL, options: .atomic)
        }
        pendingIndexWork = work
        stateLock.unlock()

        if immediate {
            ioQueue.async(execute: work)
        } else {
            ioQueue.asyncAfter(deadline: .now() + .milliseconds(200), execute: work)
        }
    }

    public func loadMessages(for id: UUID) -> [AssistantChatMessage] {
        ioQueue.sync {
            let url = messagesURL(for: id)
            guard let data = try? Data(contentsOf: url) else { return [] }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode([AssistantChatMessage].self, from: data)) ?? []
        }
    }

    /// Loads conversation messages asynchronously on the disk queue without blocking the caller thread.
    public func loadMessagesAsync(for id: UUID) async -> [AssistantChatMessage] {
        let url = messagesURL(for: id)
        return await withCheckedContinuation { continuation in
            ioQueue.async {
                guard let data = try? Data(contentsOf: url) else {
                    continuation.resume(returning: [])
                    return
                }
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let decoded = (try? decoder.decode([AssistantChatMessage].self, from: data)) ?? []
                continuation.resume(returning: decoded)
            }
        }
    }

    public func saveMessages(_ messages: [AssistantChatMessage], for id: UUID) {
        let url = messagesURL(for: id)
        ioQueue.async { [conversationsDirectory] in
            try? FileManager.default.createDirectory(at: conversationsDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(messages) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    public func deleteMessages(for id: UUID) {
        let url = messagesURL(for: id)
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    public func eraseAll() {
        stateLock.lock()
        pendingIndexWork?.cancel()
        pendingIndexWork = nil
        latestIndexSnapshot = nil
        stateLock.unlock()
        ioQueue.async { [indexURL, conversationsDirectory] in
            try? FileManager.default.removeItem(at: indexURL)
            try? FileManager.default.removeItem(at: conversationsDirectory)
            try? FileManager.default.createDirectory(at: conversationsDirectory, withIntermediateDirectories: true)
        }
    }

    /// Searches titles, previews, summaries, message prose, tool names, reasons, and targets
    /// on a dedicated concurrent queue so searches never stall active conversation reads or writes.
    public func matchingConversationIDs(query: String, in conversations: [AssistantConversation]) async -> Set<UUID> {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return Set(conversations.map(\.id)) }
        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)

        return await withCheckedContinuation { continuation in
            searchQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: [])
                    return
                }
                var matches = Set<UUID>()
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601

                for conv in conversations {
                    let meta = "\(conv.title) \(conv.lastMessagePreview) \(conv.summary ?? "")".lowercased()
                    if tokens.allSatisfy({ meta.contains($0) }) {
                        matches.insert(conv.id)
                        continue
                    }
                    let url = self.messagesURL(for: conv.id)
                    if let data = try? Data(contentsOf: url),
                       let msgs = try? decoder.decode([AssistantChatMessage].self, from: data)
                    {
                        let haystack = msgs.map {
                            "\($0.text) \($0.toolExecution?.toolName ?? "") \($0.toolExecution?.reason ?? "") \($0.toolExecution?.targets.joined(separator: " ") ?? "")"
                        }
                        .joined(separator: "\n")
                        .lowercased()
                        if tokens.allSatisfy({ haystack.contains($0) }) {
                            matches.insert(conv.id)
                        }
                    }
                }
                continuation.resume(returning: matches)
            }
        }
    }
}
