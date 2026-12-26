//
//  AssistantDropSupport.swift
//  AssistantUI
//
//  Shared drag-and-drop loader supporting files, folders (bounded shallow walk),
//  images, audio clips, and plain text across the composer, chat canvas, and sidebar.
//

import AssistantKit
import Foundation
import UniformTypeIdentifiers

enum AssistantDropSupport {
    static let acceptedTypes: [UTType] = [.fileURL, .plainText, .image, .audio]
    private static let maxDroppedFolderFiles = 12

    @MainActor
    static func handleDrop(
        providers: [NSItemProvider],
        onText: @escaping @MainActor (String) -> Void,
        onAttachments: @escaping @MainActor ([AssistantAttachment]) -> Void,
        onImageData: @escaping @MainActor (Data, String) -> Void,
        onPDFURL: (@MainActor (URL) -> Void)? = nil
    ) -> Bool {
        var accepted = false
        let droppedImageName = String(localized: "Dropped Image", bundle: .module)

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let url = extractURL(from: item) else { return }
                    Task {
                        let resolved = resolveDroppedURLs(from: url)
                        if resolved.count == 1,
                           let single = resolved.first,
                           single.pathExtension.lowercased() == "pdf",
                           let onPDFURL
                        {
                            await MainActor.run { onPDFURL(single) }
                            return
                        }
                        let built = await Task.detached(priority: .userInitiated) {
                            resolved.compactMap { AssistantAttachmentBuilder.load(from: $0) }
                        }.value
                        guard !built.isEmpty else { return }
                        await MainActor.run { onAttachments(built) }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data, !data.isEmpty else { return }
                    Task { @MainActor in
                        onImageData(data, droppedImageName)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.audio.identifier) {
                accepted = true
                let fallbackAudio = String(localized: "Dropped Audio", bundle: .module)
                provider.loadDataRepresentation(forTypeIdentifier: UTType.audio.identifier) { data, _ in
                    guard let data, !data.isEmpty else { return }
                    Task {
                        let built = await Task.detached(priority: .userInitiated) {
                            AssistantAudioProcessor.makeAttachment(from: data, name: fallbackAudio, suggestedExtension: "wav")
                        }.value
                        guard let built else { return }
                        await MainActor.run { onAttachments([built]) }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    let extracted: String?
                    if let text = item as? String {
                        extracted = text
                    } else if let data = item as? Data {
                        extracted = String(data: data, encoding: .utf8)
                    } else if let url = item as? URL {
                        extracted = try? String(contentsOf: url, encoding: .utf8)
                    } else {
                        extracted = nil
                    }
                    guard let text = extracted, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        return
                    }
                    Task { @MainActor in
                        onText(text)
                    }
                }
            }
        }
        return accepted
    }

    private nonisolated static func extractURL(from item: NSSecureCoding?) -> URL? {
        if let url = item as? URL { return url }
        if let data = item as? Data {
            return URL(dataRepresentation: data, relativeTo: nil)
        }
        if let str = item as? String {
            return URL(string: str)
        }
        return nil
    }

    /// Expands a dropped directory into up to `maxDroppedFolderFiles` regular files (skipping hidden files).
    nonisolated static func resolveDroppedURLs(from url: URL) -> [URL] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return [url]
        }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }
        var collected: [URL] = []
        collected.reserveCapacity(maxDroppedFolderFiles)
        for case let candidate as URL in enumerator {
            if let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey]),
               values.isRegularFile == true
            {
                collected.append(candidate)
                if collected.count >= maxDroppedFolderFiles { break }
            }
        }
        return collected
    }
}
