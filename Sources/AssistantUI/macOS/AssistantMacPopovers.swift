//
//  AssistantMacPopovers.swift
//  AssistantUI
//
//  Reusable macOS popovers for switching active provider/model and inspecting
//  or compacting conversation context budget.
//

import AssistantKit
import SwiftUI

#if os(macOS)

// MARK: - Provider & Model Popover

public struct AssistantMacProviderModelPopover: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var assistant: AssistantManager
    let conversationID: UUID
    let onOpenProvidersSheet: () -> Void

    @State private var searchText = ""

    public init(
        assistant: AssistantManager,
        conversationID: UUID,
        onOpenProvidersSheet: @escaping () -> Void
    ) {
        self.assistant = assistant
        self.conversationID = conversationID
        self.onOpenProvidersSheet = onOpenProvidersSheet
    }

    private var activeSelection: AIActiveSelection {
        assistant.effectiveSelection(for: conversationID)
    }

    public static func formatCompactTokens(_ tokens: Int) -> String {
        if tokens >= 1_000_000 {
            let value = Double(tokens) / 1_000_000.0
            return String(format: "%.1fM", value)
        }
        if tokens >= 1_000 {
            return "\(tokens / 1_000)K"
        }
        return "\(tokens)"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField(String(localized: "Filter models or providers…", bundle: .module), text: $searchText)
                .textFieldStyle(.roundedBorder)
                .padding(12)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    appleSection
                    ForEach(filteredProviders) { provider in
                        providerSection(provider)
                    }
                }
                .padding(12)
            }
            .frame(maxHeight: 360)

            Divider()

            HStack {
                Button {
                    dismiss()
                    onOpenProvidersSheet()
                } label: {
                    Label(String(localized: "Manage Providers…", bundle: .module), systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .frame(width: 310)
    }

    @ViewBuilder
    private var appleSection: some View {
        let appleReady = assistant.providerStore.isAppleIntelligenceReady
        let pccReady = assistant.providerStore.isPrivateCloudComputeReady
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let showApple = query.isEmpty || "apple intelligence on-device".contains(query)
        let showPCC = pccReady && (query.isEmpty || "apple private cloud compute pcc".contains(query))

        if showApple || showPCC {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Apple Intelligence", bundle: .module))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                if showApple {
                    modelRow(
                        title: String(localized: "On-Device Model", bundle: .module),
                        subtitle: assistant.providerStore.appleIntelligenceStatus.localizedDescription,
                        isSelected: activeSelection == .appleIntelligence,
                        isEnabled: appleReady,
                        leading: {
                            AIProviderInlineIcon(selection: .appleIntelligence, providerStore: assistant.providerStore, size: 14)
                        }
                    ) {
                        assistant.setActiveConversationProvider(.appleIntelligence)
                        dismiss()
                    }
                }

                if showPCC {
                    modelRow(
                        title: String(localized: "Private Cloud Compute", bundle: .module),
                        subtitle: assistant.providerStore.privateCloudComputeStatus.localizedDescription,
                        isSelected: activeSelection == .applePrivateCloudCompute,
                        isEnabled: true,
                        leading: {
                            AIProviderInlineIcon(selection: .applePrivateCloudCompute, providerStore: assistant.providerStore, size: 14)
                        }
                    ) {
                        assistant.setActiveConversationProvider(.applePrivateCloudCompute)
                        dismiss()
                    }
                }
            }
        }
    }

    private var filteredProviders: [AIProviderConfig] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let enabled = assistant.providerStore.enabledProviders
        guard !query.isEmpty else { return enabled }
        return enabled.filter { cfg in
            cfg.name.lowercased().contains(query)
                || cfg.model.lowercased().contains(query)
                || cfg.mergedModels.contains { $0.lowercased().contains(query) }
        }
    }

    private func providerSection(_ provider: AIProviderConfig) -> some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let models = provider.mergedModels.filter { model in
            query.isEmpty || model.lowercased().contains(query) || provider.name.lowercased().contains(query)
        }
        let activeModel = assistant.resolvedProviderConfig(for: conversationID, providerId: provider.id)?.model ?? provider.model

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                AIProviderInlineIcon(config: provider, size: 13)
                Text(provider.name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            ForEach(models, id: \.self) { model in
                let isSelected = activeSelection == .custom(providerId: provider.id) && activeModel == model
                modelRow(
                    title: model,
                    subtitle: nil,
                    isSelected: isSelected,
                    isEnabled: true,
                    leading: {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.caption)
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary.opacity(0.6))
                    }
                ) {
                    assistant.setActiveConversationModel(model, for: provider.id)
                    dismiss()
                }
            }
        }
    }

    private func modelRow<Leading: View>(
        title: String,
        subtitle: String?,
        isSelected: Bool,
        isEnabled: Bool,
        @ViewBuilder leading: () -> Leading,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 8) {
                leading()
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.callout)
                        .foregroundStyle(isEnabled ? .primary : .secondary)
                        .lineLimit(1)
                    if let subtitle, !isEnabled {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

// MARK: - Context Usage Popover

public struct AssistantMacContextUsagePopover: View {
    @Environment(\.dismiss) private var dismiss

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
        guard usage.budget > 0 else { return 0 }
        return min(1, Double(usage.usedTokens) / Double(usage.budget))
    }

    private var session: AssistantSession {
        assistant.session(for: conversationID)
    }

    public static func formatCompactTokens(_ tokens: Int) -> String {
        if tokens >= 1_000_000 {
            let value = Double(tokens) / 1_000_000.0
            return String(format: "%.1fM", value)
        }
        if tokens >= 1_000 {
            return "\(tokens / 1_000)K"
        }
        return "\(tokens)"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "Context Budget", bundle: .module))
                    .font(.headline)
                Spacer()
                Text("\(Int((ratio * 100).rounded()))%")
                    .font(.callout.monospacedDigit().weight(.semibold))
                    .foregroundStyle(ratio > 0.85 ? .orange : .secondary)
            }

            ProgressView(value: ratio, total: 1)
                .tint(ratio > 0.85 ? .orange : .accentColor)

            HStack {
                Text(String(localized: "~\(usage.usedTokens) tokens", bundle: .module))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(localized: "Limit: \(usage.budget)", bundle: .module))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if usage.isCompacted {
                Label(
                    String(localized: "Earlier turns rolled into compact memory.", bundle: .module),
                    systemImage: "arrow.down.right.and.arrow.up.left"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if usage.didPrune {
                Label(
                    String(localized: "Oldest turns trimmed to fit model budget.", bundle: .module),
                    systemImage: "scissors"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    session.compactContextNow()
                    dismiss()
                } label: {
                    Label(String(localized: "Compact Now", bundle: .module), systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .disabled(session.isStreaming || session.isCompactingContext || session.messages.count < 4)

                Button {
                    assistant.compressConversation(conversationID)
                    dismiss()
                } label: {
                    Label(String(localized: "Compress to New Chat", bundle: .module), systemImage: "rectangle.stack.badge.plus")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .disabled(session.messages.isEmpty)
            }
        }
        .padding(14)
        .frame(width: 310)
        .onAppear {
            assistant.scheduleContextUsageRefresh(for: conversationID)
        }
    }
}
#endif
