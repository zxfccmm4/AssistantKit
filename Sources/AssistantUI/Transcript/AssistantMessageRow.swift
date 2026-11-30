//
//  AssistantMessageRow.swift
//  AssistantUI
//
//  Renders user messages (with attachments & edit/retry/fork actions),
//  assistant markdown responses (with streaming indicator, rewrite presets,
//  regenerate, fork, and copy actions), and inline notice banners.
//

import AssistantKit
import SwiftUI

public struct AssistantUserMessageRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let message: AssistantChatMessage
    let session: AssistantSession
    let assistant: AssistantManager
    var zoomNamespace: Namespace.ID?
    var disintegration: AssistantDisintegrationController?
    var onEditToComposer: ((String, [AssistantAttachment]) -> Void)?

    @State private var showEditSheet = false
    @State private var editedText = ""
    @State private var copied = false

    public init(
        message: AssistantChatMessage,
        session: AssistantSession,
        assistant: AssistantManager,
        zoomNamespace: Namespace.ID? = nil,
        disintegration: AssistantDisintegrationController? = nil,
        onEditToComposer: ((String, [AssistantAttachment]) -> Void)? = nil
    ) {
        self.message = message
        self.session = session
        self.assistant = assistant
        self.zoomNamespace = zoomNamespace
        self.disintegration = disintegration
        self.onEditToComposer = onEditToComposer
    }

    public var body: some View {
        HStack {
            Spacer(minLength: 48)

            bubbleContent
                .modifier(OptionalDisintegrationTarget(id: message.id, controller: disintegration))
                .contextMenu { contextMenuContent }
        }
        .sheet(isPresented: $showEditSheet) {
            editMessageSheet
        }
    }

    private var bubbleContent: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if !message.attachments.isEmpty {
                MessageAttachmentsView(attachments: message.attachments, zoomNamespace: zoomNamespace)
            }

            if !message.trimmedText.isEmpty {
                Text(message.trimmedText)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.accentColor.opacity(0.14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 0.75)
                            )
                    )
            }
        }
    }

    @ViewBuilder
    private var contextMenuContent: some View {
        Button {
            AssistantPasteboard.copy(message.trimmedText)
            copied = true
        } label: {
            Label(String(localized: "Copy", bundle: .module), systemImage: "doc.on.doc")
        }

        if !session.isStreaming {
            Button {
                if let onEditToComposer,
                   let popped = session.popForComposerEdit(messageID: message.id)
                {
                    onEditToComposer(popped.text, popped.attachments)
                } else {
                    editedText = message.text
                    showEditSheet = true
                }
            } label: {
                Label(String(localized: "Edit & Resend…", bundle: .module), systemImage: "pencil")
            }

            Button {
                session.retry(from: message.id)
            } label: {
                Label(String(localized: "Retry From Here", bundle: .module), systemImage: "arrow.clockwise")
            }
        }

        Button {
            assistant.duplicateConversation(assistant.activeConversationID, upToMessageID: message.id)
        } label: {
            Label(String(localized: "Fork Conversation Here", bundle: .module), systemImage: "arrow.triangle.branch")
        }

        if !session.isStreaming {
            Divider()
            Button(role: .destructive) {
                if let disintegration {
                    disintegration.disintegrate(
                        id: message.id,
                        reduceMotion: reduceMotion,
                        fallbackColor: .accentColor,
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
                        fallbackColor: .accentColor,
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

public struct AssistantAssistantMessageRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let message: AssistantChatMessage
    let isStreaming: Bool
    let session: AssistantSession
    let assistant: AssistantManager
    var codeActions: AssistantMarkdownCodeActions
    var disintegration: AssistantDisintegrationController?

    @State private var isHovered = false
    @State private var copied = false

    public init(
        message: AssistantChatMessage,
        isStreaming: Bool,
        session: AssistantSession,
        assistant: AssistantManager,
        codeActions: AssistantMarkdownCodeActions = AssistantMarkdownCodeActions(),
        disintegration: AssistantDisintegrationController? = nil
    ) {
        self.message = message
        self.isStreaming = isStreaming
        self.session = session
        self.assistant = assistant
        self.codeActions = codeActions
        self.disintegration = disintegration
    }

    private var canRewrite: Bool {
        if case .custom = assistant.effectiveSelection(for: session.conversationID) {
            return true
        }
        return false
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AssistantMarkdownView(
                message.text,
                isStreaming: isStreaming,
                codeActions: codeActions
            )

            if !isStreaming {
                HStack(spacing: 10) {
                    if let label = message.modelLabel, !label.isEmpty {
                        Text(label)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    if session.rewritingMessageID == message.id {
                        ProgressView()
                            .controlSize(.mini)
                    }

                    actionButtons
                        #if os(macOS)
                        .opacity(isHovered || copied ? 1 : 0.45)
                        #endif

                    Spacer(minLength: 0)
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(OptionalDisintegrationTarget(id: message.id, controller: disintegration))
        #if os(macOS)
        .onHover { isHovered = $0 }
        #endif
        .contextMenu {
            Button {
                copyText()
            } label: {
                Label(String(localized: "Copy", bundle: .module), systemImage: "doc.on.doc")
            }

            if !session.isStreaming {
                Button {
                    session.retry(from: message.id)
                } label: {
                    Label(String(localized: "Regenerate", bundle: .module), systemImage: "arrow.clockwise")
                }

                if canRewrite, !assistant.configuration.rewriteActions.isEmpty {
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
                assistant.duplicateConversation(assistant.activeConversationID, upToMessageID: message.id)
            } label: {
                Label(String(localized: "Fork Conversation Here", bundle: .module), systemImage: "arrow.triangle.branch")
            }

            if !session.isStreaming {
                Divider()
                Button(role: .destructive) {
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
                } label: {
                    Label(String(localized: "Delete", bundle: .module), systemImage: "trash")
                }
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button {
                copyText()
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(copied ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Copy", bundle: .module))

            if !session.isStreaming {
                Button {
                    session.retry(from: message.id)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Regenerate", bundle: .module))

                if canRewrite, !assistant.configuration.rewriteActions.isEmpty {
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
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    #if os(macOS)
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    #endif
                    .help(String(localized: "Rewrite", bundle: .module))
                }
            }
        }
    }

    private func copyText() {
        AssistantPasteboard.copy(message.text)
        copied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}

public struct AssistantNoticeRowView: View {
    let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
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
