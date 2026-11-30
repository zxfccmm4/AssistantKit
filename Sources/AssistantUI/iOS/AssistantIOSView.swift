//
//  AssistantIOSView.swift
//  AssistantUI
//
//  Drop-in iOS / iPadOS Assistant view with navigation toolbar, model switcher,
//  history / skills / providers sheets, onboarding setup card, welcome prompts,
//  transcript, unified composer, and iOS 26.1+ `.assistantBottomAccessory` pill.
//

import AssistantKit
import SwiftUI

#if os(iOS)

// MARK: - iOS Onboarding Setup Card

public struct AssistantIOSSetupView: View {
    @Bindable var assistant: AssistantManager
    let onConfigure: () -> Void

    public init(assistant: AssistantManager, onConfigure: @escaping () -> Void) {
        self.assistant = assistant
        self.onConfigure = onConfigure
    }

    public var body: some View {
        VStack(spacing: 16) {
            AIProviderBadgeView(
                selection: assistant.effectiveSelection(),
                providerStore: assistant.providerStore,
                size: 56
            )

            VStack(spacing: 6) {
                Text(assistant.configuration.assistantName)
                    .font(.title3.weight(.semibold))
                Text(String(localized: "Configure Apple Intelligence or add a remote AI provider to start chatting.", bundle: .module))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }

            Button {
                onConfigure()
            } label: {
                Label(String(localized: "Configure AI Providers…", bundle: .module), systemImage: "slider.horizontal.3")
                    .font(.callout.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)

            if !assistant.configuration.privacyFootnote.isEmpty {
                Text(assistant.configuration.privacyFootnote)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Complete Drop-In iOS / iPadOS View

public struct AssistantIOSView<
    ScopeLeadingSettings: View,
    ExtraAttachActions: View,
    WelcomeSubtitle: View
>: View {
    @Bindable var assistant: AssistantManager
    var codeActions: AssistantMarkdownCodeActions
    let leadingComposerSettings: () -> ScopeLeadingSettings
    let extraAttachActions: () -> ExtraAttachActions
    let welcomeSubtitle: () -> WelcomeSubtitle

    @State private var attachments: [AssistantAttachment] = []
    @State private var showHistorySheet = false
    @State private var showModelPicker = false
    @State private var showProvidersSheet = false
    @State private var showSkillsSheet = false
    @FocusState private var composerFocused: Bool
    @Namespace private var zoomNamespace

    public init(
        assistant: AssistantManager,
        codeActions: AssistantMarkdownCodeActions = AssistantMarkdownCodeActions(),
        @ViewBuilder leadingComposerSettings: @escaping () -> ScopeLeadingSettings,
        @ViewBuilder extraAttachActions: @escaping () -> ExtraAttachActions,
        @ViewBuilder welcomeSubtitle: @escaping () -> WelcomeSubtitle
    ) {
        self.assistant = assistant
        self.codeActions = codeActions
        self.leadingComposerSettings = leadingComposerSettings
        self.extraAttachActions = extraAttachActions
        self.welcomeSubtitle = welcomeSubtitle
    }

    private var activeSession: AssistantSession {
        assistant.activeSession
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !assistant.isReadyToChat {
                    AssistantIOSSetupView(assistant: assistant) {
                        showProvidersSheet = true
                    }
                } else if activeSession.hasVisibleMessages {
                    AssistantTranscriptView(
                        assistant: assistant,
                        session: activeSession,
                        codeActions: codeActions,
                        zoomNamespace: zoomNamespace,
                        horizontalPadding: 14,
                        bottomInset: 10,
                        onEditToComposer: { text, restored in
                            assistant.draftText = text
                            attachments = restored
                            composerFocused = true
                        }
                    )
                } else {
                    welcomeScrollView
                }

                UnifiedComposerView(
                    assistant: assistant,
                    session: activeSession,
                    text: Binding(
                        get: { assistant.draftText },
                        set: { assistant.draftText = $0 }
                    ),
                    attachments: $attachments,
                    focusBinding: $composerFocused,
                    zoomNamespace: zoomNamespace,
                    onOpenSkills: { showSkillsSheet = true },
                    onTapContext: nil,
                    leadingSettings: leadingComposerSettings,
                    extraAttachActions: extraAttachActions
                )
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .navigationTitle(assistant.activeConversation.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showHistorySheet = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                }

                ToolbarItem(placement: .principal) {
                    Button {
                        showModelPicker = true
                    } label: {
                        HStack(spacing: 5) {
                            AIProviderInlineIcon(
                                selection: assistant.effectiveSelection(),
                                providerStore: assistant.providerStore,
                                size: 12
                            )
                            Text(assistant.activeModelLabel())
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showSkillsSheet = true
                        } label: {
                            Label(String(localized: "Skills", bundle: .module), systemImage: "wand.and.stars")
                        }
                        Button {
                            showProvidersSheet = true
                        } label: {
                            Label(String(localized: "AI Providers…", bundle: .module), systemImage: "cpu")
                        }
                        if activeSession.hasVisibleMessages {
                            Divider()
                            Button {
                                AssistantPasteboard.copy(assistant.exportMarkdown(for: assistant.activeConversationID))
                            } label: {
                                Label(String(localized: "Copy as Markdown", bundle: .module), systemImage: "doc.on.doc")
                            }
                            Button {
                                activeSession.compactContextNow()
                            } label: {
                                Label(String(localized: "Compact Context", bundle: .module), systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }

                    Button {
                        assistant.createNewConversation()
                        composerFocused = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .sheet(isPresented: $showHistorySheet) {
                AssistantIOSHistoryView(assistant: assistant)
            }
            .sheet(isPresented: $showModelPicker) {
                AssistantIOSModelPickerSheet(
                    assistant: assistant,
                    conversationID: assistant.activeConversationID,
                    onManageProviders: { showProvidersSheet = true }
                )
            }
            .sheet(isPresented: $showProvidersSheet) {
                NavigationStack {
                    AssistantIOSProvidersView(assistant: assistant)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button(String(localized: "Done", bundle: .module)) {
                                    showProvidersSheet = false
                                }
                            }
                        }
                }
            }
            .sheet(isPresented: $showSkillsSheet) {
                NavigationStack {
                    AssistantIOSSkillsView(assistant: assistant, showsDoneButton: true)
                }
            }
        }
    }

    private var welcomeScrollView: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 8) {
                    AIProviderBadgeView(
                        selection: assistant.effectiveSelection(),
                        providerStore: assistant.providerStore,
                        size: 48
                    )
                    Text(assistant.configuration.assistantName)
                        .font(.title3.weight(.semibold))
                    welcomeSubtitle()
                }
                .padding(.top, 20)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                    ForEach(assistant.configuration.defaultWelcomePrompts) { preset in
                        Button {
                            activeSession.send(preset.prompt)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Image(systemName: preset.systemImage)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                    Text(preset.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                Text(preset.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(0.05))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

public extension AssistantIOSView
where ScopeLeadingSettings == EmptyView,
      ExtraAttachActions == EmptyView,
      WelcomeSubtitle == EmptyView
{
    init(
        assistant: AssistantManager,
        codeActions: AssistantMarkdownCodeActions = AssistantMarkdownCodeActions()
    ) {
        self.init(
            assistant: assistant,
            codeActions: codeActions,
            leadingComposerSettings: { EmptyView() },
            extraAttachActions: { EmptyView() },
            welcomeSubtitle: { EmptyView() }
        )
    }
}

// MARK: - iOS 26.1+ Floating Tab Bar Assistant Accessory

public extension View {
    /// Attaches a floating compact AI Assistant bar above an iOS `TabView` on iOS 26.1+.
    /// On earlier iOS releases, safely returns the view unchanged.
    @ViewBuilder
    func assistantBottomAccessory(
        assistant: AssistantManager,
        isEnabled: Bool = true,
        placeholder: String? = nil,
        onOpenAssistant: @escaping () -> Void
    ) -> some View {
        if #available(iOS 26.1, *) {
            self.tabViewBottomAccessory(isEnabled: isEnabled) {
                AssistantTabBottomAccessoryContent(
                    assistant: assistant,
                    placeholder: placeholder,
                    onOpenAssistant: onOpenAssistant
                )
            }
        } else {
            self
        }
    }
}

@available(iOS 26.0, *)
private struct AssistantTabBottomAccessoryContent: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    @Bindable var assistant: AssistantManager
    let placeholder: String?
    let onOpenAssistant: () -> Void

    @State private var quickText = ""

    private var statusText: String {
        if let pending = assistant.activeSession.approvalGate.pendingRequest {
            return pending.title
        }
        if assistant.activeSession.isStreaming {
            return assistant.activeSession.activeToolStatus
                ?? String(localized: "Thinking…", bundle: .module)
        }
        return placeholder ?? String(localized: "Ask \(assistant.configuration.assistantName)…", bundle: .module)
    }

    var body: some View {
        if placement == .inline {
            Button(action: onOpenAssistant) {
                HStack(spacing: 6) {
                    AIProviderInlineIcon(
                        selection: assistant.effectiveSelection(),
                        providerStore: assistant.providerStore,
                        size: 14
                    )
                    Text(statusText)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
            }
        } else {
            HStack(spacing: 8) {
                Button(action: onOpenAssistant) {
                    AIProviderInlineIcon(
                        selection: assistant.effectiveSelection(),
                        providerStore: assistant.providerStore,
                        size: 16
                    )
                }
                .buttonStyle(.plain)

                if assistant.activeSession.approvalGate.hasPendingRequest || assistant.activeSession.isStreaming {
                    Button(action: onOpenAssistant) {
                        HStack(spacing: 6) {
                            if assistant.activeSession.isStreaming {
                                ProgressView().controlSize(.mini)
                            }
                            Text(statusText)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    TextField(statusText, text: $quickText)
                        .font(.subheadline)
                        .submitLabel(.send)
                        .onSubmit {
                            let trimmed = quickText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty, assistant.isReadyToChat else {
                                onOpenAssistant()
                                return
                            }
                            quickText = ""
                            assistant.send(trimmed)
                            onOpenAssistant()
                        }

                    Button {
                        let trimmed = quickText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty, assistant.isReadyToChat {
                            quickText = ""
                            assistant.send(trimmed)
                        }
                        onOpenAssistant()
                    } label: {
                        Image(systemName: quickText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "arrow.up.left.and.arrow.down.right" : "arrow.up.circle.fill")
                            .font(.body)
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
    }
}
#endif
