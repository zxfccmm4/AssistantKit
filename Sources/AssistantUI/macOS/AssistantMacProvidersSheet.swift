//
//  AssistantMacProvidersSheet.swift
//  AssistantUI
//
//  Two-column Master-Detail macOS sheet for configuring Apple Intelligence
//  (On-Device & PCC), remote AI providers (2-column brand preset gallery,
//  customizable brand/symbol icon picker, model presets popover, Fetch Models,
//  optional API key support with show/hide toggle, live connection testing with
//  latency), and Assistant memory/context preferences.
//

import AssistantKit
import SwiftUI

#if os(macOS)

public struct AssistantMacProvidersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.assistantTheme) private var theme
    @Bindable var assistant: AssistantManager

    private enum Selection: Hashable {
        case appleIntelligence
        case provider(String)
        case addNew
        case preferences
    }

    @State private var selection: Selection = .appleIntelligence
    @State private var kind: AIProviderKind = .anthropic
    @State private var name = ""
    @State private var baseURL = ""
    @State private var appendV1Suffix = true
    @State private var model = ""
    @State private var apiKey = ""
    @State private var showAPIKey = false
    @State private var customUserAgent = ""
    @State private var customIcon: AIProviderCustomIcon?
    @State private var isEnabled = true
    @State private var discoveredModels: [String] = []
    @State private var sortedModelChoices: [String] = []
    @State private var showModelPresetsPopover = false
    @State private var showIconPicker = false
    @State private var isTesting = false
    @State private var isFetchingModels = false
    @State private var testResult: AIProviderTestResult?
    @State private var fetchError: String?

    public init(assistant: AssistantManager) {
        self.assistant = assistant
    }

    private var store: AIProviderStore { assistant.providerStore }
    private var appleStatus: AppleIntelligenceStatus { store.appleIntelligenceStatus }
    private var pccStatus: ApplePrivateCloudComputeStatus { store.privateCloudComputeStatus }

    private var editingProviderID: String? {
        if case let .provider(id) = selection { return id }
        return nil
    }

    private var draftConfig: AIProviderConfig {
        let trimmedUA = customUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        return AIProviderConfig(
            id: editingProviderID ?? UUID().uuidString,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.displayName : name,
            kind: kind,
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.defaultBaseURL : baseURL,
            appendV1Suffix: appendV1Suffix,
            model: model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.defaultModel : model,
            availableModels: discoveredModels.isEmpty ? kind.recommendedModels : discoveredModels,
            customUserAgent: trimmedUA.isEmpty ? nil : trimmedUA,
            customIcon: customIcon,
            isEnabled: isEnabled
        )
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Sheet title bar
            HStack {
                Text(String(localized: "AI Providers & Preferences", bundle: .module))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            AssistantHairline()

            HStack(spacing: 0) {
                leftRail
                    .frame(width: 244)

                AssistantHairline(vertical: true)

                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            AssistantHairline()

            HStack {
                if !assistant.configuration.privacyFootnote.isEmpty {
                    Text(assistant.configuration.privacyFootnote)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Done", bundle: .module)) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 780, height: 590)
        .onAppear {
            selectInitialItem()
        }
        .task {
            await store.refreshAppleIntelligenceAvailability()
        }
        .onChange(of: discoveredModels) { _, _ in
            rebuildModelChoices()
        }
        .onChange(of: kind) { _, _ in
            rebuildModelChoices()
        }
        .sheet(isPresented: $showIconPicker) {
            AIProviderIconPickerSheet(kind: kind, customIcon: $customIcon)
        }
    }

    // MARK: - Left Master Rail

    private var leftRail: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        AssistantCapsLabel(String(localized: "On-Device", bundle: .module))
                            .padding(.horizontal, 10)

                        railRow(
                            title: String(localized: "Apple Intelligence", bundle: .module),
                            subtitle: appleStatus == .available
                                ? String(localized: "Ready", bundle: .module)
                                : String(localized: "Unavailable", bundle: .module),
                            source: .appleIntelligence,
                            isSelected: selection == .appleIntelligence,
                            isActive: store.activeSelection == .appleIntelligence
                                || store.activeSelection == .applePrivateCloudCompute
                        ) {
                            selection = .appleIntelligence
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            AssistantCapsLabel(String(localized: "Remote Providers", bundle: .module))
                            Spacer()
                            Text("\(store.providers.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 10)

                        if store.providers.isEmpty {
                            Text(String(localized: "No remote providers configured yet.", bundle: .module))
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        } else {
                            ForEach(store.providers) { provider in
                                let isActive = store.activeSelection == .custom(providerId: provider.id)
                                railRow(
                                    title: provider.name,
                                    subtitle: provider.model,
                                    source: .from(provider: provider),
                                    isSelected: selection == .provider(provider.id),
                                    isActive: isActive
                                ) {
                                    selection = .provider(provider.id)
                                    loadForEditing(provider)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
            }

            AssistantHairline()

            VStack(spacing: 4) {
                Button {
                    selection = .addNew
                    resetForm(for: .anthropic)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                        Text(String(localized: "Add Provider", bundle: .module))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        selection == .addNew ? theme.accentFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    selection = .preferences
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(selection == .preferences ? theme.accentColor : .secondary)
                        Text(String(localized: "Assistant Preferences", bundle: .module))
                            .font(.system(size: 13))
                            .foregroundStyle(selection == .preferences ? theme.accentColor : .primary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        selection == .preferences ? theme.accentFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(8)
        }
        .background(theme.secondarySurfaceColor.opacity(0.45))
    }

    private func railRow(
        title: String,
        subtitle: String,
        source: AIProviderIconSource,
        isSelected: Bool,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                AIProviderBadgeView(source: source, badgeSize: .compact)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.88))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if isActive {
                    Circle()
                        .fill(AssistantTheme.successColor)
                        .frame(width: 7, height: 7)
                        .help(String(localized: "Active", bundle: .module))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                isSelected ? theme.accentFill : Color.clear,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? theme.accentColor.opacity(0.24) : Color.clear, lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        switch selection {
        case .appleIntelligence:
            appleIntelligenceDetail
        case let .provider(id):
            if let provider = store.provider(id: id) {
                remoteProviderEditor(existing: provider)
            } else {
                addNewProviderDetail
            }
        case .addNew:
            addNewProviderDetail
        case .preferences:
            preferencesDetail
        }
    }

    private var appleIntelligenceDetail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    AIProviderBadgeView(source: .appleIntelligence, badgeSize: .large)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(localized: "Apple Intelligence", bundle: .module))
                            .font(.system(size: 18, weight: .bold))
                        Text(String(localized: "Private, zero-configuration local inference powered by Apple Foundation Models.", bundle: .module))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(String(localized: "Apple Intelligence (On-Device)", bundle: .module))
                                    .font(.system(size: 13, weight: .semibold))
                                if store.activeSelection == .appleIntelligence {
                                    activeBadge
                                }
                            }
                            Text(appleStatus.localizedDescription)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button(store.activeSelection == .appleIntelligence
                            ? String(localized: "Active", bundle: .module)
                            : String(localized: "Use On-Device", bundle: .module))
                        {
                            store.selectActive(.appleIntelligence)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(appleStatus != .available || store.activeSelection == .appleIntelligence)
                    }

                    Divider()

                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(String(localized: "Apple Intelligence (PCC)", bundle: .module))
                                    .font(.system(size: 13, weight: .semibold))
                                if store.activeSelection == .applePrivateCloudCompute {
                                    activeBadge
                                }
                            }
                            Text(pccStatus.localizedDescription)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.privateCloudComputeEnabled },
                            set: { store.privateCloudComputeEnabled = $0 }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)

                        Button(store.activeSelection == .applePrivateCloudCompute
                            ? String(localized: "Active", bundle: .module)
                            : String(localized: "Use Private Cloud Compute", bundle: .module))
                        {
                            store.selectActive(.applePrivateCloudCompute)
                        }
                        .buttonStyle(.bordered)
                        .disabled(pccStatus != .available || !store.privateCloudComputeEnabled || store.activeSelection == .applePrivateCloudCompute)
                    }
                }
                .assistantCard(padding: 16, radius: 14)
            }
            .padding(20)
        }
    }

    private var addNewProviderDetail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Add Remote Provider", bundle: .module))
                        .font(.system(size: 18, weight: .bold))
                    Text(String(localized: "Choose a provider preset or configure any OpenAI-compatible or Anthropic Messages endpoint.", bundle: .module))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8),
                    ],
                    spacing: 8
                ) {
                    ForEach(AIProviderKind.allCases) { item in
                        let selected = kind == item
                        Button {
                            selectNewKind(item)
                        } label: {
                            HStack(spacing: 9) {
                                AIProviderBadgeView(kind: item, badgeSize: .compact)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.displayName)
                                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? theme.accentColor : .primary)
                                    Text(item.shortDescription)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(theme.accentColor)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                selected ? theme.accentFill : theme.secondarySurfaceColor.opacity(0.65),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(selected ? theme.accentColor.opacity(0.38) : theme.borderColor, lineWidth: selected ? 1 : 0.5)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                providerFormCard(existing: nil)
            }
            .padding(20)
        }
    }

    private func remoteProviderEditor(existing: AIProviderConfig) -> some View {
        let isActive = store.activeSelection == .custom(providerId: existing.id)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Button {
                        showIconPicker = true
                    } label: {
                        ZStack(alignment: .bottomTrailing) {
                            AIProviderBadgeView(
                                source: AIProviderIconSource.from(kind: kind, customIcon: customIcon),
                                badgeSize: .large
                            )
                            Image(systemName: "pencil.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.white, theme.accentColor)
                                .offset(x: 3, y: 3)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Customize Icon", bundle: .module))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(existing.name)
                                .font(.system(size: 18, weight: .bold))
                            if isActive {
                                activeBadge
                            }
                            Text(existing.kind.protocolBadgeText)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                        Text(draftConfig.resolvedBaseURL)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !isActive {
                        Button(String(localized: "Set Active", bundle: .module)) {
                            saveProvider(existing: existing)
                            store.selectActive(.custom(providerId: existing.id))
                        }
                        .buttonStyle(.bordered)
                        .disabled(!isEnabled)
                    }

                    Button(role: .destructive) {
                        store.deleteProvider(id: existing.id)
                        selectInitialItem()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .help(String(localized: "Delete Provider", bundle: .module))
                }

                providerFormCard(existing: existing)
            }
            .padding(20)
        }
    }

    private func providerFormCard(existing: AIProviderConfig?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                AssistantCapsLabel(String(localized: "Display Name", bundle: .module))
                TextField(String(localized: "Name", bundle: .module), text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 5) {
                AssistantCapsLabel(String(localized: "Endpoint", bundle: .module))
                TextField(String(localized: "Base URL", bundle: .module), text: $baseURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                Toggle(String(localized: "Append /v1 suffix", bundle: .module), isOn: $appendV1Suffix)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                AssistantCapsLabel(String(localized: "Model", bundle: .module))
                HStack(spacing: 8) {
                    TextField(String(localized: "Model ID", bundle: .module), text: $model)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))

                    if !sortedModelChoices.isEmpty {
                        Button {
                            showModelPresetsPopover.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Text(String(localized: "Presets", bundle: .module))
                                Text("(\(sortedModelChoices.count))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.bordered)
                        .fixedSize()
                        .popover(isPresented: $showModelPresetsPopover, arrowEdge: .bottom) {
                            AssistantMacModelPresetsPopover(
                                models: sortedModelChoices,
                                recommended: Set(kind.recommendedModels),
                                selectedModel: $model
                            ) {
                                showModelPresetsPopover = false
                            }
                        }
                    }

                    Button {
                        fetchModels()
                    } label: {
                        if isFetchingModels {
                            ProgressView().controlSize(.mini)
                        } else {
                            Text(String(localized: "Fetch Models", bundle: .module))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isFetchingModels)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                AssistantCapsLabel(
                    kind.requiresAPIKey
                        ? String(localized: "API Key", bundle: .module)
                        : String(localized: "API Key (optional)", bundle: .module)
                )
                HStack(spacing: 6) {
                    if showAPIKey {
                        TextField(
                            kind.requiresAPIKey
                                ? String(localized: "API Key", bundle: .module)
                                : String(localized: "API Key (optional)", bundle: .module),
                            text: $apiKey
                        )
                        .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField(
                            kind.requiresAPIKey
                                ? String(localized: "API Key", bundle: .module)
                                : String(localized: "API Key (optional)", bundle: .module),
                            text: $apiKey
                        )
                        .textFieldStyle(.roundedBorder)
                    }

                    Button {
                        showAPIKey.toggle()
                    } label: {
                        Image(systemName: showAPIKey ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                AssistantCapsLabel(String(localized: "Advanced", bundle: .module))
                TextField(String(localized: "Custom User-Agent (optional)", bundle: .module), text: $customUserAgent)
                    .textFieldStyle(.roundedBorder)
                if existing != nil {
                    Toggle(String(localized: "Enabled", bundle: .module), isOn: $isEnabled)
                        .font(.system(size: 12))
                }
            }

            if let result = testResult {
                HStack(spacing: 7) {
                    Image(systemName: result.succeeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(result.succeeded ? AssistantTheme.successColor : AssistantTheme.dangerColor)
                    Text(result.succeeded ? "\(result.message) (\(result.latencyMs) ms)" : result.message)
                        .font(.system(size: 11))
                        .foregroundStyle(result.succeeded ? AssistantTheme.successColor : AssistantTheme.dangerColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    (result.succeeded ? AssistantTheme.successColor : AssistantTheme.dangerColor).opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            }

            if let fetchError {
                Text(fetchError)
                    .font(.system(size: 11))
                    .foregroundStyle(AssistantTheme.dangerColor)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    runConnectionTest()
                } label: {
                    if isTesting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Label(String(localized: "Test Connection", bundle: .module), systemImage: "bolt.horizontal")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isTesting)

                Spacer()

                Button(existing == nil
                    ? String(localized: "Add Provider", bundle: .module)
                    : String(localized: "Save", bundle: .module))
                {
                    saveProvider(existing: existing)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .assistantCard(padding: 16, radius: 14)
    }

    private var preferencesDetail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Assistant Preferences", bundle: .module))
                        .font(.system(size: 18, weight: .bold))
                    Text(String(localized: "Control how the assistant displays reasoning steps, compacts long conversations, and shares memory across sessions.", bundle: .module))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $assistant.inlineActivityStepsEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Show Activity Steps Inline", bundle: .module))
                                .font(.system(size: 13, weight: .semibold))
                            Text(String(localized: "List reasoning steps and tool calls directly inside each reply instead of folding them.", bundle: .module))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    Toggle(isOn: $assistant.autoCompactContextEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Auto-Compact Long Context", bundle: .module))
                                .font(.system(size: 13, weight: .semibold))
                            Text(String(localized: "Summarize older turns in place automatically as a conversation approaches the token budget.", bundle: .module))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    Toggle(isOn: $assistant.crossSessionMemoryEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Cross-Session Memory", bundle: .module))
                                .font(.system(size: 13, weight: .semibold))
                            Text(String(localized: "Include concise summaries from recent conversations as background context.", bundle: .module))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(localized: "Context Token Budget", bundle: .module))
                            .font(.system(size: 13, weight: .semibold))
                        HStack(spacing: 6) {
                            ForEach(assistant.configuration.contextTokenBudgetPresets, id: \.self) { preset in
                                let selected = assistant.contextTokenBudget == preset
                                Button {
                                    assistant.contextTokenBudget = preset
                                } label: {
                                    Text(AssistantMacContextUsagePopover.formatCompactTokens(preset))
                                        .font(.system(size: 12, weight: selected ? .semibold : .medium).monospacedDigit())
                                        .foregroundStyle(selected ? .white : .secondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(
                                            selected ? theme.accentSolid : theme.secondarySurfaceColor,
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "Send Shortcut", bundle: .module))
                            .font(.system(size: 13, weight: .semibold))
                        Picker("", selection: $assistant.composerSendBehavior) {
                            ForEach(AssistantComposerSendBehavior.allCases, id: \.self) { mode in
                                Text(mode.localizedTitle).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    Divider()

                    Toggle(isOn: $assistant.pasteLargeTextAsAttachment) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Paste Large Text as File", bundle: .module))
                                .font(.system(size: 13, weight: .semibold))
                            Text(String(localized: "Automatically convert long clipboard text into a text attachment instead of crowding the input box.", bundle: .module))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    Toggle(isOn: $assistant.includeDynamicSystemInfo) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Runtime System Prompt", bundle: .module))
                                .font(.system(size: 13, weight: .semibold))
                            Text(String(localized: "Include current date and active model in system instructions. Turn off to maximize provider Prompt Caching.", bundle: .module))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "Additional System Prompt", bundle: .module))
                            .font(.system(size: 13, weight: .semibold))
                        Text(String(localized: "Appended to the system prompt on every conversation (e.g. reply language or formatting preferences).", bundle: .module))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextEditor(text: $assistant.additionalSystemPrompt)
                            .font(.system(size: 12))
                            .frame(minHeight: 68, maxHeight: 120)
                            .padding(6)
                            .background(theme.secondarySurfaceColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(theme.borderColor, lineWidth: 0.5)
                            )
                    }
                }
                .assistantCard(padding: 16, radius: 14)

                mcpServersCard
            }
            .padding(20)
        }
    }

    @State private var newMCPName = ""
    @State private var newMCPEndpoint = ""

    private var mcpServersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "MCP Servers", bundle: .module))
                        .font(.system(size: 14, weight: .semibold))
                    Text(String(localized: "Connect external Model Context Protocol servers over HTTP/SSE to extend Agent tools.", bundle: .module))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !assistant.mcpService.servers.isEmpty {
                    Button {
                        Task { await assistant.mcpService.refreshAllEnabledServers() }
                    } label: {
                        Label(String(localized: "Refresh", bundle: .module), systemImage: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if assistant.mcpService.servers.isEmpty {
                Text(String(localized: "No MCP servers configured yet.", bundle: .module))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(assistant.mcpService.servers) { server in
                    HStack(spacing: 10) {
                        Toggle("", isOn: Binding(
                            get: { server.isEnabled },
                            set: { _ in assistant.mcpService.toggleEnabled(id: server.id) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(server.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                let count = assistant.mcpService.discoveredTools[server.id]?.count ?? 0
                                if count > 0 {
                                    Text(String(localized: "\(count) tools", bundle: .module))
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(theme.accentColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(theme.accentFill, in: Capsule())
                                }
                            }
                            Text(server.endpointURL)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let err = assistant.mcpService.lastErrors[server.id] {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                                    .lineLimit(2)
                            }
                        }

                        Spacer()

                        Button {
                            Task { await assistant.mcpService.refreshTools(for: server.id) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)

                        Button(role: .destructive) {
                            assistant.mcpService.delete(id: server.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(10)
                    .background(theme.secondarySurfaceColor.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            HStack(spacing: 8) {
                TextField(String(localized: "Server Name", bundle: .module), text: $newMCPName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                TextField("https://example.com/mcp", text: $newMCPEndpoint)
                    .textFieldStyle(.roundedBorder)
                Button(String(localized: "Add", bundle: .module)) {
                    let trimmedURL = newMCPEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedURL.isEmpty else { return }
                    let name = newMCPName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let created = assistant.mcpService.upsert(
                        AssistantMCPServerConfig(
                            name: name.isEmpty ? "MCP" : name,
                            endpointURL: trimmedURL
                        )
                    )
                    newMCPName = ""
                    newMCPEndpoint = ""
                    Task { await assistant.mcpService.refreshTools(for: created.id) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(newMCPEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .assistantCard(padding: 16, radius: 14)
    }

    private var activeBadge: some View {
        Text(String(localized: "Active", bundle: .module))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(theme.accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(theme.accentFill, in: Capsule())
    }

    // MARK: - Form Actions

    private func selectInitialItem() {
        switch store.activeSelection {
        case let .custom(id):
            if let provider = store.provider(id: id) {
                selection = .provider(provider.id)
                loadForEditing(provider)
                return
            }
        case .appleIntelligence, .applePrivateCloudCompute:
            if store.isAppleIntelligenceReady || store.isPrivateCloudComputeReady {
                selection = .appleIntelligence
                return
            }
        }
        if let first = store.providers.first {
            selection = .provider(first.id)
            loadForEditing(first)
        } else {
            selection = .addNew
            resetForm(for: .anthropic)
        }
    }

    private func selectNewKind(_ next: AIProviderKind) {
        kind = next
        name = next.displayName
        baseURL = next.defaultBaseURL
        appendV1Suffix = next.defaultAppendV1Suffix
        model = next.defaultModel
        apiKey = ""
        customUserAgent = ""
        customIcon = nil
        isEnabled = true
        discoveredModels = next.recommendedModels
        testResult = nil
        fetchError = nil
        rebuildModelChoices()
    }

    private func resetForm(for defaultKind: AIProviderKind = .anthropic) {
        apiKey = ""
        showAPIKey = false
        selectNewKind(defaultKind)
    }

    private func rebuildModelChoices() {
        sortedModelChoices = Array(Set(discoveredModels + kind.recommendedModels)).sorted()
    }

    private func loadForEditing(_ provider: AIProviderConfig) {
        kind = provider.kind
        name = provider.name
        baseURL = provider.baseURL
        appendV1Suffix = provider.appendV1Suffix
        model = provider.model
        customUserAgent = provider.customUserAgent ?? ""
        customIcon = provider.customIcon
        isEnabled = provider.isEnabled
        discoveredModels = provider.availableModels
        rebuildModelChoices()
        apiKey = ""
        showAPIKey = false
        testResult = nil
        fetchError = nil
        let targetID = provider.id
        Task { @MainActor in
            let fetched = await store.apiKeyAsync(for: targetID)
            guard editingProviderID == targetID, apiKey.isEmpty else { return }
            apiKey = fetched ?? ""
        }
    }

    private func saveProvider(existing: AIProviderConfig?) {
        let cfg = draftConfig
        if existing != nil {
            try? store.updateProvider(cfg, apiKey: apiKey)
            selection = .provider(cfg.id)
        } else {
            try? store.addProvider(cfg, apiKey: apiKey, makeActive: true)
            selection = .provider(cfg.id)
            if let created = store.provider(id: cfg.id) {
                loadForEditing(created)
            }
        }
    }

    private func runConnectionTest() {
        isTesting = true
        testResult = nil
        fetchError = nil
        let cfg = draftConfig
        let keyOverride = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let result = await store.testConnection(for: cfg, apiKeyOverride: keyOverride)
            testResult = result
            if !result.discoveredModels.isEmpty {
                discoveredModels = result.discoveredModels
            }
            isTesting = false
        }
    }

    private func fetchModels() {
        isFetchingModels = true
        fetchError = nil
        let cfg = draftConfig
        let keyOverride = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let models = try await store.fetchModels(for: cfg, apiKeyOverride: keyOverride)
                if !models.isEmpty {
                    discoveredModels = models
                    if model.isEmpty { model = models[0] }
                }
            } catch {
                fetchError = error.localizedDescription
            }
            isFetchingModels = false
        }
    }
}
#endif
