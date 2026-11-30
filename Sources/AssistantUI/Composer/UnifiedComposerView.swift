//
//  UnifiedComposerView.swift
//  AssistantUI
//
//  Unified FlowDown-style composer across macOS & iOS: quick settings strip,
//  attachment chips, inline tool approval card replacement, Agent-mode upgrade
//  banner, file/image import, drag-and-drop, and multiline send/stop input.
//

import AssistantKit
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

public struct UnifiedComposerView<LeadingSettings: View, ExtraAttachActions: View>: View {
    @Bindable var assistant: AssistantManager
    let session: AssistantSession
    let placeholder: String
    @Binding var text: String
    @Binding var attachments: [AssistantAttachment]
    var focusBinding: FocusState<Bool>.Binding?
    var zoomNamespace: Namespace.ID?
    let onOpenSkills: (() -> Void)?
    let onTapContext: (() -> Void)?
    let onCustomAttach: (() -> Void)?
    let onSend: ((String, [AssistantAttachment]) -> Void)?
    let leadingSettings: () -> LeadingSettings
    let extraAttachActions: () -> ExtraAttachActions

    @State private var showFileImporter = false
    @State private var isDropTargeted = false
    @FocusState private var internalFocused: Bool

    public init(
        assistant: AssistantManager,
        session: AssistantSession,
        placeholder: String? = nil,
        text: Binding<String>,
        attachments: Binding<[AssistantAttachment]>,
        focusBinding: FocusState<Bool>.Binding? = nil,
        zoomNamespace: Namespace.ID? = nil,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil,
        onCustomAttach: (() -> Void)? = nil,
        onSend: ((String, [AssistantAttachment]) -> Void)? = nil,
        @ViewBuilder leadingSettings: @escaping () -> LeadingSettings,
        @ViewBuilder extraAttachActions: @escaping () -> ExtraAttachActions
    ) {
        self.assistant = assistant
        self.session = session
        self.placeholder = placeholder ?? String(localized: "Ask anything…", bundle: .module)
        self._text = text
        self._attachments = attachments
        self.focusBinding = focusBinding
        self.zoomNamespace = zoomNamespace
        self.onOpenSkills = onOpenSkills
        self.onTapContext = onTapContext
        self.onCustomAttach = onCustomAttach
        self.onSend = onSend
        self.leadingSettings = leadingSettings
        self.extraAttachActions = extraAttachActions
    }

    private var canSend: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return assistant.isReadyToChat && (!trimmed.isEmpty || !attachments.isEmpty)
    }

    private var effectiveFocus: FocusState<Bool>.Binding {
        focusBinding ?? $internalFocused
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let hint = assistant.toolsChangeHintText, !hint.isEmpty {
                floatingBanner(
                    icon: "wrench.and.screwdriver",
                    tint: .accentColor,
                    text: hint
                )
            }

            if let reason = session.pendingAgentModeReason {
                agentModeUpgradeBanner(reason: reason)
            }

            if let pending = session.approvalGate.pendingRequest {
                ToolApprovalCardView(request: pending) { decision in
                    session.approvalGate.resolve(pending.id, with: decision)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                composerCard
            }
        }
        .animation(.spring(duration: 0.24), value: session.approvalGate.pendingRequest?.id)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.text, .sourceCode, .json, .yaml, .xml, .image, .log, .plainText, .data],
            allowsMultipleSelection: true
        ) { result in
            if case let .success(urls) = result {
                loadAttachments(from: urls)
            }
        }
    }

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuickSettingBarView(
                assistant: assistant,
                conversationID: session.conversationID,
                onAttachFiles: {
                    if let onCustomAttach {
                        onCustomAttach()
                    } else {
                        showFileImporter = true
                    }
                },
                onOpenSkills: onOpenSkills,
                onTapContext: onTapContext,
                leadingContent: leadingSettings,
                extraAttachContent: extraAttachActions
            )

            if !attachments.isEmpty {
                AttachmentsBarView(
                    attachments: attachments,
                    zoomNamespace: zoomNamespace
                ) { id in
                    attachments.removeAll { $0.id == id }
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField(placeholder, text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .lineLimit(1 ... 7)
                    .focused(effectiveFocus)
                    #if os(macOS)
                    .onKeyPress(.return, phases: .down) { keyPress in
                        if keyPress.modifiers.contains(.shift) {
                            return .ignored
                        }
                        if canSend, !session.isStreaming {
                            submit()
                            return .handled
                        }
                        return .ignored
                    }
                    #endif
                    .padding(.vertical, 6)

                if session.isStreaming {
                    Button {
                        session.stopGenerating()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Stop Generating", bundle: .module))
                } else {
                    Button(action: submit) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .help(String(localized: "Send", bundle: .module))
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .padding(.top, attachments.isEmpty ? 2 : 6)
        }
        .assistantComposerCard()
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .onDrop(of: [.fileURL, .image, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private func submit() {
        guard canSend, !session.isStreaming else { return }
        let messageText = text
        let attached = attachments
        text = ""
        attachments = []
        if let onSend {
            onSend(messageText, attached)
        } else {
            session.send(messageText, attachments: attached)
        }
    }

    private func floatingBanner(icon: String, tint: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.1))
        )
    }

    private func agentModeUpgradeBanner(reason: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "bolt.shield.fill")
                .font(.callout)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "Agent Mode Requested", bundle: .module))
                    .font(.caption.weight(.semibold))
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(String(localized: "Dismiss", bundle: .module)) {
                session.dismissAgentModePrompt()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(String(localized: "Switch & Retry", bundle: .module)) {
                session.switchToAgentModeAndRetry()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.25), lineWidth: 1)
                )
        )
    }

    private func loadAttachments(from urls: [URL]) {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let attachment = AssistantAttachmentBuilder.buildAttachment(from: url) else { continue }
            attachments.append(attachment)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil),
                          let attachment = AssistantAttachmentBuilder.buildAttachment(from: url)
                    else { return }
                    Task { @MainActor in
                        attachments.append(attachment)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                let fallbackName = String(localized: "Dropped Image", bundle: .module)
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data,
                          let normalized = AssistantAttachmentBuilder.normalizedPNGOrJPEG(from: data)
                    else { return }
                    let att = AssistantAttachment(
                        kind: .image,
                        name: fallbackName,
                        imageData: normalized.data,
                        mimeType: normalized.mimeType,
                        subtitle: ByteCountFormatter.string(fromByteCount: Int64(normalized.data.count), countStyle: .file)
                    )
                    Task { @MainActor in
                        attachments.append(att)
                    }
                }
            }
        }
        return accepted
    }

    public static func buildAttachment(from url: URL) -> AssistantAttachment? {
        AssistantAttachmentBuilder.buildAttachment(from: url)
    }
}

public typealias AssistantAttachmentLoader = AssistantAttachmentBuilder

public nonisolated enum AssistantAttachmentBuilder {
    public static func load(from url: URL) -> AssistantAttachment? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return buildAttachment(from: url)
    }

    public static func buildAttachment(from url: URL) -> AssistantAttachment? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "tiff"]
        if imageExts.contains(ext), let normalized = normalizedPNGOrJPEG(from: data) {
            return AssistantAttachment(
                kind: .image,
                name: name,
                imageData: normalized.data,
                mimeType: normalized.mimeType,
                subtitle: ByteCountFormatter.string(fromByteCount: Int64(normalized.data.count), countStyle: .file)
            )
        }
        let maxTextBytes = 256_000
        let clipped = data.count > maxTextBytes ? data.prefix(maxTextBytes) : Data(data)
        let text = String(decoding: clipped, as: UTF8.self)
        let lines = text.components(separatedBy: .newlines).count
        let subtitle = data.count > maxTextBytes
            ? String(localized: "\(lines)+ lines (clipped)", bundle: .module)
            : String(localized: "\(lines) lines", bundle: .module)
        return AssistantAttachment(
            kind: .textFile,
            name: name,
            textContent: text,
            subtitle: subtitle
        )
    }

    public static func normalizedPNGOrJPEG(from rawData: Data) -> (data: Data, mimeType: String)? {
        #if os(macOS)
        guard let image = NSImage(data: rawData),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:])
        else { return nil }
        return (png, "image/png")
        #elseif canImport(UIKit)
        guard let image = UIImage(data: rawData),
              let jpeg = image.jpegData(compressionQuality: 0.85)
        else { return nil }
        return (jpeg, "image/jpeg")
        #else
        return (rawData, "image/png")
        #endif
    }
}

public extension UnifiedComposerView where LeadingSettings == EmptyView, ExtraAttachActions == EmptyView {
    init(
        assistant: AssistantManager,
        session: AssistantSession,
        placeholder: String? = nil,
        text: Binding<String>,
        attachments: Binding<[AssistantAttachment]>,
        focusBinding: FocusState<Bool>.Binding? = nil,
        zoomNamespace: Namespace.ID? = nil,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil,
        onCustomAttach: (() -> Void)? = nil,
        onSend: ((String, [AssistantAttachment]) -> Void)? = nil
    ) {
        self.init(
            assistant: assistant,
            session: session,
            placeholder: placeholder,
            text: text,
            attachments: attachments,
            focusBinding: focusBinding,
            zoomNamespace: zoomNamespace,
            onOpenSkills: onOpenSkills,
            onTapContext: onTapContext,
            onCustomAttach: onCustomAttach,
            onSend: onSend,
            leadingSettings: { EmptyView() },
            extraAttachActions: { EmptyView() }
        )
    }
}

public extension UnifiedComposerView where ExtraAttachActions == EmptyView {
    init(
        assistant: AssistantManager,
        session: AssistantSession,
        placeholder: String? = nil,
        text: Binding<String>,
        attachments: Binding<[AssistantAttachment]>,
        focusBinding: FocusState<Bool>.Binding? = nil,
        zoomNamespace: Namespace.ID? = nil,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil,
        onCustomAttach: (() -> Void)? = nil,
        onSend: ((String, [AssistantAttachment]) -> Void)? = nil,
        @ViewBuilder leadingSettings: @escaping () -> LeadingSettings
    ) {
        self.init(
            assistant: assistant,
            session: session,
            placeholder: placeholder,
            text: text,
            attachments: attachments,
            focusBinding: focusBinding,
            zoomNamespace: zoomNamespace,
            onOpenSkills: onOpenSkills,
            onTapContext: onTapContext,
            onCustomAttach: onCustomAttach,
            onSend: onSend,
            leadingSettings: leadingSettings,
            extraAttachActions: { EmptyView() }
        )
    }
}
