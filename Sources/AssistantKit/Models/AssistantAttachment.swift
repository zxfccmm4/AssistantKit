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
        case audio
        /// File produced by a tool/script and attached to the conversation for preview/export.
        /// Never replayed back to the model on subsequent turns to preserve prompt caching and context budget.
        case generatedFile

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
            case "audio":
                self = .audio
            case "generatedFile":
                self = .generatedFile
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
    /// Optional binary audio payload (WAV/MP3 data for audio attachments).
    public var audioData: Data?
    /// Optional binary payload for `.generatedFile` attachments (externalized to sidecar on disk).
    public var fileData: Data?
    /// Short audio format token expected by LLM `input_audio` payloads (e.g. "wav", "mp3").
    public var audioFormat: String?
    /// Optional duration of audio attachments in seconds.
    public var audioDuration: TimeInterval?
    /// MIME type for image, audio, or generated file attachments (e.g. "image/png", "text/html").
    public var mimeType: String?
    /// Optional badge metadata (e.g. source name or line/redaction summary).
    public var subtitle: String?
    /// Optional system image override for custom snapshot kinds.
    public var iconName: String?
    /// Internal sidecar blob relative path written by `AssistantConversationDiskStore`
    /// so binary image payloads stay out of conversation JSON files.
    public var blobFileName: String?
    /// Internal sidecar preview blob relative path written by `AssistantConversationDiskStore`.
    public var previewBlobFileName: String?
    /// Internal sidecar audio blob relative path written by `AssistantConversationDiskStore`.
    public var audioBlobFileName: String?
    /// Internal sidecar file blob relative path written by `AssistantConversationDiskStore`.
    public var fileBlobFileName: String?

    public init(
        id: UUID = UUID(),
        kind: Kind,
        name: String,
        textContent: String = "",
        imageData: Data? = nil,
        previewImageData: Data? = nil,
        audioData: Data? = nil,
        fileData: Data? = nil,
        audioFormat: String? = nil,
        audioDuration: TimeInterval? = nil,
        mimeType: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        blobFileName: String? = nil,
        previewBlobFileName: String? = nil,
        audioBlobFileName: String? = nil,
        fileBlobFileName: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.textContent = textContent
        self.imageData = imageData
        self.previewImageData = previewImageData
        self.audioData = audioData
        self.fileData = fileData
        self.audioFormat = audioFormat
        self.audioDuration = audioDuration
        self.mimeType = mimeType
        self.subtitle = subtitle
        self.iconName = iconName
        self.blobFileName = blobFileName
        self.previewBlobFileName = previewBlobFileName
        self.audioBlobFileName = audioBlobFileName
        self.fileBlobFileName = fileBlobFileName
    }

    /// True when this image attachment has no text fallback and requires a vision-capable model.
    public var requiresVisualInput: Bool {
        kind == .image && textContent.allSatisfy(\.isWhitespace)
    }

    /// True when this audio attachment has no text fallback and requires an audio-capable model.
    public var requiresAuditoryInput: Bool {
        kind == .audio && textContent.allSatisfy(\.isWhitespace)
    }

    /// True when this attachment is an HTML document suitable for sandboxed web preview.
    public var isWebPreviewableHTML: Bool {
        let lowerMime = mimeType?.lowercased() ?? ""
        if lowerMime.contains("text/html") || lowerMime.contains("application/xhtml") {
            return true
        }
        let lowerName = name.lowercased()
        return lowerName.hasSuffix(".html") || lowerName.hasSuffix(".htm")
    }

    /// Resolves raw bytes for `.generatedFile` attachments (binary `fileData` or UTF-8 `textContent`).
    public var resolvedGeneratedFileData: Data? {
        if let fileData, !fileData.isEmpty { return fileData }
        if !textContent.isEmpty { return Data(textContent.utf8) }
        return nil
    }

    /// Creates a `.generatedFile` attachment owned by the conversation (not replayed to models).
    public static func makeGeneratedFile(
        name: String,
        data: Data,
        mimeType: String? = nil,
        subtitle: String? = nil
    ) -> AssistantAttachment {
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = resolvedName.isEmpty ? "output.txt" : resolvedName
        let formattedSize = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        let effectiveMime = mimeType ?? inferredMIMEType(for: safeName)
        let isHTML = effectiveMime.lowercased().contains("html")
        return AssistantAttachment(
            kind: .generatedFile,
            name: safeName,
            textContent: "",
            fileData: data,
            mimeType: effectiveMime,
            subtitle: subtitle ?? formattedSize,
            iconName: isHTML ? "safari" : "doc.badge.gearshape"
        )
    }

    private static func inferredMIMEType(for fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return "text/html"
        case "json": return "application/json"
        case "csv": return "text/csv"
        case "md", "markdown": return "text/markdown"
        case "svg": return "image/svg+xml"
        case "xml": return "application/xml"
        case "pdf": return "application/pdf"
        case "txt", "log": return "text/plain"
        default: return "application/octet-stream"
        }
    }

    /// Creates a `.textFile` attachment from large pasted text.
    public static func makePastedTextAttachment(_ text: String, name: String? = nil) -> AssistantAttachment {
        var lines = 1
        var chars = 0
        for ch in text {
            chars += 1
            if ch.isNewline {
                lines += 1
            }
        }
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
        case .audio: "waveform"
        case .generatedFile: isWebPreviewableHTML ? "safari" : "doc.badge.gearshape"
        }
    }

    /// Formats a text/context attachment into a fenced block for LLM prompt injection.
    public func formattedPromptBlock() -> String {
        guard kind != .generatedFile else { return "" }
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
        case .audio:
            return "[Audio Transcript: \(label)]\n```\n\(trimmed)\n```"
        case .generatedFile:
            return ""
        }
    }
}
