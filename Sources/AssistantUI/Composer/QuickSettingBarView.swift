//
//  QuickSettingBarView.swift
//  AssistantUI
//
//  Compact, cross-platform control strip above the composer input for switching
//  Ask/Agent mode, toggling tool groups, opening skills, inspecting context,
//  attaching files, and hosting an optional leading scope control.
//

import AssistantKit
import SwiftUI

public struct QuickSettingBarView<LeadingContent: View, ExtraAttachContent: View>: View {
    @Bindable var assistant: AssistantManager
    let conversationID: UUID
    let onAttachFiles: () -> Void
    let onOpenSkills: (() -> Void)?
    let onTapContext: (() -> Void)?
    let leadingContent: () -> LeadingContent
    let extraAttachContent: () -> ExtraAttachContent

    @State private var showToolsPopover = false

    public init(
        assistant: AssistantManager,
        conversationID: UUID,
        onAttachFiles: @escaping () -> Void,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil,
        @ViewBuilder leadingContent: @escaping () -> LeadingContent,
        @ViewBuilder extraAttachContent: @escaping () -> ExtraAttachContent
    ) {
        self.assistant = assistant
        self.conversationID = conversationID
        self.onAttachFiles = onAttachFiles
        self.onOpenSkills = onOpenSkills
        self.onTapContext = onTapContext
        self.leadingContent = leadingContent
        self.extraAttachContent = extraAttachContent
    }

    private var mode: AssistantInteractionMode {
        assistant.interactionMode(for: conversationID)
    }

    private var toolsEnabled: Bool {
        assistant.toolsEnabled(for: conversationID)
    }

    private var usageSnapshot: AssistantManager.ContextUsageSnapshot {
        assistant.cachedContextUsage(for: conversationID)
    }

    private var usageRatio: Double {
        guard usageSnapshot.budget > 0 else { return 0 }
        return min(1.0, Double(usageSnapshot.usedTokens) / Double(usageSnapshot.budget))
    }

    private var pinnedCount: Int {
        assistant.conversation(id: conversationID)?.pinnedSkillIDs.count ?? 0
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                leadingContent()

                if assistant.configuration.supportsAskMode {
                    modeControl
                }

                if !assistant.availableToolGroups.isEmpty {
                    toolsButton
                }

                if onOpenSkills != nil || !assistant.skillStore.skills.isEmpty {
                    skillsMenu
                }

                if let onTapContext {
                    contextButton(action: onTapContext)
                }

                attachControl
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    private var modeControl: some View {
        Menu {
            ForEach(AssistantInteractionMode.allCases, id: \.self) { option in
                Button {
                    assistant.setInteractionMode(option, for: conversationID)
                } label: {
                    Label(option.localizedTitle, systemImage: option.systemImage)
                }
            }
        } label: {
            chipLabel(
                title: mode.localizedTitle,
                systemImage: mode.systemImage,
                isActive: mode == .agent,
                tint: mode == .agent ? .accentColor : .secondary
            )
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .fixedSize()
        #endif
        .help(mode == .agent
            ? String(localized: "Agent mode can call enabled tools", bundle: .module)
            : String(localized: "Ask mode is read-only", bundle: .module))
    }

    private var toolsButton: some View {
        Button {
            showToolsPopover.toggle()
        } label: {
            let activeCount = toolsEnabled ? assistant.enabledToolGroupIDs.count : 0
            let title = activeCount > 0
                ? String(localized: "Tools (\(activeCount))", bundle: .module)
                : String(localized: "Tools", bundle: .module)
            chipLabel(
                title: title,
                systemImage: "wrench.and.screwdriver",
                isActive: toolsEnabled && activeCount > 0,
                tint: toolsEnabled ? .accentColor : .secondary
            )
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showToolsPopover, arrowEdge: .top) {
            toolsPopoverContent
        }
    }

    private var toolsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { assistant.toolsEnabled(for: conversationID) },
                set: { assistant.setToolsEnabled($0, for: conversationID) }
            )) {
                Text(String(localized: "Enable Tools in This Chat", bundle: .module))
                    .font(.callout.weight(.semibold))
            }

            Divider()

            ForEach(assistant.availableToolGroups) { group in
                let isEnabled = assistant.enabledToolGroupIDs.contains(group.id)
                Button {
                    assistant.toggleToolGroup(group.id, in: conversationID)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)
                        Image(systemName: group.systemImage)
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(group.displayName)
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.primary)
                            if !group.subtitle.isEmpty {
                                Text(group.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!assistant.toolsEnabled(for: conversationID))
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    @ViewBuilder
    private var skillsMenu: some View {
        if assistant.skillStore.enabledSkills.isEmpty, let onOpenSkills {
            Button(action: onOpenSkills) {
                chipLabel(
                    title: String(localized: "Skills", bundle: .module),
                    systemImage: "wand.and.stars",
                    isActive: false,
                    tint: .secondary
                )
            }
            .buttonStyle(.plain)
        } else {
            Menu {
                ForEach(assistant.skillStore.enabledSkills.prefix(16)) { skill in
                    let isPinned = assistant.conversation(id: conversationID)?.pinnedSkillIDs.contains(skill.id) == true
                    Button {
                        if conversationID == assistant.activeConversationID {
                            assistant.togglePinnedSkill(skill.id)
                        }
                    } label: {
                        HStack {
                            Text(skill.name)
                            if isPinned {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                if let onOpenSkills {
                    Divider()
                    Button {
                        onOpenSkills()
                    } label: {
                        Label(String(localized: "Manage Skills…", bundle: .module), systemImage: "slider.horizontal.3")
                    }
                }
            } label: {
                let title = pinnedCount > 0
                    ? String(localized: "Skills (\(pinnedCount))", bundle: .module)
                    : String(localized: "Skills", bundle: .module)
                chipLabel(
                    title: title,
                    systemImage: "wand.and.stars",
                    isActive: pinnedCount > 0,
                    tint: .purple
                )
            }
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .fixedSize()
            #endif
        }
    }

    private func contextButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            let pct = Int((usageRatio * 100).rounded())
            HStack(spacing: 4) {
                Gauge(value: usageRatio, in: 0 ... 1) {
                    EmptyView()
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(usageRatio > 0.85 ? .orange : .accentColor)
                .scaleEffect(0.45)
                .frame(width: 14, height: 14)

                Text("\(pct)%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
        }
        .buttonStyle(.plain)
        .help(String(localized: "Context Budget", bundle: .module))
    }

    @ViewBuilder
    private var attachControl: some View {
        if ExtraAttachContent.self == EmptyView.self {
            Button(action: onAttachFiles) {
                chipLabel(
                    title: String(localized: "Attach", bundle: .module),
                    systemImage: "paperclip",
                    isActive: false,
                    tint: .secondary
                )
            }
            .buttonStyle(.plain)
        } else {
            Menu {
                extraAttachContent()
                Button(action: onAttachFiles) {
                    Label(String(localized: "Attach Files or Images…", bundle: .module), systemImage: "doc.badge.plus")
                }
            } label: {
                chipLabel(
                    title: String(localized: "Attach", bundle: .module),
                    systemImage: "paperclip",
                    isActive: false,
                    tint: .secondary
                )
            }
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .fixedSize()
            #endif
        }
    }

    private func chipLabel(
        title: String,
        systemImage: String,
        isActive: Bool,
        tint: Color
    ) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption2.weight(.semibold))
            Text(title)
                .font(.caption2.weight(.medium))
        }
        .foregroundStyle(isActive ? tint : Color.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(isActive ? tint.opacity(0.12) : Color.primary.opacity(0.055))
        )
    }
}

public extension QuickSettingBarView where LeadingContent == EmptyView, ExtraAttachContent == EmptyView {
    init(
        assistant: AssistantManager,
        conversationID: UUID,
        onAttachFiles: @escaping () -> Void,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil
    ) {
        self.init(
            assistant: assistant,
            conversationID: conversationID,
            onAttachFiles: onAttachFiles,
            onOpenSkills: onOpenSkills,
            onTapContext: onTapContext,
            leadingContent: { EmptyView() },
            extraAttachContent: { EmptyView() }
        )
    }
}

public extension QuickSettingBarView where ExtraAttachContent == EmptyView {
    init(
        assistant: AssistantManager,
        conversationID: UUID,
        onAttachFiles: @escaping () -> Void,
        onOpenSkills: (() -> Void)? = nil,
        onTapContext: (() -> Void)? = nil,
        @ViewBuilder leadingContent: @escaping () -> LeadingContent
    ) {
        self.init(
            assistant: assistant,
            conversationID: conversationID,
            onAttachFiles: onAttachFiles,
            onOpenSkills: onOpenSkills,
            onTapContext: onTapContext,
            leadingContent: leadingContent,
            extraAttachContent: { EmptyView() }
        )
    }
}
