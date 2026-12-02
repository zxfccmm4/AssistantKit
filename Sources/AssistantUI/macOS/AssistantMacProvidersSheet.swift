//
//  AssistantMacProvidersSheet.swift
//  AssistantUI
//
//  Cross-featured macOS sheet for configuring Apple Intelligence, Private Cloud
//  Compute, remote API providers (OpenAI / Anthropic / Gemini / DeepSeek /
//  OpenRouter / Magpie / xAI / Ollama / Compatible), models, and agent memory.
//

import AssistantKit
import SwiftUI

#if os(macOS)

public struct AssistantMacProvidersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var assistant: AssistantManager

    private enum Selection: Hashable {
        case appleIntelligence
        case provider(String)
        case preferences
    }

    @State private var selection: Selection = .appleIntelligence
    @State private var showAddProvider = false

    public init(assistant: AssistantManager) {
        self.assistant = assistant
    }

    private var store: AIProviderStore {
        assistant.providerStore
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                masterSidebar
                    .frame(width: 220)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            bottomBar
        }
        .frame(minWidth: 720, idealWidth: 780, minHeight: 500, idealHeight: 560)
        .onAppear {
            if case let .custom(id) = store.activeSelection {
                selection = .provider(id)
            }
        }
        .sheet(isPresented: $showAddProvider) {
            AssistantMacAddProviderSheet(store: store) { createdID in
                selection = .provider(createdID)
            }
        }
    }

    private var masterSidebar: some View {
        List(selection: $selection) {
            Section(String(localized: "Built-in", bundle: .module)) {
                HStack(spacing: 8) {
                    AIProviderInlineIcon(selection: .appleIntelligence, providerStore: store, size: 15)
                    Text(String(localized: "Apple Intelligence", bundle: .module))
                    Spacer()
                    if store.activeSelection == .appleIntelligence || store.activeSelection == .applePrivateCloudCompute {
                        activeBadge
                    }
                }
                .tag(Selection.appleIntelligence)
            }

            Section(String(localized: "Remote Providers", bundle: .module)) {
                ForEach(store.providers) { provider in
                    HStack(spacing: 8) {
                        AIProviderInlineIcon(config: provider, size: 15)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(provider.name)
                                .lineLimit(1)
                            Text(provider.model)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if store.activeSelection == .custom(providerId: provider.id) {
                            activeBadge
                        }
                    }
                    .tag(Selection.provider(provider.id))
                }
            }

            Section(String(localized: "Assistant", bundle: .module)) {
                Label(String(localized: "Memory & Context", bundle: .module), systemImage: "brain.head.profile")
                    .tag(Selection.preferences)
            }
        }
        .listStyle(.sidebar)
    }

    private var activeBadge: some View {
        Circle()
            .fill(Color.green)
            .frame(width: 7, height: 7)
    }

    @ViewBuilder
    private var detailPane: some View {
        switch selection {
        case .appleIntelligence:
            appleIntelligenceDetail
        case let .provider(id):
            if let cfg = store.provider(id: id) {
                AssistantMacProviderEditor(store: store, config: cfg) {
                    selection = store.providers.first.map { .provider($0.id) } ?? .appleIntelligence
                }
            } else {
                Text(String(localized: "Select a provider", bundle: .module))
                    .foregroundStyle(.secondary)
            }
        case .preferences:
            preferencesDetail
        }
    }

    private var appleIntelligenceDetail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    AIProviderBadgeView(selection: .appleIntelligence, providerStore: store, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(localized: "Apple Intelligence", bundle: .module))
                            .font(.title3.weight(.semibold))
                        Text(store.appleIntelligenceStatus.localizedDescription)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if store.activeSelection == .appleIntelligence {
                        Label(String(localized: "Active", bundle: .module), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    } else if store.isAppleIntelligenceReady {
                        Button(String(localized: "Use On-Device", bundle: .module)) {
                            store.selectActive(.appleIntelligence)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        String(localized: "Enable Private Cloud Compute", bundle: .module),
                        isOn: Binding(
                            get: { store.privateCloudComputeEnabled },
                            set: { store.privateCloudComputeEnabled = $0 }
                        )
                    )
                    Text(store.privateCloudComputeStatus.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if store.isPrivateCloudComputeReady && store.activeSelection != .applePrivateCloudCompute {
                        Button(String(localized: "Use Private Cloud Compute", bundle: .module)) {
                            store.selectActive(.applePrivateCloudCompute)
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Text(assistant.configuration.privacyFootnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(22)
        }
    }

    private var preferencesDetail: some View {
        Form {
            Section(String(localized: "Memory & Context", bundle: .module)) {
                Toggle(
                    String(localized: "Cross-Session Memory", bundle: .module),
                    isOn: $assistant.crossSessionMemoryEnabled
                )
                Toggle(
                    String(localized: "Auto-Compact Long Chats", bundle: .module),
                    isOn: $assistant.autoCompactContextEnabled
                )
                Toggle(
                    String(localized: "Show Steps Inline by Default", bundle: .module),
                    isOn: $assistant.inlineActivityStepsEnabled
                )

                Picker(
                    String(localized: "Context Token Budget", bundle: .module),
                    selection: $assistant.contextTokenBudget
                ) {
                    ForEach(assistant.configuration.contextTokenBudgetPresets, id: \.self) { budget in
                        Text("\(budget / 1000)K tokens").tag(budget)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var bottomBar: some View {
        HStack {
            Button {
                showAddProvider = true
            } label: {
                Label(String(localized: "Add Provider…", bundle: .module), systemImage: "plus")
            }
            .buttonStyle(.bordered)

            Spacer()

            Button(String(localized: "Done", bundle: .module)) {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Provider Editor

private struct AssistantMacProviderEditor: View {
    let store: AIProviderStore
    let config: AIProviderConfig
    let onDeleted: () -> Void

    @State private var name: String = ""
    @State private var baseURL: String = ""
    @State private var appendV1: Bool = true
    @State private var model: String = ""
    @State private var apiKey: String = ""
    @State private var isEnabled: Bool = true
    @State private var customUserAgent: String = ""
    @State private var customIcon: AIProviderCustomIcon?

    @State private var testResult: AIProviderTestResult?
    @State private var isTesting = false
    @State private var showIconPicker = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Button {
                        showIconPicker = true
                    } label: {
                        AIProviderBadgeView(
                            config: previewConfig,
                            size: 42
                        )
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(config.kind.displayName)
                            .font(.headline)
                        Text(config.kind.protocolBadgeText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if store.activeSelection == .custom(providerId: config.id) {
                        Label(String(localized: "Active", bundle: .module), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    } else {
                        Button(String(localized: "Set Active", bundle: .module)) {
                            saveChanges()
                            store.selectActive(.custom(providerId: config.id))
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!isEnabled)
                    }
                }
            }

            Section(String(localized: "Connection", bundle: .module)) {
                TextField(String(localized: "Name", bundle: .module), text: $name)
                TextField(String(localized: "Base URL", bundle: .module), text: $baseURL)
                Toggle(String(localized: "Append /v1 suffix", bundle: .module), isOn: $appendV1)
                SecureField(
                    config.kind.requiresAPIKey
                        ? String(localized: "API Key", bundle: .module)
                        : String(localized: "API Key (optional)", bundle: .module),
                    text: $apiKey
                )
                TextField(String(localized: "Custom User-Agent (optional)", bundle: .module), text: $customUserAgent)
                Toggle(String(localized: "Enabled", bundle: .module), isOn: $isEnabled)
            }

            Section(String(localized: "Model", bundle: .module)) {
                TextField(String(localized: "Model ID", bundle: .module), text: $model)
                if !config.mergedModels.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(config.mergedModels.prefix(12), id: \.self) { candidate in
                                Button(candidate) {
                                    model = candidate
                                    saveChanges()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(model == candidate ? .accentColor : .secondary)
                            }
                        }
                    }
                }
            }

            Section {
                HStack(spacing: 10) {
                    Button {
                        runConnectionTest()
                    } label: {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(String(localized: "Test Connection", bundle: .module), systemImage: "antenna.radiowaves.left.and.right")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isTesting)

                    Button(String(localized: "Save", bundle: .module)) {
                        saveChanges()
                    }
                    .buttonStyle(.borderedProminent)

                    Spacer()

                    Button(String(localized: "Delete Provider", bundle: .module), role: .destructive) {
                        store.deleteProvider(id: config.id)
                        onDeleted()
                    }
                    .buttonStyle(.borderless)
                }

                if let testResult {
                    Label(
                        testResult.message,
                        systemImage: testResult.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(testResult.succeeded ? .green : .red)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { loadFromConfig() }
        .onChange(of: config.id) { _, _ in loadFromConfig() }
        .sheet(isPresented: $showIconPicker) {
            AIProviderIconPickerSheet(kind: config.kind, customIcon: $customIcon)
        }
    }

    private var previewConfig: AIProviderConfig {
        var copy = config
        copy.customIcon = customIcon
        return copy
    }

    private func loadFromConfig() {
        name = config.name
        baseURL = config.baseURL
        appendV1 = config.appendV1Suffix
        model = config.model
        isEnabled = config.isEnabled
        customUserAgent = config.customUserAgent ?? ""
        customIcon = config.customIcon
        apiKey = store.apiKey(for: config.id) ?? ""
        testResult = nil
    }

    private func draftConfig() -> AIProviderConfig {
        var updated = config
        updated.name = name
        updated.baseURL = baseURL
        updated.appendV1Suffix = appendV1
        updated.model = model
        updated.isEnabled = isEnabled
        let trimmedUA = customUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.customUserAgent = trimmedUA.isEmpty ? nil : trimmedUA
        updated.customIcon = customIcon
        return updated
    }

    private func saveChanges() {
        try? store.updateProvider(draftConfig(), apiKey: apiKey)
    }

    private func runConnectionTest() {
        let target = draftConfig()
        try? store.updateProvider(target, apiKey: apiKey)
        isTesting = true
        testResult = nil
        let keyOverride = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let result = await store.testConnection(
                for: target,
                apiKeyOverride: keyOverride
            )
            testResult = result
            isTesting = false
        }
    }
}

// MARK: - Add Provider Sheet

private struct AssistantMacAddProviderSheet: View {
    @Environment(\.dismiss) private var dismiss

    let store: AIProviderStore
    let onCreated: (String) -> Void

    @State private var selectedKind: AIProviderKind = .openAI
    @State private var name = AIProviderKind.openAI.displayName
    @State private var baseURL = AIProviderKind.openAI.defaultBaseURL
    @State private var appendV1 = AIProviderKind.openAI.defaultAppendV1Suffix
    @State private var model = AIProviderKind.openAI.defaultModel
    @State private var apiKey = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Add AI Provider", bundle: .module))
                .font(.headline)

            Form {
                Picker(String(localized: "Provider", bundle: .module), selection: $selectedKind) {
                    ForEach(AIProviderKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .onChange(of: selectedKind) { _, next in
                    name = next.displayName
                    baseURL = next.defaultBaseURL
                    appendV1 = next.defaultAppendV1Suffix
                    model = next.defaultModel
                    apiKey = ""
                }

                TextField(String(localized: "Name", bundle: .module), text: $name)
                TextField(String(localized: "Base URL", bundle: .module), text: $baseURL)
                Toggle(String(localized: "Append /v1 suffix", bundle: .module), isOn: $appendV1)
                TextField(String(localized: "Model ID", bundle: .module), text: $model)
                SecureField(
                    selectedKind.requiresAPIKey
                        ? String(localized: "API Key", bundle: .module)
                        : String(localized: "API Key (optional)", bundle: .module),
                    text: $apiKey
                )
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(String(localized: "Cancel", bundle: .module)) {
                    dismiss()
                }
                Button(String(localized: "Add", bundle: .module)) {
                    let config = AIProviderConfig(
                        name: name,
                        kind: selectedKind,
                        baseURL: baseURL,
                        appendV1Suffix: appendV1,
                        model: model
                    )
                    try? store.addProvider(config, apiKey: apiKey, makeActive: true)
                    onCreated(config.id)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 460, height: 390)
    }
}
#endif
