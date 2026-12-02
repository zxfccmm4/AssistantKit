//
//  UnifiedComposerView.swift
//  AssistantUI
//
//  Unified FlowDown-style composer across macOS & iOS:
//  - Single continuous card container (iOS 26+ Liquid Glass interactive card,
//    macOS frosted/solid card with animated accent focus halo and drop overlay).
//  - Multiline editor on top, `QuickSettingBarView` + pulsing
//    `AssistantSendStopButton` below.
//  - Floats `toolsChangeHintText` 30pt above the card with zero layout shift.
//  - Morphs smoothly in place into `ToolApprovalCardView` when awaiting approval.
//  - Supports file/image import and macOS drag-and-drop.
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.assistantTheme) private var theme

    @Bindable var assistant: AssistantManager
    let session: AssistantSession
    let placeholder: String
    @Binding var text: String
    @Binding var attachments: [AssistantAttachment]
    var compact: Bool
    var focusBinding: FocusState<Bool>.Binding?
    var zoomNamespace: Namespace.ID?
    let onOpenSkills: (() -> Void)?
    let onTapContext: (() -> Void)?
    let onCustomAttach: (() -> Void)?
    let onDismissKeyboard: (() -> Void)?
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
        compact: Bool = false,
        focusBinding: FocusState<Bool>.Binding? = nil,
        zoomNamespace: Namespace.ID? = nil,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil,
        onCustomAttach: (() -> Void)? = nil,
        onDismissKeyboard: (() -> Void)? = nil,
        onSend: ((String, [AssistantAttachment]) -> Void)? = nil,
        @ViewBuilder leadingSettings: @escaping () -> LeadingSettings,
        @ViewBuilder extraAttachActions: @escaping () -> ExtraAttachActions
    ) {
        self.assistant = assistant
        self.session = session
        self.placeholder = placeholder ?? String(localized: "Ask anything…", bundle: .module)
        self._text = text
        self._attachments = attachments
        self.compact = compact
        self.focusBinding = focusBinding
        self.zoomNamespace = zoomNamespace
        self.onOpenSkills = onOpenSkills
        self.onTapContext = onTapContext
        self.onCustomAttach = onCustomAttach
        self.onDismissKeyboard = onDismissKeyboard
        self.onSend = onSend
        self.leadingSettings = leadingSettings
        self.extraAttachActions = extraAttachActions
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSend: Bool {
        assistant.isReadyToChat && !session.isStreaming && (!trimmedText.isEmpty || !attachments.isEmpty)
    }

    private var effectiveFocus: FocusState<Bool>.Binding {
        focusBinding ?? $internalFocused
    }

    private var isFocused: Bool {
        effectiveFocus.wrappedValue
    }

    private var showKeyboardDismissButton: Bool {
        #if os(iOS)
        return isFocused
        #else
        return false
        #endif
    }

    public var body: some View {
        let pendingApproval = session.approvalGate.pendingRequest

        ZStack(alignment: .top) {
            cardContainer {
                if let approval = pendingApproval {
                    ToolApprovalCardView(
                        request: approval,
                        compact: compact
                    ) { decision in
                        session.approvalGate.resolve(approval.id, with: decision)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
                } else {
                    editorContent
                        .transition(.opacity)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.86), value: pendingApproval?.id)
        }
        .overlay(alignment: .top) {
            if let hint = assistant.toolsChangeHintText, !hint.isEmpty, pendingApproval == nil {
                Text(hint)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                    )
                    .offset(y: -30)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: assistant.toolsChangeHintText)
        .onDrop(of: [.fileURL, .plainText, .image], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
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

    private var editorContent: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            if !attachments.isEmpty {
                AttachmentsBarView(
                    attachments: attachments,
                    zoomNamespace: zoomNamespace
                ) { id in
                    attachments.removeAll { $0.id == id }
                }
            }

            TextField(placeholder, text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(compact ? .subheadline : .body)
                .lineLimit(1 ... (compact ? 5 : 7))
                .focused(effectiveFocus)
                #if os(macOS)
                .onKeyPress(.return, phases: .down) { keyPress in
                    if keyPress.modifiers.contains(.shift) {
                        return .ignored
                    }
                    if canSend {
                        submit()
                        return .handled
                    }
                    return .ignored
                }
                #else
                .onSubmit {
                    submit()
                }
                #endif
                .padding(.horizontal, compact ? 11 : 14)
                .padding(.top, attachments.isEmpty ? (compact ? 10 : 12) : 4)

            QuickSettingBarView(
                assistant: assistant,
                conversationID: session.conversationID,
                isStreaming: session.isStreaming,
                canSend: canSend,
                compact: compact,
                onAttachFiles: {
                    if let onCustomAttach {
                        onCustomAttach()
                    } else {
                        showFileImporter = true
                    }
                },
                onOpenSkills: onOpenSkills,
                onTapContext: onTapContext,
                showDismissKeyboard: showKeyboardDismissButton,
                onDismissKeyboard: {
                    effectiveFocus.wrappedValue = false
                    onDismissKeyboard?()
                },
                onSend: submit,
                onStop: { session.stopGenerating() },
                leadingContent: leadingSettings,
                extraAttachContent: extraAttachActions
            )
        }
    }

    @ViewBuilder
    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let radius: CGFloat = compact ? 14 : max(18, theme.composerCornerRadius)
        let hasApproval = session.approvalGate.pendingRequest != nil
        let approvalBorderColor: Color = {
            guard let req = session.approvalGate.pendingRequest else {
                return isDropTargeted ? theme.accentColor : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10)
            }
            switch req.risk.level {
            case .readOnly: return Color.green.opacity(0.45)
            case .modify: return Color.orange.opacity(0.55)
            case .destructive: return Color.red.opacity(0.65)
            }
        }()

        #if os(iOS)
        if #available(iOS 26.0, *) {
            content()
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: radius))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(approvalBorderColor, lineWidth: hasApproval ? 1.0 : 0.5)
                )
        } else {
            content()
                .background(
                    theme.surfaceColor,
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(approvalBorderColor, lineWidth: hasApproval ? 1.0 : 0.5)
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.2 : 0.05), radius: 10, y: 3)
        }
        #else
        content()
            .background {
                if hasApproval {
                    AssistantCardBackground(radius: radius, forceSolid: true)
                } else {
                    AssistantCardBackground(radius: radius)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        hasApproval
                            ? approvalBorderColor
                            : (isDropTargeted
                                ? theme.accentColor
                                : (isFocused ? theme.accentColor.opacity(0.45) : Color.clear)),
                        lineWidth: (hasApproval || isDropTargeted) ? 1.4 : (isFocused ? 1.0 : 0)
                    )
            )
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(theme.accentColor.opacity(0.08))
                        .overlay {
                            Label(String(localized: "Drop files or images to attach", bundle: .module), systemImage: "paperclip.badge.ellipsis")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.accentColor)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .shadow(
                color: isFocused
                    ? theme.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.10)
                    : Color.black.opacity(colorScheme == .dark ? 0.18 : 0.04),
                radius: isFocused ? 14 : 8,
                y: 2
            )
            .scaleEffect(isDropTargeted ? 1.01 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: isFocused)
            .animation(.spring(response: 0.24, dampingFraction: 0.8), value: isDropTargeted)
        #endif
    }

    private func submit() {
        guard canSend else { return }
        let messageText = trimmedText
        let attached = attachments
        text = ""
        attachments = []
        if let onSend {
            onSend(messageText, attached)
        } else {
            session.send(messageText, attachments: attached)
        }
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
        compact: Bool = false,
        focusBinding: FocusState<Bool>.Binding? = nil,
        zoomNamespace: Namespace.ID? = nil,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil,
        onCustomAttach: (() -> Void)? = nil,
        onDismissKeyboard: (() -> Void)? = nil,
        onSend: ((String, [AssistantAttachment]) -> Void)? = nil
    ) {
        self.init(
            assistant: assistant,
            session: session,
            placeholder: placeholder,
            text: text,
            attachments: attachments,
            compact: compact,
            focusBinding: focusBinding,
            zoomNamespace: zoomNamespace,
            onOpenSkills: onOpenSkills,
            onTapContext: onTapContext,
            onCustomAttach: onCustomAttach,
            onDismissKeyboard: onDismissKeyboard,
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
        compact: Bool = false,
        focusBinding: FocusState<Bool>.Binding? = nil,
        zoomNamespace: Namespace.ID? = nil,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil,
        onCustomAttach: (() -> Void)? = nil,
        onDismissKeyboard: (() -> Void)? = nil,
        onSend: ((String, [AssistantAttachment]) -> Void)? = nil,
        @ViewBuilder leadingSettings: @escaping () -> LeadingSettings
    ) {
        self.init(
            assistant: assistant,
            session: session,
            placeholder: placeholder,
            text: text,
            attachments: attachments,
            compact: compact,
            focusBinding: focusBinding,
            zoomNamespace: zoomNamespace,
            onOpenSkills: onOpenSkills,
            onTapContext: onTapContext,
            onCustomAttach: onCustomAttach,
            onDismissKeyboard: onDismissKeyboard,
            onSend: onSend,
            leadingSettings: leadingSettings,
            extraAttachActions: { EmptyView() }
        )
    }
}
