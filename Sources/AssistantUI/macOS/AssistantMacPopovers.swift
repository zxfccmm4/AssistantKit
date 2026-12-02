//
//  AssistantMacPopovers.swift
//  AssistantUI
//
//  Brand-rich macOS popovers for Provider/Model switching, Context Window &
//  Memory controls, and searchable Model Preset filtering.
//

import AssistantKit
import SwiftUI

#if os(macOS)

// MARK: - Searchable Provider & Model Popover

public struct AssistantMacProviderModelPopover: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.assistantTheme) private var theme

    @Bindable var assistant: AssistantManager
    let conversationID: UUID
    let onOpenProvidersSheet: () -> Void

    @State private var expandedProviderID: String?
    @State private var modelSearch = ""

    public init(
        assistant: AssistantManager,
        conversationID: UUID,
        onOpenProvidersSheet: @escaping () -> Void
    ) {
        self.assistant = assistant
        self.conversationID = conversationID
        self.onOpenProvidersSheet = onOpenProvidersSheet
    }

    private var providerStore: AIProviderStore { assistant.providerStore }
    private var appleReady: Bool { providerStore.isAppleIntelligenceReady }
    private var pccReady: Bool { providerStore.isPrivateCloudComputeReady }

    private var effectiveSelection: AIActiveSelection {
        assistant.effectiveSelection(for: conversationID)
    }

    private var activeCustomProviderID: String? {
        if case let .custom(id) = effectiveSelection { return id }
        return nil
    }

    private var selectedProviderForModels: AIProviderConfig? {
        let targetID = expandedProviderID ?? activeCustomProviderID
        return targetID.flatMap { providerStore.provider(id: $0) }
    }

    private var filteredModels: [String] {
        guard let provider = selectedProviderForModels else { return [] }
        let all = provider.mergedModels
        let q = modelSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.lowercased().contains(q) }
    }

    public static func formatCompactTokens(_ tokens: Int) -> String {
        AssistantMacContextUsagePopover.formatCompactTokens(tokens)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                AssistantCapsLabel(String(localized: "Providers", bundle: .module))
                    .padding(.horizontal, 6)

                if appleReady {
                    providerRow(
                        title: String(localized: "Apple Intelligence (On-Device)", bundle: .module),
                        subtitle: String(localized: "Private on-device model", bundle: .module),
                        source: .appleIntelligence,
                        selected: effectiveSelection == .appleIntelligence
                    ) {
                        assistant.setActiveConversationProvider(.appleIntelligence)
                        dismiss()
                    }
                }
                if pccReady {
                    providerRow(
                        title: String(localized: "Apple Intelligence (PCC)", bundle: .module),
                        subtitle: String(localized: "Private Cloud Compute", bundle: .module),
                        source: .appleIntelligence,
                        selected: effectiveSelection == .applePrivateCloudCompute
                    ) {
                        assistant.setActiveConversationProvider(.applePrivateCloudCompute)
                        dismiss()
                    }
                }

                if !providerStore.enabledProviders.isEmpty {
                    if appleReady || pccReady { Divider().padding(.vertical, 2) }
                    ForEach(providerStore.enabledProviders) { provider in
                        let isActive = effectiveSelection == .custom(providerId: provider.id)
                        let isInspecting = selectedProviderForModels?.id == provider.id
                        HStack(spacing: 6) {
                            providerRow(
                                title: provider.name,
                                subtitle: provider.model,
                                source: .from(provider: provider),
                                selected: isActive
                            ) {
                                assistant.setActiveConversationProvider(.custom(providerId: provider.id), modelOverride: provider.model)
                                expandedProviderID = provider.id
                                if provider.mergedModels.count <= 1 {
                                    dismiss()
                                }
                            }

                            if provider.mergedModels.count > 1 {
                                Button {
                                    expandedProviderID = provider.id
                                    modelSearch = ""
                                } label: {
                                    Text("\(provider.mergedModels.count)")
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(isInspecting ? theme.accentColor : .secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(
                                            isInspecting ? theme.accentFill : Color.primary.opacity(0.06),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(String(localized: "Browse models", bundle: .module))
                            }
                        }
                    }
                }
            }

            if let provider = selectedProviderForModels, provider.mergedModels.count > 1 {
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        AssistantCapsLabel(String(localized: "\(provider.name) Models", bundle: .module))
                        Spacer()
                        Text("\(filteredModels.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 4)

                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                        TextField(String(localized: "Search models…", bundle: .module), text: $modelSearch)
                            .textFieldStyle(.plain)
                            .font(.caption)
                        if !modelSearch.isEmpty {
                            Button { modelSearch = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(theme.secondarySurfaceColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(theme.borderColor, lineWidth: 0.5)
                    )

                    let activeModel = effectiveSelection == .custom(providerId: provider.id)
                        ? assistant.activeModelLabel(for: conversationID)
                        : provider.model
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(filteredModels, id: \.self) { m in
                                let isCurrent = effectiveSelection == .custom(providerId: provider.id) && activeModel == m
                                Button {
                                    assistant.setActiveConversationModel(m, for: provider.id)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: isCurrent ? "checkmark" : "cpu")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(isCurrent ? theme.accentColor : .secondary.opacity(0.6))
                                            .frame(width: 14)
                                        Text(m)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(isCurrent ? theme.accentColor : .primary)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 4)
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 5)
                                    .background(
                                        isCurrent ? theme.accentFill : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }

            Divider()

            Button {
                dismiss()
                onOpenProvidersSheet()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Manage AI Providers…", bundle: .module))
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 344)
    }

    private func providerRow(
        title: String,
        subtitle: String?,
        source: AIProviderIconSource,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                AIProviderBadgeView(source: source, badgeSize: .compact)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? theme.accentColor : .primary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 4)

                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accentColor)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                selected ? theme.accentFill : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Context Window & Memory Popover

public struct AssistantMacContextUsagePopover: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.assistantTheme) private var theme

    @Bindable var assistant: AssistantManager
    let conversationID: UUID

    public init(assistant: AssistantManager, conversationID: UUID) {
        self.assistant = assistant
        self.conversationID = conversationID
    }

    private var usage: AssistantManager.ContextUsageSnapshot {
        assistant.cachedContextUsage(for: conversationID)
    }

    private var ratio: Double {
        usage.budget > 0 ? min(1.0, max(0.0, Double(usage.usedTokens) / Double(usage.budget))) : 0
    }

    private var tint: Color {
        if ratio >= 0.90 { return AssistantTheme.dangerColor }
        if ratio >= 0.75 { return AssistantTheme.warningColor }
        return theme.accentColor
    }

    private var session: AssistantSession {
        assistant.session(for: conversationID)
    }

    public static func formatCompactTokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            let m = Double(count) / 1_000_000
            return m == floor(m) ? "\(Int(m))M" : String(format: "%.1fM", m)
        }
        if count >= 1_000 {
            return "\(Int((Double(count) / 1_000).rounded()))K"
        }
        return "\(count)"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.10), lineWidth: 3.5)
                    Circle()
                        .trim(from: 0, to: max(0.02, ratio))
                        .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int((ratio * 100).rounded()))%")
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.primary)
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(String(localized: "Context Window", bundle: .module))
                            .font(.system(size: 13, weight: .semibold))
                        if usage.isCompacted {
                            Text(String(localized: "Compacted", bundle: .module))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(theme.accentFill, in: Capsule())
                        }
                    }
                    Text(String(localized: "Estimated \(Self.formatCompactTokens(usage.usedTokens)) tokens of \(Self.formatCompactTokens(usage.budget)) budget", bundle: .module))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                AssistantCapsLabel(String(localized: "Token Budget", bundle: .module))
                HStack(spacing: 4) {
                    ForEach(assistant.configuration.contextTokenBudgetPresets, id: \.self) { preset in
                        let selected = assistant.contextTokenBudget == preset
                        Button {
                            assistant.contextTokenBudget = preset
                        } label: {
                            Text(Self.formatCompactTokens(preset))
                                .font(.system(size: 11, weight: selected ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(selected ? .white : .secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    selected ? theme.accentSolid : theme.secondarySurfaceColor,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle(String(localized: "Auto-Compact Long Context", bundle: .module), isOn: $assistant.autoCompactContextEnabled)
                    .font(.system(size: 13))
                Toggle(String(localized: "Cross-Session Memory", bundle: .module), isOn: $assistant.crossSessionMemoryEnabled)
                    .font(.system(size: 13))
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    dismiss()
                    session.compactContextNow()
                } label: {
                    Label(String(localized: "Compact In-Place", bundle: .module), systemImage: "arrow.down.right.and.arrow.up.left")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(session.isStreaming || session.isCompactingContext || session.messages.count < 10)

                Spacer()

                Button {
                    dismiss()
                    assistant.compressConversation(conversationID)
                } label: {
                    Text(String(localized: "New Compressed Chat", bundle: .module))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(session.isStreaming || session.messages.isEmpty)
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear {
            assistant.scheduleContextUsageRefresh(for: conversationID)
        }
    }
}

// MARK: - Searchable Model Presets Popover

public struct AssistantMacModelPresetsPopover: View {
    @Environment(\.assistantTheme) private var theme

    public let models: [String]
    public let recommended: Set<String>
    @Binding public var selectedModel: String
    public let onSelect: () -> Void

    @State private var search = ""

    public init(
        models: [String],
        recommended: Set<String>,
        selectedModel: Binding<String>,
        onSelect: @escaping () -> Void
    ) {
        self.models = models
        self.recommended = recommended
        self._selectedModel = selectedModel
        self.onSelect = onSelect
    }

    private var filtered: [String] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return models }
        return models.filter { $0.lowercased().contains(q) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(String(localized: "Select Model", bundle: .module))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(filtered.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            TextField(String(localized: "Filter models…", bundle: .module), text: $search)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(filtered, id: \.self) { m in
                        let isCurrent = selectedModel == m
                        Button {
                            selectedModel = m
                            onSelect()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isCurrent ? "checkmark" : "cpu")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(isCurrent ? theme.accentColor : .secondary)
                                    .frame(width: 14)
                                Text(m)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(isCurrent ? theme.accentColor : .primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                if recommended.contains(m) {
                                    Text(String(localized: "Recommended", bundle: .module))
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(theme.accentColor)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(theme.accentFill, in: Capsule())
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(
                                isCurrent ? theme.accentFill : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 280)
        }
        .padding(12)
        .frame(width: 320)
    }
}
#endif
