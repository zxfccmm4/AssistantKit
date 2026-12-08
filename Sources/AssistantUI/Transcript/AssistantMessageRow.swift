//
//  AssistantMessageRow.swift
//  AssistantUI
//
//  FlowDown-inspired transcript message rows:
//  - User message: right-aligned soft accent gradient bubble (`12pt` continuous
//    radius), attachment chips with zoom preview, macOS hover action bar
//    (Copy / Edit / Retry), full context menu, and Metal disintegration delete.
//  - AI message (Document-First): full reading width via `AssistantMarkdownView`,
//    model label, Rewriting indicator, hover Copy / Retry / Rewrite / View Raw
//    action strip, and context menu including Delete w/ After.
//  - Notice row: centered muted status notice with optional Continue button.
//  - `AssistantRawMessageSheetView`: full raw Markdown inspector sheet.
//

import AssistantKit
import SwiftUI

// MARK: - User Message Row

public struct AssistantUserMessageRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.assistantTheme) private var theme

    let message: AssistantChatMessage
    let session: AssistantSession
    let assistant: AssistantManager
    var compact: Bool
    var zoomNamespace: Namespace.ID?
    var disintegration: AssistantDisintegrationController?
    var onEditToComposer: ((String, [AssistantAttachment]) -> Void)?

    @State private var isHovered = false
    @State private var showEditSheet = false
    @State private var editedText = ""

    public init(
        message: AssistantChatMessage,
        session: AssistantSession,
        assistant: AssistantManager,
        compact: Bool = false,
        zoomNamespace: Namespace.ID? = nil,
        disintegration: AssistantDisintegrationController? = nil,
        onEditToComposer: ((String, [AssistantAttachment]) -> Void)? = nil
    ) {
        self.message = message
        self.session = session
        self.assistant = assistant
        self.compact = compact
        self.zoomNamespace = zoomNamespace
        self.disintegration = disintegration
        self.onEditToComposer = onEditToComposer
    }

    private var canMutate: Bool { !session.isStreaming }

    public var body: some View {
        HStack(alignment: .top) {
            Spacer(minLength: compact ? 20 : 48)

            VStack(alignment: .trailing, spacing: 6) {
                if !message.attachments.isEmpty {
                    MessageAttachmentsView(attachments: message.attachments, zoomNamespace: zoomNamespace)
                }

                if !message.trimmedText.isEmpty {
                    Text(message.trimmedText)
                        .font(compact ? .subheadline : .body)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, compact ? 11 : 13)
                        .padding(.vertical, compact ? 8 : 10)
                        .background(
                            LinearGradient(
                                colors: [
                                    theme.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.14),
                                    theme.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.10),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(theme.accentColor.opacity(colorScheme == .dark ? 0.26 : 0.18), lineWidth: 0.5)
                        )
                }

                #if os(macOS)
                if isHovered && canMutate {
                    HStack(spacing: 4) {
                        subtleActionButton(String(localized: "Copy", bundle: .module), systemImage: "doc.on.doc") {
                            AssistantPasteboard.copy(message.trimmedText)
                        }
                        subtleActionButton(String(localized: "Edit", bundle: .module), systemImage: "pencil") {
                            triggerEdit()
                        }
                        subtleActionButton(String(localized: "Retry", bundle: .module), systemImage: "arrow.clockwise") {
                            session.retry(from: message.id)
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
                #endif
            }
            .modifier(OptionalDisintegrationTarget(id: message.id, controller: disintegration))
            .contextMenu { contextMenuContent }
        }
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) { isHovered = hovering }
        }
        #endif
        .sheet(isPresented: $showEditSheet) {
            editMessageSheet
        }
    }

    private func triggerEdit() {
        if let onEditToComposer,
           let popped = session.popForComposerEdit(messageID: message.id)
        {
            onEditToComposer(popped.text, popped.attachments)
        } else {
            editedText = message.text
            showEditSheet = true
        }
    }

    private func subtleActionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 22)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private var contextMenuContent: some View {
        Button {
            AssistantPasteboard.copy(message.trimmedText)
        } label: {
            Label(String(localized: "Copy", bundle: .module), systemImage: "doc.on.doc")
        }

        if canMutate {
            Button(action: triggerEdit) {
                Label(String(localized: "Edit & Resend…", bundle: .module), systemImage: "pencil")
            }

            Button {
                session.retry(from: message.id)
            } label: {
                Label(String(localized: "Retry From Here", bundle: .module), systemImage: "arrow.clockwise")
            }
        }

        Button {
            assistant.duplicateConversation(session.conversationID, upToMessageID: message.id)
        } label: {
            Label(String(localized: "Fork Conversation Here", bundle: .module), systemImage: "arrow.triangle.branch")
        }

        if canMutate {
            Divider()
            Button(role: .destructive) {
                if let disintegration {
                    disintegration.disintegrate(
                        id: message.id,
                        reduceMotion: reduceMotion,
                        fallbackColor: theme.accentColor,
                        toast: String(localized: "Message deleted", bundle: .module)
                    ) {
                        session.deleteMessage(message.id)
                    }
                } else {
                    session.deleteMessage(message.id)
                }
            } label: {
                Label(String(localized: "Delete Message", bundle: .module), systemImage: "trash")
            }
            Button(role: .destructive) {
                if let disintegration {
                    let ids: [UUID] = if let startIdx = session.messages.firstIndex(where: { $0.id == message.id }) {
                        session.messages[startIdx...].map(\.id)
                    } else {
                        [message.id]
                    }
                    disintegration.disintegrateMultiple(
                        ids: ids,
                        reduceMotion: reduceMotion,
                        fallbackColor: theme.accentColor,
                        toast: String(localized: "Messages deleted", bundle: .module)
                    ) {
                        session.deleteMessageAndAfter(message.id)
                    }
                } else {
                    session.deleteMessageAndAfter(message.id)
                }
            } label: {
                Label(String(localized: "Delete From Here Onward", bundle: .module), systemImage: "trash.slash")
            }
        }
    }

    private var editMessageSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $editedText)
                    .font(.body)
                    .padding(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
            }
            .padding(16)
            .navigationTitle(String(localized: "Edit Message", bundle: .module))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", bundle: .module)) { showEditSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Send", bundle: .module)) {
                        session.editAndResend(messageID: message.id, newText: editedText)
                        showEditSheet = false
                    }
                    .disabled(editedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 240)
        #endif
    }
}

// MARK: - AI Message Row (Document-First Prose)

public struct AssistantAssistantMessageRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.assistantTheme) private var theme
    let message: AssistantChatMessage
    let isStreaming: Bool
    let session: AssistantSession
    let assistant: AssistantManager
    var compact: Bool
    var codeActions: AssistantMarkdownCodeActions
    var disintegration: AssistantDisintegrationController?
    var onViewRaw: ((String) -> Void)?

    @State private var isHovered = false
    @State private var copied = false

    public init(
        message: AssistantChatMessage,
        isStreaming: Bool,
        session: AssistantSession,
        assistant: AssistantManager,
        compact: Bool = false,
        codeActions: AssistantMarkdownCodeActions = AssistantMarkdownCodeActions(),
        disintegration: AssistantDisintegrationController? = nil,
        onViewRaw: ((String) -> Void)? = nil
    ) {
        self.message = message
        self.isStreaming = isStreaming
        self.session = session
        self.assistant = assistant
        self.compact = compact
        self.codeActions = codeActions
        self.disintegration = disintegration
        self.onViewRaw = onViewRaw
    }

    private var isRewriting: Bool {
        session.rewritingMessageID == message.id
    }

    private var canMutate: Bool {
        !session.isStreaming
    }

    private var canRewrite: Bool {
        if case .custom = assistant.effectiveSelection(for: session.conversationID) {
            return !assistant.configuration.rewriteActions.isEmpty
        }
        return false
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AssistantMarkdownView(
                message.trimmedText,
                streamIdentity: message.id,
                isStreaming: isStreaming || isRewriting,
                compact: compact,
                codeActions: codeActions
            )

            if !isStreaming && !isRewriting {
                footerRow
            } else if isRewriting {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(String(localized: "Rewriting…", bundle: .module))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(OptionalDisintegrationTarget(id: message.id, controller: disintegration))
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) { isHovered = hovering }
        }
        #endif
        .contextMenu {
            Button {
                copyText()
            } label: {
                Label(String(localized: "Copy", bundle: .module), systemImage: "doc.on.doc")
            }

            Button {
                copyAsImage()
            } label: {
                Label(String(localized: "Copy as Image", bundle: .module), systemImage: "photo")
            }

            if let onViewRaw {
                Button {
                    onViewRaw(message.trimmedText)
                } label: {
                    Label(String(localized: "View Raw", bundle: .module), systemImage: "doc.plaintext")
                }
            }

            if canMutate {
                Button {
                    session.retry(from: message.id)
                } label: {
                    Label(String(localized: "Regenerate", bundle: .module), systemImage: "arrow.clockwise")
                }

                if canRewrite {
                    Menu {
                        ForEach(assistant.configuration.rewriteActions) { action in
                            Button {
                                session.rewriteMessage(message.id, action: action)
                            } label: {
                                Label(action.title, systemImage: action.systemImage)
                            }
                        }
                    } label: {
                        Label(String(localized: "Rewrite", bundle: .module), systemImage: "wand.and.stars")
                    }
                }
            }

            Button {
                assistant.duplicateConversation(session.conversationID, upToMessageID: message.id)
            } label: {
                Label(String(localized: "Fork Conversation Here", bundle: .module), systemImage: "arrow.triangle.branch")
            }

            if canMutate {
                Divider()
                Button(role: .destructive) {
                    deleteMessage()
                } label: {
                    Label(String(localized: "Delete", bundle: .module), systemImage: "trash")
                }
                Button(role: .destructive) {
                    deleteMessageAndAfter()
                } label: {
                    Label(String(localized: "Delete From Here Onward", bundle: .module), systemImage: "trash.slash")
                }
            }
        }
    }

    @ViewBuilder
    private var footerRow: some View {
        HStack(spacing: 8) {
            if let label = message.modelLabel, !label.isEmpty {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            #if os(macOS)
            if isHovered || copied {
                actionStrip
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .leading)))
            }
            #else
            actionStrip
            #endif

            Spacer(minLength: 0)
        }
        .frame(minHeight: 18)
    }

    private var actionStrip: some View {
        HStack(spacing: 4) {
            actionIcon(copied ? "checkmark" : "doc.on.doc", tint: copied ? .green : .secondary, help: String(localized: "Copy", bundle: .module)) {
                copyText()
            }

            if canMutate {
                actionIcon("arrow.clockwise", help: String(localized: "Regenerate", bundle: .module)) {
                    session.retry(from: message.id)
                }

                if canRewrite {
                    Menu {
                        ForEach(assistant.configuration.rewriteActions) { action in
                            Button {
                                session.rewriteMessage(message.id, action: action)
                            } label: {
                                Label(action.title, systemImage: action.systemImage)
                            }
                        }
                    } label: {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 22)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    #if os(macOS)
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    #endif
                    .help(String(localized: "Rewrite", bundle: .module))
                }
            }

            if let onViewRaw {
                actionIcon("doc.plaintext", help: String(localized: "View Raw", bundle: .module)) {
                    onViewRaw(message.trimmedText)
                }
            }
        }
    }

    private func actionIcon(_ systemImage: String, tint: Color = .secondary, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 24, height: 22)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func copyText() {
        AssistantPasteboard.copy(message.trimmedText)
        withAnimation(.snappy(duration: 0.18)) { copied = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.snappy(duration: 0.18)) { copied = false }
        }
    }

    private func copyAsImage() {
        let title = assistant.conversation(id: session.conversationID)?.title
            ?? assistant.configuration.assistantName
        if let png = AssistantConversationCapture.renderPNGData(
            title: title,
            subtitle: message.modelLabel,
            messages: [message],
            theme: theme,
            colorScheme: colorScheme
        ) {
            AssistantPasteboard.copyImage(png)
            withAnimation(.snappy(duration: 0.18)) { copied = true }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                withAnimation(.snappy(duration: 0.18)) { copied = false }
            }
        }
    }

    private func deleteMessage() {
        if let disintegration {
            disintegration.disintegrate(
                id: message.id,
                reduceMotion: reduceMotion,
                toast: String(localized: "Message deleted", bundle: .module)
            ) {
                session.deleteMessage(message.id)
            }
        } else {
            session.deleteMessage(message.id)
        }
    }

    private func deleteMessageAndAfter() {
        if let disintegration {
            let ids: [UUID] = if let startIdx = session.messages.firstIndex(where: { $0.id == message.id }) {
                session.messages[startIdx...].map(\.id)
            } else {
                [message.id]
            }
            disintegration.disintegrateMultiple(
                ids: ids,
                reduceMotion: reduceMotion,
                toast: String(localized: "Messages deleted", bundle: .module)
            ) {
                session.deleteMessageAndAfter(message.id)
            }
        } else {
            session.deleteMessageAndAfter(message.id)
        }
    }
}

// MARK: - Notice Row

public struct AssistantNoticeRowView: View, Equatable {
    public let text: String
    public let showContinue: Bool
    public let onContinue: (() -> Void)?
    private let hasContinueAction: Bool

    public init(_ text: String, showContinue: Bool = false, onContinue: (() -> Void)? = nil) {
        self.text = text
        self.showContinue = showContinue
        self.onContinue = onContinue
        self.hasContinueAction = onContinue != nil
    }

    public nonisolated static func == (lhs: AssistantNoticeRowView, rhs: AssistantNoticeRowView) -> Bool {
        lhs.text == rhs.text && lhs.showContinue == rhs.showContinue && lhs.hasContinueAction == rhs.hasContinueAction
    }

    public var body: some View {
        VStack(spacing: 8) {
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if showContinue, let onContinue {
                Button(action: onContinue) {
                    Label(String(localized: "Continue", bundle: .module), systemImage: "play.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}

// MARK: - Raw Markdown Sheet

public struct AssistantRawMessageSheetView: View {
    public let text: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .navigationTitle(String(localized: "Raw Markdown", bundle: .module))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        AssistantPasteboard.copy(text)
                        copied = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Label(
                            copied ? String(localized: "Copied", bundle: .module) : String(localized: "Copy", bundle: .module),
                            systemImage: copied ? "checkmark" : "doc.on.doc"
                        )
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done", bundle: .module)) { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 580, minHeight: 380, idealHeight: 480)
        #endif
    }
}

private struct OptionalDisintegrationTarget: ViewModifier {
    let id: UUID
    let controller: AssistantDisintegrationController?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let controller {
            content.assistantDisintegrationTarget(id: id, controller: controller)
        } else {
            content
        }
    }
}
