//
//  AssistantBranchTree.swift
//  AssistantKit
//
//  Non-destructive downstream conversation branch tree and portable single-file
//  conversation archive (`.assistantconv`). Keeps the active linear
//  `[AssistantChatMessage]` array as the fast runtime & search representation
//  while preserving full sibling subtrees across Retry, Regenerate, and Edit.
//

import Foundation

// MARK: - Branch Tree Data Model

public nonisolated struct AssistantBranchChoice: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let nodeID: UUID
    public let index: Int
    public let totalCount: Int
    public let previewText: String
    public let createdAt: Date

    public init(nodeID: UUID, index: Int, totalCount: Int, previewText: String, createdAt: Date) {
        self.id = nodeID
        self.nodeID = nodeID
        self.index = index
        self.totalCount = totalCount
        self.previewText = previewText
        self.createdAt = createdAt
    }
}

public nonisolated struct AssistantBranchNode: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var parentID: UUID?
    public var message: AssistantChatMessage
    public var childIDs: [UUID]
    /// Preferred child branch when walking downward from this node.
    public var selectedChildID: UUID?
    public var createdAt: Date

    public init(
        id: UUID,
        parentID: UUID?,
        message: AssistantChatMessage,
        childIDs: [UUID] = [],
        selectedChildID: UUID? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.parentID = parentID
        self.message = message
        self.childIDs = childIDs
        self.selectedChildID = selectedChildID
        self.createdAt = createdAt
    }
}

public nonisolated struct AssistantConversationBranchTree: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var rootIDs: [UUID]
    public var selectedRootID: UUID?
    public var nodes: [UUID: AssistantBranchNode]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        rootIDs: [UUID] = [],
        selectedRootID: UUID? = nil,
        nodes: [UUID: AssistantBranchNode] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.rootIDs = rootIDs
        self.selectedRootID = selectedRootID
        self.nodes = nodes
    }

    public var isEmpty: Bool {
        nodes.isEmpty
    }

    /// True only when at least one fork exists (multiple roots or any node with >1 child).
    public var hasBranches: Bool {
        if rootIDs.count > 1 { return true }
        return nodes.values.contains { $0.childIDs.count > 1 }
    }

    /// Records the active linear message path into the tree, updating existing nodes
    /// in place and linking any new nodes without deleting sibling subtrees.
    public mutating func recordActivePath(_ messages: [AssistantChatMessage]) {
        guard !messages.isEmpty else { return }
        var parentID: UUID?
        for msg in messages {
            if var existing = nodes[msg.id] {
                existing.message = msg
                existing.parentID = parentID
                nodes[msg.id] = existing
            } else {
                nodes[msg.id] = AssistantBranchNode(
                    id: msg.id,
                    parentID: parentID,
                    message: msg,
                    createdAt: msg.timestamp
                )
            }
            if let pid = parentID {
                if var parent = nodes[pid] {
                    if !parent.childIDs.contains(msg.id) {
                        parent.childIDs.append(msg.id)
                    }
                    parent.selectedChildID = msg.id
                    nodes[pid] = parent
                }
            } else {
                if !rootIDs.contains(msg.id) {
                    rootIDs.append(msg.id)
                }
                selectedRootID = msg.id
            }
            parentID = msg.id
        }
    }

    /// Forks a sibling branch starting at the same parent as `existingSiblingID` (or
    /// explicitly under `parentID`) while keeping the old sibling and its entire
    /// downstream subtree untouched.
    public mutating func forkSibling(
        of existingSiblingID: UUID,
        with newMessage: AssistantChatMessage
    ) {
        let parentID = nodes[existingSiblingID]?.parentID
        let node = AssistantBranchNode(
            id: newMessage.id,
            parentID: parentID,
            message: newMessage,
            createdAt: newMessage.timestamp
        )
        nodes[newMessage.id] = node
        if let pid = parentID, var parent = nodes[pid] {
            if !parent.childIDs.contains(newMessage.id) {
                parent.childIDs.append(newMessage.id)
            }
            parent.selectedChildID = newMessage.id
            nodes[pid] = parent
        } else {
            if !rootIDs.contains(newMessage.id) {
                rootIDs.append(newMessage.id)
            }
            selectedRootID = newMessage.id
        }
    }

    /// Returns sibling branch choices for `messageID` when >1 sibling exists at that fork point.
    public func siblingChoices(for messageID: UUID) -> [AssistantBranchChoice] {
        guard let node = nodes[messageID] else { return [] }
        let siblingIDs: [UUID]
        if let pid = node.parentID {
            siblingIDs = nodes[pid]?.childIDs ?? []
        } else {
            siblingIDs = rootIDs
        }
        let validSiblings = siblingIDs.filter { nodes[$0] != nil }
        guard validSiblings.count > 1 else { return [] }
        return validSiblings.enumerated().compactMap { idx, sibID in
            guard let sib = nodes[sibID] else { return nil }
            let raw = sib.message.isPlaceholderText ? sib.message.trimmedReasoning : sib.message.trimmedText
            let preview = String(raw.replacingOccurrences(of: "\n", with: " ").prefix(80))
            return AssistantBranchChoice(
                nodeID: sibID,
                index: idx,
                totalCount: validSiblings.count,
                previewText: preview,
                createdAt: sib.createdAt
            )
        }
    }

    /// Selects `nodeID`, updates ancestor `selectedChildID` pointers up to the root,
    /// and returns the full linear message path descending along each node's selected child.
    @discardableResult
    public mutating func selectBranch(nodeID: UUID) -> [AssistantChatMessage]? {
        guard nodes[nodeID] != nil else { return nil }

        // Walk upward to pin this choice along its ancestor chain (cycle-safe).
        var cursor: UUID? = nodeID
        var visited = Set<UUID>()
        while let currentID = cursor, visited.insert(currentID).inserted, let current = nodes[currentID] {
            if let pid = current.parentID, var parent = nodes[pid] {
                if !parent.childIDs.contains(currentID) {
                    parent.childIDs.append(currentID)
                }
                parent.selectedChildID = currentID
                nodes[pid] = parent
                cursor = pid
            } else {
                if !rootIDs.contains(currentID) {
                    rootIDs.append(currentID)
                }
                selectedRootID = currentID
                break
            }
        }

        return activePath()
    }

    /// Walks from the selected root through each node's selected child (cycle-safe).
    public func activePath() -> [AssistantChatMessage] {
        guard let startID = selectedRootID.flatMap({ nodes[$0] != nil ? $0 : nil }) ?? rootIDs.first(where: { nodes[$0] != nil }) else {
            return []
        }
        var result: [AssistantChatMessage] = []
        var visited = Set<UUID>()
        var cursor: UUID? = startID
        while let currentID = cursor, visited.insert(currentID).inserted, let node = nodes[currentID] {
            result.append(node.message)
            if let selected = node.selectedChildID, nodes[selected] != nil {
                cursor = selected
            } else {
                cursor = node.childIDs.last(where: { nodes[$0] != nil })
            }
        }
        return result
    }

    /// Collects all unique messages stored across every branch in this tree.
    public func allMessages() -> [AssistantChatMessage] {
        Array(nodes.values.map(\.message))
    }

    /// Non-destructively merges another tree into `self`, keeping all sibling branches from both sides.
    public mutating func merge(with other: AssistantConversationBranchTree) {
        for rootID in other.rootIDs where !rootIDs.contains(rootID) {
            rootIDs.append(rootID)
        }
        for (id, incoming) in other.nodes {
            if var existing = nodes[id] {
                for childID in incoming.childIDs where !existing.childIDs.contains(childID) {
                    existing.childIDs.append(childID)
                }
                if existing.selectedChildID == nil {
                    existing.selectedChildID = incoming.selectedChildID
                }
                if incoming.message.timestamp > existing.message.timestamp {
                    existing.message = incoming.message
                }
                nodes[id] = existing
            } else {
                nodes[id] = incoming
            }
        }
        if selectedRootID == nil {
            selectedRootID = other.selectedRootID ?? rootIDs.first
        }
    }
}

// MARK: - Portable Single-File Conversation Archive (.assistantconv)

public nonisolated struct AssistantConversationArchive: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let fileExtension = "assistantconv"

    public var schemaVersion: Int
    public var exportedAt: Date
    public var conversation: AssistantConversation
    public var activeMessages: [AssistantChatMessage]
    public var branchTree: AssistantConversationBranchTree

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        exportedAt: Date = Date(),
        conversation: AssistantConversation,
        activeMessages: [AssistantChatMessage],
        branchTree: AssistantConversationBranchTree
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.conversation = conversation
        self.activeMessages = activeMessages
        self.branchTree = branchTree
    }

    public func encodeJSON(pretty: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decodeJSON(_ data: Data) throws -> AssistantConversationArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(AssistantConversationArchive.self, from: data)
    }
}
