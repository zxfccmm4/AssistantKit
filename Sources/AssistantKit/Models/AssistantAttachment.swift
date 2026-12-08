//
//  AssistantAttachment.swift
//  AssistantKit
//
//  First-class composer and message attachments (context snippets, text/log
//  files, and images).
//

import Foundation

public nonisolated struct AssistantAttachment: Identifiable, Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Equatable, Hashable, Sendable {
        case contextSnapshot
        case textFile
        case image

        /// Backward-compatible alias for terminal/context snapshot attachments.
        public static let terminalSnapshot: Kind = .contextSnapshot

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            switch raw {
            case "contextSnapshot", "terminalSnapshot":
                self = .contextSnapshot
            case "textFile":
                self = .textFile
            case "image":
                self = .image
            default:
                self = .textFile
            }
        }
    }

    public let id: UUID
    public var kind: Kind
    public var name: String
    /// Plain text representation (context capture, log/code file content, etc.).
    public var textContent: String
    /// Optional binary payload (PNG/JPEG data for image attachments).
    public var imageData: Data?
    /// Optional lightweight thumbnail JPEG data for fast attachment chip rendering.
    public var previewImageData: Data?
    /// MIME type for image attachments (e.g. "image/png", "image/jpeg").
    public var mimeType: String?
    /// Optional badge metadata (e.g. source name or line/redaction summary).
    public var subtitle: String?
    /// Optional system image override for custom snapshot kinds.
    public var iconName: String?

    public init(
        id: UUID = UUID(),
        kind: Kind,
        name: String,
        textContent: String = "",
        imageData: Data? = nil,
        previewImageData: Data? = nil,
        mimeType: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.textContent = textContent
        self.imageData = imageData
        self.previewImageData = previewImageData
        self.mimeType = mimeType
        self.subtitle = subtitle
        self.iconName = iconName
    }

    /// True when this image attachment has no text fallback and requires a vision-capable model.
    public var requiresVisualInput: Bool {
        kind == .image && textContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Creates a `.textFile` attachment from large pasted text.
    public static func makePastedTextAttachment(_ text: String, name: String? = nil) -> AssistantAttachment {
        let lines = text.components(separatedBy: .newlines).count
        let chars = text.count
        let title = name ?? String(localized: "Pasted Text.txt", bundle: .module)
        let subtitle = String(localized: "\(lines) lines · \(chars) chars", bundle: .module)
        return AssistantAttachment(
            kind: .textFile,
            name: title,
            textContent: text,
            subtitle: subtitle
        )
    }

    public var systemImage: String {
        if let iconName, !iconName.isEmpty {
            return iconName
        }
        return switch kind {
        case .contextSnapshot: "text.viewfinder"
        case .textFile: "doc.text"
        case .image: "photo"
        }
    }

    /// Formats a text/context attachment into a fenced block for LLM prompt injection.
    public func formattedPromptBlock() -> String {
        let trimmed = textContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let label = subtitle.map { "\($0) · \(name)" } ?? name
        switch kind {
        case .contextSnapshot:
            return "[Context Output: \(label)]\n```\n\(trimmed)\n```"
        case .textFile:
            return "[File: \(label)]\n```\n\(trimmed)\n```"
        case .image:
            return "[Image: \(label)]"
        }
    }
}
