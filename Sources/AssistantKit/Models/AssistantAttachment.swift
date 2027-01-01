//
//  AssistantAttachment.swift
//  AssistantKit
//
//  First-class composer and message attachments (context snippets, text/log
//  files, and images).
//

import Foundation

public nonisolated enum AssistantTextAttachmentError: LocalizedError, Equatable, Sendable {
    case textTooLong(byteCount: Int64, maxBytes: Int64)
    case unreadable

    public var errorDescription: String? {
        switch self {
        case let .textTooLong(byteCount, maxBytes):
            let actual = ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
            let limit = ByteCountFormatter.string(fromByteCount: maxBytes, countStyle: .file)
            return String(
                localized: "Text file is too large (\(actual)). Maximum supported size is \(limit).",
                bundle: .module
            )
        case .unreadable:
            return String(localized: "Unable to read text file.", bundle: .module)
        }
    }
}

public nonisolated struct AssistantAttachment: Identifiable, Codable, Equatable, Hashable, Sendable {
    /// Maximum accepted UTF-8 byte size for a user text attachment (32 MB).
    public static let maxTextAttachmentBytes = 32 * 1024 * 1024
    /// Inline text thresholds: files exceeding either limit are head/tail trimmed inline while saving the full original.
    public static let maxInlineTextLines = 200
    public static let maxInlineTextCharacters = 65_535
    public static let truncatedExcerptEdgeLines = 100
    public static let truncatedExcerptEdgeCharacters = 30_000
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
    /// True when `textContent` holds a head/tail excerpt and the full original is stored in `fileData` / `fileBlobFileName`.
    public var isTruncated: Bool
    /// Original line count for truncated `.textFile` attachments.
    public var totalLines: Int?
    /// Original character count for truncated `.textFile` attachments.
    public var totalCharacters: Int?
    /// Original UTF-8 byte count for truncated `.textFile` attachments.
    public var originalByteCount: Int64?

    private enum CodingKeys: String, CodingKey {
        case id, kind, name, textContent
        case imageData, previewImageData, audioData, fileData
        case audioFormat, audioDuration, mimeType, subtitle, iconName
        case blobFileName, previewBlobFileName, audioBlobFileName, fileBlobFileName
        case isTruncated, totalLines, totalCharacters, originalByteCount
    }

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
        fileBlobFileName: String? = nil,
        isTruncated: Bool = false,
        totalLines: Int? = nil,
        totalCharacters: Int? = nil,
        originalByteCount: Int64? = nil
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
        self.isTruncated = isTruncated
        self.totalLines = totalLines
        self.totalCharacters = totalCharacters
        self.originalByteCount = originalByteCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(Kind.self, forKey: .kind)
        name = try c.decode(String.self, forKey: .name)
        textContent = try c.decodeIfPresent(String.self, forKey: .textContent) ?? ""
        imageData = try c.decodeIfPresent(Data.self, forKey: .imageData)
        previewImageData = try c.decodeIfPresent(Data.self, forKey: .previewImageData)
        audioData = try c.decodeIfPresent(Data.self, forKey: .audioData)
        fileData = try c.decodeIfPresent(Data.self, forKey: .fileData)
        audioFormat = try c.decodeIfPresent(String.self, forKey: .audioFormat)
        audioDuration = try c.decodeIfPresent(TimeInterval.self, forKey: .audioDuration)
        mimeType = try c.decodeIfPresent(String.self, forKey: .mimeType)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        iconName = try c.decodeIfPresent(String.self, forKey: .iconName)
        blobFileName = try c.decodeIfPresent(String.self, forKey: .blobFileName)
        previewBlobFileName = try c.decodeIfPresent(String.self, forKey: .previewBlobFileName)
        audioBlobFileName = try c.decodeIfPresent(String.self, forKey: .audioBlobFileName)
        fileBlobFileName = try c.decodeIfPresent(String.self, forKey: .fileBlobFileName)
        isTruncated = try c.decodeIfPresent(Bool.self, forKey: .isTruncated) ?? false
        totalLines = try c.decodeIfPresent(Int.self, forKey: .totalLines)
        totalCharacters = try c.decodeIfPresent(Int.self, forKey: .totalCharacters)
        originalByteCount = try c.decodeIfPresent(Int64.self, forKey: .originalByteCount)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(name, forKey: .name)
        try c.encode(textContent, forKey: .textContent)
        try c.encodeIfPresent(imageData, forKey: .imageData)
        try c.encodeIfPresent(previewImageData, forKey: .previewImageData)
        try c.encodeIfPresent(audioData, forKey: .audioData)
        try c.encodeIfPresent(fileData, forKey: .fileData)
        try c.encodeIfPresent(audioFormat, forKey: .audioFormat)
        try c.encodeIfPresent(audioDuration, forKey: .audioDuration)
        try c.encodeIfPresent(mimeType, forKey: .mimeType)
        try c.encodeIfPresent(subtitle, forKey: .subtitle)
        try c.encodeIfPresent(iconName, forKey: .iconName)
        try c.encodeIfPresent(blobFileName, forKey: .blobFileName)
        try c.encodeIfPresent(previewBlobFileName, forKey: .previewBlobFileName)
        try c.encodeIfPresent(audioBlobFileName, forKey: .audioBlobFileName)
        try c.encodeIfPresent(fileBlobFileName, forKey: .fileBlobFileName)
        if isTruncated { try c.encode(true, forKey: .isTruncated) }
        try c.encodeIfPresent(totalLines, forKey: .totalLines)
        try c.encodeIfPresent(totalCharacters, forKey: .totalCharacters)
        try c.encodeIfPresent(originalByteCount, forKey: .originalByteCount)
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

    /// True when this `.textFile` attachment was truncated inline and still holds a saved full original.
    public var hasTruncatedOriginal: Bool {
        kind == .textFile && isTruncated && (fileData?.isEmpty == false || fileBlobFileName?.isEmpty == false)
    }

    /// Resolves raw bytes for `.generatedFile` attachments (binary `fileData` or UTF-8 `textContent`).
    public var resolvedGeneratedFileData: Data? {
        if let fileData, !fileData.isEmpty { return fileData }
        if !textContent.isEmpty { return Data(textContent.utf8) }
        return nil
    }

    /// Resolves full original bytes for `.textFile` (preferring sidecar `fileData` when truncated) or `.generatedFile`.
    public var resolvedFullTextData: Data? {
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

    /// Builds a `.textFile` attachment from raw UTF-8 bytes (up to `maxTextAttachmentBytes`).
    /// Files exceeding `maxInlineTextLines` or `maxInlineTextCharacters` are trimmed to head + tail
    /// inline with a clear omission marker while saving the full original bytes in `fileData`
    /// (externalized to `<convID>/<attID>.file.bin` by `AssistantConversationDiskStore`).
    public static func makeTextFileAttachment(
        name: String,
        data: Data,
        id: UUID = UUID(),
        maxInlineLines: Int = maxInlineTextLines,
        maxInlineChars: Int = maxInlineTextCharacters,
        edgeLines: Int = truncatedExcerptEdgeLines,
        edgeChars: Int = truncatedExcerptEdgeCharacters
    ) throws -> AssistantAttachment {
        guard data.count <= maxTextAttachmentBytes else {
            throw AssistantTextAttachmentError.textTooLong(
                byteCount: Int64(data.count),
                maxBytes: Int64(maxTextAttachmentBytes)
            )
        }
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let totalLines = max(1, lines.count)
        let totalChars = text.count
        let safeName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "file.txt" : name

        guard totalLines > maxInlineLines || totalChars > maxInlineChars else {
            let subtitle = String(localized: "\(totalLines) lines", bundle: .module)
            return AssistantAttachment(
                id: id,
                kind: .textFile,
                name: safeName,
                textContent: text,
                mimeType: inferredMIMEType(for: safeName),
                subtitle: subtitle
            )
        }

        let effectiveEdgeLines = max(1, edgeLines)
        let effectiveEdgeChars = max(64, edgeChars)

        let headText: String
        let headLineCount: Int
        let tailText: String
        let tailLineCount: Int

        if totalLines > maxInlineLines {
            let headSlice = lines.prefix(effectiveEdgeLines)
            let headJoined = headSlice.joined(separator: "\n")
            if headJoined.count > effectiveEdgeChars {
                headText = String(headJoined.prefix(effectiveEdgeChars))
                headLineCount = max(1, headText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count)
            } else {
                headText = headJoined
                headLineCount = headSlice.count
            }

            let tailSlice = lines.suffix(effectiveEdgeLines)
            let tailJoined = tailSlice.joined(separator: "\n")
            if tailJoined.count > effectiveEdgeChars {
                tailText = String(tailJoined.suffix(effectiveEdgeChars))
                tailLineCount = max(1, tailText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count)
            } else {
                tailText = tailJoined
                tailLineCount = tailSlice.count
            }
        } else {
            headText = String(text.prefix(effectiveEdgeChars))
            headLineCount = max(1, headText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count)
            tailText = String(text.suffix(effectiveEdgeChars))
            tailLineCount = max(1, tailText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count)
        }

        let omittedLines = max(0, totalLines - headLineCount - tailLineCount)
        let omittedChars = max(0, totalChars - headText.count - tailText.count)
        let marker: String
        if omittedLines > 0 {
            marker = "\n\n… [omitted \(omittedLines) lines (\(omittedChars) chars) from middle; full file saved as \"\(safeName)\"] …\n\n"
        } else {
            marker = "\n\n… [omitted \(omittedChars) chars from middle; full file saved as \"\(safeName)\"] …\n\n"
        }
        let excerpt = headText + marker + tailText
        let subtitle = String(localized: "\(totalLines) lines · excerpt", bundle: .module)
        return AssistantAttachment(
            id: id,
            kind: .textFile,
            name: safeName,
            textContent: excerpt,
            fileData: data,
            mimeType: inferredMIMEType(for: safeName),
            subtitle: subtitle,
            isTruncated: true,
            totalLines: totalLines,
            totalCharacters: totalChars,
            originalByteCount: Int64(data.count)
        )
    }

    /// Creates a `.textFile` attachment from large pasted text, keeping a head/tail excerpt inline
    /// and persisting the full original in `fileData` when it exceeds inline thresholds.
    public static func makePastedTextAttachment(_ text: String, name: String? = nil) -> AssistantAttachment {
        let title = name ?? String(localized: "Pasted Text.txt", bundle: .module)
        let rawData = Data(text.utf8)
        let bounded = rawData.count > maxTextAttachmentBytes
            ? Data(rawData.prefix(maxTextAttachmentBytes))
            : rawData
        if let built = try? makeTextFileAttachment(name: title, data: bounded) {
            return built
        }
        return AssistantAttachment(
            kind: .textFile,
            name: title,
            textContent: String(text.prefix(truncatedExcerptEdgeCharacters)),
            subtitle: String(localized: "\(text.count) chars", bundle: .module)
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
            if hasTruncatedOriginal {
                let lineInfo = totalLines.map { "\($0) lines" } ?? "truncated"
                return "[File: \(label) — excerpt of \(lineInfo); full original saved (id: \(id.uuidString)). Call read_attachment_file to inspect omitted lines.]\n```\n\(trimmed)\n```"
            }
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
