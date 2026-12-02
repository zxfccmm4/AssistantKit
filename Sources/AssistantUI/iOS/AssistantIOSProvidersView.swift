//
//  AssistantIOSProvidersView.swift
//  AssistantUI
//
//  iOS/iPadOS settings, provider editor, quick model switcher, and skills
//  management screens powered by `AssistantManager`.
//

import AssistantKit
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)

// MARK: - Provider & Preferences List

public struct AssistantIOSProvidersView: View {
    @Bindable var assistant: AssistantManager

    @State private var editingProvider: AIProviderConfig?
    @State private var showAddProvider = false

    public init(assistant: AssistantManager) {
        self.assistant = assistant
    }

    private var store: AIProviderStore {
        assistant.providerStore
    }

    public var body: some View {
        List {
            Section(String(localized: "Apple Intelligence", bundle: .module)) {
                Button {
                    if store.isAppleIntelligenceReady {
                        store.selectActive(.appleIntelligence)
                    }
                } label: {
                    HStack(spacing: 12) {
                        AIProviderBadgeView(selection: .appleIntelligence, providerStore: store, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "On-Device Model", bundle: .module))
                                .foregroundStyle(.primary)
                            Text(store.appleIntelligenceStatus.localizedDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.activeSelection == .appleIntelligence {
                            Image(systemName: "checkmark")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .disabled(!store.isAppleIntelligenceReady)

                Toggle(
                    String(localized: "Private Cloud Compute", bundle: .module),
                    isOn: Binding(
                        get: { store.privateCloudComputeEnabled },
                        set: { store.privateCloudComputeEnabled = $0 }
                    )
                )

                if store.isPrivateCloudComputeReady {
                    Button {
                        store.selectActive(.applePrivateCloudCompute)
                    } label: {
                        HStack {
                            Text(String(localized: "Use Private Cloud Compute", bundle: .module))
                            Spacer()
                            if store.activeSelection == .applePrivateCloudCompute {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }

            Section(String(localized: "Remote Providers", bundle: .module)) {
                ForEach(store.providers) { provider in
                    Button {
                        editingProvider = provider
                    } label: {
                        HStack(spacing: 12) {
                            AIProviderBadgeView(config: provider, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(provider.name)
                                        .foregroundStyle(.primary)
                                    if !store.hasCredential(for: provider) {
                                        Image(systemName: "key.slash")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Text(provider.model)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.activeSelection == .custom(providerId: provider.id) {
                                Image(systemName: "checkmark")
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .onDelete { indexSet in
                    for idx in indexSet {
                        store.deleteProvider(id: store.providers[idx].id)
                    }
                }

                Button {
                    showAddProvider = true
                } label: {
                    Label(String(localized: "Add Provider…", bundle: .module), systemImage: "plus.circle.fill")
                }
            }

            Section(String(localized: "Memory & Context", bundle: .module)) {
                Toggle(String(localized: "Cross-Session Memory", bundle: .module), isOn: $assistant.crossSessionMemoryEnabled)
                Toggle(String(localized: "Auto-Compact Long Chats", bundle: .module), isOn: $assistant.autoCompactContextEnabled)
                Toggle(String(localized: "Show Steps Inline", bundle: .module), isOn: $assistant.inlineActivityStepsEnabled)

                Picker(String(localized: "Context Budget", bundle: .module), selection: $assistant.contextTokenBudget) {
                    ForEach(assistant.configuration.contextTokenBudgetPresets, id: \.self) { budget in
                        Text("\(budget / 1000)K").tag(budget)
                    }
                }
            }

            if !assistant.configuration.privacyFootnote.isEmpty {
                Section {
                    Text(assistant.configuration.privacyFootnote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(String(localized: "AI Providers", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingProvider) { cfg in
            AssistantIOSProviderEditorView(store: store, existing: cfg)
        }
        .sheet(isPresented: $showAddProvider) {
            AssistantIOSProviderEditorView(store: store, existing: nil)
        }
    }
}

// MARK: - Provider Editor Sheet

public struct AssistantIOSProviderEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let store: AIProviderStore
    let existing: AIProviderConfig?

    @State private var kind: AIProviderKind
    @State private var name: String
    @State private var baseURL: String
    @State private var appendV1: Bool
    @State private var model: String
    @State private var apiKey: String
    @State private var customUserAgent: String
    @State private var isEnabled: Bool
    @State private var customIcon: AIProviderCustomIcon?
    @State private var discoveredModels: [String]

    @State private var showIconPicker = false
    @State private var isTesting = false
    @State private var isFetchingModels = false
    @State private var testResult: AIProviderTestResult?

    public init(store: AIProviderStore, existing: AIProviderConfig?) {
        self.store = store
        self.existing = existing
        let initialKind = existing?.kind ?? .openAI
        self._kind = State(initialValue: initialKind)
        self._name = State(initialValue: existing?.name ?? initialKind.displayName)
        self._baseURL = State(initialValue: existing?.baseURL ?? initialKind.defaultBaseURL)
        self._appendV1 = State(initialValue: existing?.appendV1Suffix ?? initialKind.defaultAppendV1Suffix)
        self._model = State(initialValue: existing?.model ?? initialKind.defaultModel)
        self._apiKey = State(initialValue: existing.flatMap { store.apiKey(for: $0.id) } ?? "")
        self._customUserAgent = State(initialValue: existing?.customUserAgent ?? "")
        self._isEnabled = State(initialValue: existing?.isEnabled ?? true)
        self._customIcon = State(initialValue: existing?.customIcon)
        self._discoveredModels = State(initialValue: existing?.mergedModels ?? initialKind.recommendedModels)
    }

    public var body: some View {
        NavigationStack {
            Form {
                if existing == nil {
                    Section(String(localized: "Preset", bundle: .module)) {
                        Picker(String(localized: "Provider", bundle: .module), selection: $kind) {
                            ForEach(AIProviderKind.allCases) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                        .onChange(of: kind) { _, next in
                            name = next.displayName
                            baseURL = next.defaultBaseURL
                            appendV1 = next.defaultAppendV1Suffix
                            model = next.defaultModel
                            apiKey = ""
                            discoveredModels = next.recommendedModels
                        }
                    }
                }

                Section {
                    Button {
                        showIconPicker = true
                    } label: {
                        HStack(spacing: 12) {
                            let preview = AIProviderConfig(
                                name: name,
                                kind: kind,
                                baseURL: baseURL,
                                appendV1Suffix: appendV1,
                                model: model,
                                customIcon: customIcon
                            )
                            AIProviderBadgeView(config: preview, size: 36)
                            Text(String(localized: "Customize Icon", bundle: .module))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Section(String(localized: "Connection", bundle: .module)) {
                    TextField(String(localized: "Name", bundle: .module), text: $name)
                    TextField(String(localized: "Base URL", bundle: .module), text: $baseURL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Toggle(String(localized: "Append /v1 suffix", bundle: .module), isOn: $appendV1)
                    SecureField(
                        kind.requiresAPIKey
                            ? String(localized: "API Key", bundle: .module)
                            : String(localized: "API Key (optional)", bundle: .module),
                        text: $apiKey
                    )
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    TextField(String(localized: "Custom User-Agent (optional)", bundle: .module), text: $customUserAgent)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Toggle(String(localized: "Enabled", bundle: .module), isOn: $isEnabled)
                }

                Section(String(localized: "Model", bundle: .module)) {
                    TextField(String(localized: "Model ID", bundle: .module), text: $model)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    if !discoveredModels.isEmpty {
                        Picker(String(localized: "Pick Model", bundle: .module), selection: $model) {
                            ForEach(discoveredModels, id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                    }

                    Button {
                        fetchModels()
                    } label: {
                        HStack {
                            Label(String(localized: "Fetch Available Models", bundle: .module), systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if isFetchingModels {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(isFetchingModels)
                }

                Section {
                    Button {
                        runTest()
                    } label: {
                        HStack {
                            Label(String(localized: "Test Connection", bundle: .module), systemImage: "antenna.radiowaves.left.and.right")
                            Spacer()
                            if isTesting {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(isTesting)

                    if let testResult {
                        Label(
                            testResult.message,
                            systemImage: testResult.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(testResult.succeeded ? .green : .red)
                    }
                }

                if let existing {
                    Section {
                        if store.activeSelection != .custom(providerId: existing.id) {
                            Button(String(localized: "Set as Active Provider", bundle: .module)) {
                                save()
                                store.selectActive(.custom(providerId: existing.id))
                                dismiss()
                            }
                        }
                        Button(String(localized: "Delete Provider", bundle: .module), role: .destructive) {
                            store.deleteProvider(id: existing.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(existing == nil
                ? String(localized: "Add Provider", bundle: .module)
                : name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", bundle: .module)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save", bundle: .module)) {
                        save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented: $showIconPicker) {
                AIProviderIconPickerSheet(kind: kind, customIcon: $customIcon)
            }
        }
    }

    private func draftConfig() -> AIProviderConfig {
        let ua = customUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        return AIProviderConfig(
            id: existing?.id ?? UUID().uuidString,
            name: name,
            kind: kind,
            baseURL: baseURL,
            appendV1Suffix: appendV1,
            model: model,
            availableModels: discoveredModels,
            customUserAgent: ua.isEmpty ? nil : ua,
            customIcon: customIcon,
            isEnabled: isEnabled,
            createdAt: existing?.createdAt ?? Date()
        )
    }

    private func save() {
        let cfg = draftConfig()
        if existing != nil {
            try? store.updateProvider(cfg, apiKey: apiKey)
        } else {
            try? store.addProvider(cfg, apiKey: apiKey, makeActive: true)
        }
    }

    private func fetchModels() {
        isFetchingModels = true
        let cfg = draftConfig()
        let keyOverride = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let fetched = try await store.fetchModels(for: cfg, apiKeyOverride: keyOverride)
                if !fetched.isEmpty {
                    discoveredModels = fetched
                    if model.isEmpty { model = fetched[0] }
                }
            } catch {
                testResult = AIProviderTestResult(succeeded: false, latencyMs: 0, message: error.localizedDescription, discoveredModels: [])
            }
            isFetchingModels = false
        }
    }

    private func runTest() {
        isTesting = true
        testResult = nil
        let cfg = draftConfig()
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
}

// MARK: - Model Picker Sheet

public struct AssistantIOSModelPickerSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var assistant: AssistantManager
    let conversationID: UUID
    let onManageProviders: () -> Void

    public init(
        assistant: AssistantManager,
        conversationID: UUID,
        onManageProviders: @escaping () -> Void
    ) {
        self.assistant = assistant
        self.conversationID = conversationID
        self.onManageProviders = onManageProviders
    }

    private var activeSelection: AIActiveSelection {
        assistant.effectiveSelection(for: conversationID)
    }

    public var body: some View {
        NavigationStack {
            List {
                Section(String(localized: "Apple Intelligence", bundle: .module)) {
                    Button {
                        assistant.setActiveConversationProvider(.appleIntelligence)
                        dismiss()
                    } label: {
                        HStack {
                            AIProviderInlineIcon(selection: .appleIntelligence, providerStore: assistant.providerStore)
                            Text(String(localized: "On-Device Model", bundle: .module))
                            Spacer()
                            if activeSelection == .appleIntelligence {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .disabled(!assistant.providerStore.isAppleIntelligenceReady)

                    if assistant.providerStore.isPrivateCloudComputeReady {
                        Button {
                            assistant.setActiveConversationProvider(.applePrivateCloudCompute)
                            dismiss()
                        } label: {
                            HStack {
                                AIProviderInlineIcon(selection: .applePrivateCloudCompute, providerStore: assistant.providerStore)
                                Text(String(localized: "Private Cloud Compute", bundle: .module))
                                Spacer()
                                if activeSelection == .applePrivateCloudCompute {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }

                ForEach(assistant.providerStore.enabledProviders) { provider in
                    Section {
                        let activeModel = assistant.resolvedProviderConfig(for: conversationID, providerId: provider.id)?.model ?? provider.model
                        ForEach(provider.mergedModels, id: \.self) { model in
                            let selected = activeSelection == .custom(providerId: provider.id) && activeModel == model
                            Button {
                                assistant.setActiveConversationModel(model, for: provider.id)
                                dismiss()
                            } label: {
                                HStack {
                                    AIProviderInlineIcon(config: provider, size: 14)
                                    Text(model)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text(provider.name)
                    }
                }
            }
            .navigationTitle(String(localized: "Switch Model", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(String(localized: "Done", bundle: .module)) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "Manage", bundle: .module)) {
                        dismiss()
                        onManageProviders()
                    }
                }
            }
        }
    }
}

// MARK: - iOS Skills Management

public struct AssistantIOSSkillsView: View {
    @Bindable var assistant: AssistantManager
    var showsDoneButton: Bool
    var onRunSkill: ((AssistantSkill) -> Void)?
    @Environment(\.dismiss) private var dismiss

    @State private var searchQuery = ""
    @State private var selectedCategoryID: String?
    @State private var showImportURL = false
    @State private var showFileImporter = false
    @State private var showCreateSkill = false
    @State private var importURLString = ""
    @State private var importError: String?

    public init(
        assistant: AssistantManager,
        showsDoneButton: Bool = false,
        onRunSkill: ((AssistantSkill) -> Void)? = nil
    ) {
        self.assistant = assistant
        self.showsDoneButton = showsDoneButton
        self.onRunSkill = onRunSkill
    }

    private var store: AssistantSkillStore { assistant.skillStore }

    private var filteredSkills: [AssistantSkill] {
        store.skills.filter { skill in
            if let selectedCategoryID, skill.category != selectedCategoryID {
                return false
            }
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return skill.name.lowercased().contains(q) || skill.description.lowercased().contains(q)
        }
    }

    public var body: some View {
        List {
            if store.categories.count > 1 {
                Section {
                    Picker(String(localized: "Category", bundle: .module), selection: $selectedCategoryID) {
                        Text(String(localized: "All Categories", bundle: .module)).tag(String?.none)
                        ForEach(store.categories) { cat in
                            Text(cat.displayName).tag(Optional(cat.id))
                        }
                    }
                }
            }

            Section {
                ForEach(filteredSkills) { skill in
                    NavigationLink {
                        AssistantIOSSkillDetailView(assistant: assistant, skill: skill) {
                            if let onRunSkill {
                                onRunSkill(skill)
                            } else {
                                assistant.send(skill.effectiveRunPrompt)
                            }
                            if showsDoneButton {
                                dismiss()
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: store.categoryDescriptor(for: skill.category).systemImage)
                                .foregroundStyle(skill.isEnabled ? .purple : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(skill.name)
                                    .font(.body.weight(.medium))
                                Text(skill.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if assistant.pinnedSkillIDs.contains(skill.id) {
                                Image(systemName: "pin.fill")
                                    .font(.caption)
                                    .foregroundStyle(.purple)
                            }
                        }
                        .opacity(skill.isEnabled ? 1 : 0.55)
                    }
                }
                .onDelete { offsets in
                    for idx in offsets {
                        store.deleteSkill(id: filteredSkills[idx].id)
                    }
                }
            }
        }
        .searchable(text: $searchQuery, prompt: Text(String(localized: "Search skills…", bundle: .module)))
        .navigationTitle(String(localized: "Skills", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button(String(localized: "Done", bundle: .module)) { dismiss() }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showCreateSkill = true
                    } label: {
                        Label(String(localized: "New Skill…", bundle: .module), systemImage: "plus")
                    }
                    Button {
                        showFileImporter = true
                    } label: {
                        Label(String(localized: "Import SKILL.md File…", bundle: .module), systemImage: "doc")
                    }
                    Button {
                        importError = nil
                        showImportURL = true
                    } label: {
                        Label(String(localized: "Import from URL / GitHub…", bundle: .module), systemImage: "link")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .alert(String(localized: "Import Skill URL", bundle: .module), isPresented: $showImportURL) {
            TextField("https://github.com/...", text: $importURLString)
            Button(String(localized: "Cancel", bundle: .module), role: .cancel) {}
            Button(String(localized: "Import", bundle: .module)) {
                Task {
                    do {
                        try await store.importFromURL(importURLString)
                        importURLString = ""
                    } catch {
                        importError = error.localizedDescription
                    }
                }
            }
        } message: {
            if let importError {
                Text(importError)
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.plainText, UTType(filenameExtension: "md") ?? .text],
            allowsMultipleSelection: true
        ) { result in
            if case let .success(urls) = result {
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let raw = try? String(contentsOf: url, encoding: .utf8) {
                        store.importFromMarkdown(raw)
                    }
                }
            }
        }
        .sheet(isPresented: $showCreateSkill) {
            AssistantIOSNewSkillSheet(store: store)
        }
    }
}

private struct AssistantIOSSkillDetailView: View {
    @Bindable var assistant: AssistantManager
    let skill: AssistantSkill
    let onRunDismiss: () -> Void

    var body: some View {
        List {
            Section {
                Text(skill.description)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Toggle(String(localized: "Enabled", bundle: .module), isOn: Binding(
                    get: { skill.isEnabled },
                    set: { _ in assistant.skillStore.toggleEnabled(id: skill.id) }
                ))

                let isPinned = assistant.pinnedSkillIDs.contains(skill.id)
                Button {
                    assistant.togglePinnedSkill(skill.id)
                } label: {
                    Label(
                        isPinned
                            ? String(localized: "Unpin from Chat", bundle: .module)
                            : String(localized: "Pin to Active Chat", bundle: .module),
                        systemImage: isPinned ? "pin.slash" : "pin"
                    )
                }

                Button {
                    onRunDismiss()
                } label: {
                    Label(String(localized: "Run Skill Now", bundle: .module), systemImage: "play.fill")
                }
                .disabled(!assistant.isReadyToChat)
            }

            Section(String(localized: "Instructions", bundle: .module)) {
                Text(skill.instructions)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .navigationTitle(skill.name)
    }
}

private struct AssistantIOSNewSkillSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: AssistantSkillStore

    @State private var name = ""
    @State private var description = ""
    @State private var instructions = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField(String(localized: "Name", bundle: .module), text: $name)
                TextField(String(localized: "Description", bundle: .module), text: $description)
                Section(String(localized: "Instructions (Markdown)", bundle: .module)) {
                    TextEditor(text: $instructions)
                        .frame(minHeight: 160)
                }
            }
            .navigationTitle(String(localized: "New Skill", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", bundle: .module)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Create", bundle: .module)) {
                        store.addSkill(
                            AssistantSkill(
                                id: SkillMDParser.slugify(name),
                                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                                category: store.categories.first?.id ?? "general",
                                instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                            )
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
#endif
