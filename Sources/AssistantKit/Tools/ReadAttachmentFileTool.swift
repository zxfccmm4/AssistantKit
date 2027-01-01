//
//  ReadAttachmentFileTool.swift
//  AssistantKit
//
//  Read-only built-in tool exposing line-range reads over truncated `.textFile`
//  attachments whose full originals are stored with the conversation.
//

import Foundation

public final class ReadAttachmentFileTool: AssistantTool, @unchecked Sendable {
    public static let maxLinesPerRead = 400
    public static let maxCharsPerRead = 40_000
    public static let defaultGroupID = "attachments"

    public let functionName = "read_attachment_file"
    public let displayName = String(localized: "Read Attachment File", bundle: .module)
    public let activeStatusText = String(localized: "Reading attachment…", bundle: .module)
    public let systemImage = "doc.text.magnifyingglass"
    public let groupID: String = defaultGroupID
    public let access: AssistantToolAccess = .readOnly
    public let argumentOrder = ["reason", "attachment", "start_line", "end_line"]

    public let schema = LLMToolSchema(
        name: "read_attachment_file",
        description: "List or read line ranges from full original text files attached to this conversation that were truncated inline.",
        inputSchema: [
            "type": "object",
            "properties": [
                "attachment": [
                    "type": "string",
                    "description": "Attachment id or file name. Omit to list available full text files.",
                ],
                "start_line": [
                    "type": "integer",
                    "description": "1-indexed first line to read (default: 1).",
                ],
                "end_line": [
                    "type": "integer",
                    "description": "1-indexed inclusive last line to read (capped at 400 lines per call).",
                ],
            ],
        ]
    )

    private let loadAttachments: @MainActor @Sendable () -> [AssistantAttachment]

    public init(loadAttachments: @escaping @MainActor @Sendable () -> [AssistantAttachment]) {
        self.loadAttachments = loadAttachments
    }

    public func execute(
        _ arguments: AssistantToolArguments,
        context _: AssistantToolContext
    ) async throws -> AssistantToolOutput {
        let json = arguments.decodedJSONValue()
        let query = json["attachment"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let startRaw = json["start_line"]?.int ?? 1
        let endRaw = json["end_line"]?.int

        let available = await MainActor.run {
            loadAttachments().filter(\.hasTruncatedOriginal)
        }

        guard !available.isEmpty else {
            return AssistantToolOutput(text: "No truncated text attachments with saved originals are available in this conversation.", isError: false)
        }

        if query.isEmpty {
            let listing = available.map { att -> String in
                let lines = att.totalLines.map { "\($0) lines" } ?? "unknown lines"
                let bytes = att.originalByteCount.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "unknown size"
                return "- \(att.name) (id: \(att.id.uuidString), \(lines), \(bytes))"
            }.joined(separator: "\n")
            return AssistantToolOutput(text: "Available full text attachments:\n\(listing)", isError: false)
        }

        guard let match = Self.findAttachment(query: query, in: available) else {
            let names = available.map { "\($0.name) (\($0.id.uuidString))" }.joined(separator: ", ")
            return AssistantToolOutput(text: "Attachment not found: \(query). Available: \(names)", isError: true)
        }

        guard let data = match.resolvedFullTextData else {
            return AssistantToolOutput(text: "The full original data for \"\(match.name)\" is no longer available.", isError: true)
        }

        let sliced = await Task.detached(priority: .userInitiated) {
            Self.sliceLines(
                data: data,
                fileName: match.name,
                startLine: startRaw,
                endLine: endRaw
            )
        }.value
        return AssistantToolOutput(text: sliced, isError: false, targets: [match.name])
    }

    private static func findAttachment(query: String, in list: [AssistantAttachment]) -> AssistantAttachment? {
        if let uuid = UUID(uuidString: query),
           let byID = list.first(where: { $0.id == uuid })
        {
            return byID
        }
        let lower = query.lowercased()
        if let exact = list.last(where: { $0.name.lowercased() == lower }) {
            return exact
        }
        return list.last(where: { $0.name.lowercased().contains(lower) })
    }

    nonisolated static func sliceLines(
        data: Data,
        fileName: String,
        startLine: Int,
        endLine: Int?,
        maxLines: Int = maxLinesPerRead,
        maxChars: Int = maxCharsPerRead
    ) -> String {
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let total = max(1, lines.count)
        let clampedStart = min(max(1, startLine), total)
        let requestedEnd = endLine.map { min(max(clampedStart, $0), total) } ?? min(total, clampedStart + maxLines - 1)
        let clampedEnd = min(requestedEnd, clampedStart + maxLines - 1)

        var out: [String] = []
        out.reserveCapacity(clampedEnd - clampedStart + 2)
        var usedChars = 0
        var lastIncluded = clampedStart - 1

        for lineNo in clampedStart ... clampedEnd {
            let lineText = "\(lineNo): \(lines[lineNo - 1])"
            if !out.isEmpty, usedChars + lineText.count + 1 > maxChars {
                break
            }
            if out.isEmpty, lineText.count > maxChars {
                out.append(String(lineText.prefix(maxChars)) + "…")
                lastIncluded = lineNo
                break
            }
            out.append(lineText)
            usedChars += lineText.count + 1
            lastIncluded = lineNo
        }

        let header = "[\(fileName) lines \(clampedStart)-\(lastIncluded) of \(total)]"
        let footer = lastIncluded < total
            ? "\n[More lines remain: call again with start_line=\(lastIncluded + 1)]"
            : ""
        return header + "\n" + out.joined(separator: "\n") + footer
    }
}
