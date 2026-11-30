//
//  AssistantMacWorkspace.swift
//  AssistantUI
//
//  Drop-in macOS workspace combining collapsible conversation sidebar,
//  top bar with model switcher & context usage, setup/welcome cards, virtual
//  transcript, and unified composer with host customization slots.
//

import AssistantKit
import SwiftUI

#if os(macOS)

// MARK: - macOS Onboarding / Welcome

public struct AssistantMacSetupView: View {
    @Bindable var assistant: AssistantManager
    let onOpenProviders: () -> Void

    public init(assistant: AssistantManager, onOpenProviders: @escaping () -> Void) {
        self.assistant = assistant
        self.onOpenProviders = onOpenProviders
    }

    public var body: some View {
        VStack(spacing: 18) {
            AIProviderBadgeView(
                selection: assistant.effectiveSelection(),
                providerStore: assistant.providerStore,
                size: 56
            )

            VStack(spacing: 6) {
                Text(assistant.configuration.assistantName)
                    .font(.title2.weight(.semibold))
                Text(String(localized: "Configure Apple Intelligence or add a remote AI provider to start chatting.", bundle: .module))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            Button {
                onOpenProviders()
            } label: {
                Label(String(localized: "Configure AI Providers…", bundle: .module), systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            if !assistant.configuration.privacyFootnote.isEmpty {
                Text(assistant.configuration.privacyFootnote)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

public struct AssistantMacWelcomeView<SubtitleContent: View>: View {
    @Bindable var assistant: AssistantManager
    let onSelectPrompt: (AssistantPromptPreset) -> Void
    let subtitleContent: () -> SubtitleContent

    public init(
        assistant: AssistantManager,
        onSelectPrompt: @escaping (AssistantPromptPreset) -> Void,
        @ViewBuilder subtitleContent: @escaping () -> SubtitleContent
    ) {
        self.assistant = assistant
        self.onSelectPrompt = onSelectPrompt
        self.subtitleContent = subtitleContent
    }

    private var prompts: [AssistantPromptPreset] {
        assistant.configuration.defaultWelcomePrompts
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    AIProviderBadgeView(
                        selection: assistant.effectiveSelection(),
                        providerStore: assistant.providerStore,
                        size: 48
                    )
                    Text(assistant.configuration.assistantName)
                        .font(.title2.weight(.semibold))
                    subtitleContent()
                }
                .padding(.top, 24)

                if !prompts.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                        ForEach(prompts) { preset in
                            Button {
                                onSelectPrompt(preset)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Image(systemName: preset.systemImage)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                        Text(preset.title)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                    }
                                    Text(preset.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.primary.opacity(0.045))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: 660)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }
}

public extension AssistantMacWelcomeView where SubtitleContent == EmptyView {
    init(
        assistant: AssistantManager,
        onSelectPrompt: @escaping (AssistantPromptPreset) -> Void
    ) {
        self.init(
            assistant: assistant,
            onSelectPrompt: onSelectPrompt,
            subtitleContent: { EmptyView() }
        )
    }
}

// MARK: - Complete Drop-In macOS Workspace

public struct AssistantMacView<
    ScopeToolbarContent: View,
    LeadingComposerSettings: View,
    ExtraAttachActions: View,
    WelcomeSubtitle: View
>: View {
    @Bindable var assistant: AssistantManager
    var codeActions: AssistantMarkdownCodeActions

    let scopeToolbarContent: () -> ScopeToolbarContent
    let leadingComposerSettings: () -> LeadingComposerSettings
    let extraAttachActions: () -> ExtraAttachActions
    let welcomeSubtitle: () -> WelcomeSubtitle

    @State private var sidebarWidth: CGFloat = 248
    @State private var showSidebar = true
    @State private var attachments: [AssistantAttachment] = []
    @State private var showProvidersSheet = false
    @State private var showSkillsSheet = false
    @State private var showModelPopover = false
    @State private var showContextPopover = false
    @FocusState private var composerFocused: Bool
    @Namespace private var zoomNamespace

    public init(
        assistant: AssistantManager,
        codeActions: AssistantMarkdownCodeActions = AssistantMarkdownCodeActions(),
        @ViewBuilder scopeToolbarContent: @escaping () -> ScopeToolbarContent,
        @ViewBuilder leadingComposerSettings: @escaping () -> LeadingComposerSettings,
        @ViewBuilder extraAttachActions: @escaping () -> ExtraAttachActions,
        @ViewBuilder welcomeSubtitle: @escaping () -> WelcomeSubtitle
    ) {
        self.assistant = assistant
        self.codeActions = codeActions
        self.scopeToolbarContent = scopeToolbarContent
        self.leadingComposerSettings = leadingComposerSettings
        self.extraAttachActions = extraAttachActions
        self.welcomeSubtitle = welcomeSubtitle
    }

    private var activeSession: AssistantSession {
        assistant.activeSession
    }

    public var body: some View {
        HStack(spacing: 0) {
            if showSidebar {
                AssistantMacSidebar(
                    assistant: assistant,
                    onNewChat: {
                        assistant.createNewConversation()
                        composerFocused = true
                    },
                    onOpenProviders: { showProvidersSheet = true },
                    onOpenSkills: { showSkillsSheet = true }
                )
                .frame(width: sidebarWidth)

                AssistantSidebarResizeHandle(width: $sidebarWidth)
            }

            VStack(spacing: 0) {
                topBar
                Divider()
                mainStage
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $showProvidersSheet) {
            AssistantMacProvidersSheet(assistant: assistant)
        }
        .sheet(isPresented: $showSkillsSheet) {
            AssistantMacSkillsSheet(assistant: assistant)
        }
        .onChange(of: showProvidersSheet) { _, isShown in
            if !isShown { assistant.isComposerActive = true }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showSidebar.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.callout)
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Toggle Sidebar", bundle: .module))

            Text(assistant.activeConversation.icon)
                .font(.callout)
            Text(assistant.activeConversation.title)
                .font(.headline)
                .lineLimit(1)

            Spacer()

            scopeToolbarContent()

            Button {
                showModelPopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    AIProviderInlineIcon(
                        selection: assistant.effectiveSelection(),
                        providerStore: assistant.providerStore,
                        size: 13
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
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showModelPopover, arrowEdge: .bottom) {
                AssistantMacProviderModelPopover(
                    assistant: assistant,
                    conversationID: assistant.activeConversationID,
                    onOpenProvidersSheet: { showProvidersSheet = true }
                )
            }

            Button {
                assistant.createNewConversation()
                composerFocused = true
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.callout)
            }
            .buttonStyle(.borderless)
            .help(String(localized: "New Conversation", bundle: .module))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var mainStage: some View {
        VStack(spacing: 0) {
            if !assistant.isReadyToChat {
                AssistantMacSetupView(assistant: assistant) {
                    showProvidersSheet = true
                }
            } else if activeSession.hasVisibleMessages {
                AssistantTranscriptView(
                    assistant: assistant,
                    session: activeSession,
                    codeActions: codeActions,
                    zoomNamespace: zoomNamespace,
                    onEditToComposer: { text, restored in
                        assistant.draftText = text
                        attachments = restored
                        composerFocused = true
                    }
                )
            } else {
                AssistantMacWelcomeView(
                    assistant: assistant,
                    onSelectPrompt: { preset in
                        activeSession.send(preset.prompt)
                    },
                    subtitleContent: welcomeSubtitle
                )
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
                onTapContext: { showContextPopover = true },
                leadingSettings: leadingComposerSettings,
                extraAttachActions: extraAttachActions
            )
            .frame(maxWidth: 820)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .popover(isPresented: $showContextPopover, arrowEdge: .top) {
                AssistantMacContextUsagePopover(
                    assistant: assistant,
                    conversationID: assistant.activeConversationID
                )
            }
        }
    }
}

public extension AssistantMacView
where ScopeToolbarContent == EmptyView,
      LeadingComposerSettings == EmptyView,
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
            scopeToolbarContent: { EmptyView() },
            leadingComposerSettings: { EmptyView() },
            extraAttachActions: { EmptyView() },
            welcomeSubtitle: { EmptyView() }
        )
    }
}
#endif
