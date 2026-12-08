//
//  AssistantIOSProvidersView.swift
//  AssistantUI
//
//  Apple-native iOS/iPadOS UI for managing AI providers (with vector brand
//  icons, Quick Add brand gallery, custom icon picker, always-visible API Key
//  field with show/hide toggle), vendor-grouped searchable model picker, and
//  Skills (SKILL.md) management and runbook inspection.
//

import AssistantKit
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit

// MARK: - Provider & Preferences List

public struct AssistantIOSProvidersView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.assistantTheme) private var theme
    @Bindable var assistant: AssistantManager
    public var showsDoneButton: Bool

    private struct AddSheetContext: Identifiable {
        let id = UUID()
        let initialKind: AIProviderKind
        let zoomSourceID: String?
    }

    @State private var addSheetContext: AddSheetContext?
    @State private var editingProvider: AIProviderConfig?
    @State private var providerPendingDelete: AIProviderConfig?
    @Namespace private var zoomNamespace

    public init(assistant: AssistantManager, showsDoneButton: Bool = false) {
        self.assistant = assistant
        self.showsDoneButton = showsDoneButton
    }

    private var store: AIProviderStore { assistant.providerStore }
    private var appleStatus: AppleIntelligenceStatus { store.appleIntelligenceStatus }
    private var appleReady: Bool { store.isAppleIntelligenceReady }
    private var pccStatus: ApplePrivateCloudComputeStatus { store.privateCloudComputeStatus }
    private var pccReady: Bool { store.isPrivateCloudComputeReady }

    private var effectiveSelection: AIActiveSelection {
        store.effectiveSelection(appleIntelligenceAvailable: appleReady, pccAvailable: pccReady)
    }

    private var activeCustomProvider: AIProviderConfig? {
        if case let .custom(id) = effectiveSelection {
            return store.provider(id: id)
        }
        return nil
    }

    public var body: some View {
        List {
            activeOverviewSection
            appleIntelligenceSection
            if !store.providers.isEmpty {
                configuredProvidersSection
            }
            quickAddSection
            preferencesSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(String(localized: "AI Providers", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.refreshAppleIntelligenceAvailability()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    addSheetContext = AddSheetContext(initialKind: .openAI, zoomSourceID: nil)
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(String(localized: "Add AI Provider", bundle: .module))
            }
            if showsDoneButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Done", bundle: .module)) { dismiss() }
                }
            }
        }
        .sheet(item: $addSheetContext) { ctx in
            AssistantIOSProviderEditorView(store: store, existing: nil, initialKind: ctx.initialKind)
                .assistantZoomTransitionDestination(
                    id: ctx.zoomSourceID ?? ctx.initialKind.id,
                    in: ctx.zoomSourceID != nil ? zoomNamespace : nil
                )
        }
        .sheet(item: $editingProvider) { provider in
            AssistantIOSProviderEditorView(store: store, existing: provider)
        }
        .alert(
            String(localized: "Delete AI Provider?", bundle: .module),
            isPresented: Binding(
                get: { providerPendingDelete != nil },
                set: { if !$0 { providerPendingDelete = nil } }
            )
        ) {
            if let target = providerPendingDelete {
                Button(String(localized: "Delete", bundle: .module), role: .destructive) {
                    store.deleteProvider(id: target.id)
                    providerPendingDelete = nil
                }
            }
            Button(String(localized: "Cancel", bundle: .module), role: .cancel) {
                providerPendingDelete = nil
            }
        } message: {
            if let target = providerPendingDelete {
                Text(String(localized: "This will also remove the saved API key for \(target.name) from Keychain.", bundle: .module))
            }
        }
    }

    // MARK: Active Overview

    private var activeOverviewSection: some View {
        Section {
            HStack(spacing: 14) {
                AIProviderBadgeView(
                    source: AIProviderIconSource.from(selection: effectiveSelection, store: store),
                    badgeSize: .large,
                    isDimmed: activeCustomProvider == nil && !appleReady && !pccReady
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(String(localized: "Active", bundle: .module))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(theme.accentSolid, in: Capsule())

                        if let custom = activeCustomProvider {
                            Text(custom.kind.protocolBadgeText)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                    }

                    Text(store.activeDisplayName(appleIntelligenceAvailable: appleReady))
                        .font(.headline)

                    if let custom = activeCustomProvider {
                        Text(custom.model.isEmpty ? "—" : custom.model)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        if !store.hasCredential(for: custom) {
                            Label(String(localized: "API Key required", bundle: .module), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.orange)
                        }
                    } else if effectiveSelection == .applePrivateCloudCompute {
                        Text(pccStatus.localizedDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(appleStatus.localizedDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 4)

                if let custom = activeCustomProvider {
                    Button(String(localized: "Edit", bundle: .module)) {
                        editingProvider = custom
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Built-In Apple Intelligence (On-Device & PCC)

    private var appleIntelligenceSection: some View {
        Section {
            Button {
                if appleReady { store.selectActive(.appleIntelligence) }
            } label: {
                HStack(spacing: 12) {
                    AIProviderBadgeView(source: .appleIntelligence, badgeSize: .regular, isDimmed: !appleReady)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "Apple Intelligence (On-Device)", bundle: .module))
                            .font(.body.weight(.medium))
                            .foregroundStyle(appleReady ? .primary : .secondary)
                        Text(appleStatus.localizedDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if effectiveSelection == .appleIntelligence, appleReady {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(theme.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!appleReady)

            Button {
                if pccReady { store.selectActive(.applePrivateCloudCompute) }
            } label: {
                HStack(spacing: 12) {
                    AssistantIOSFeatureBadge(systemImage: "cloud.fill", tint: .indigo, size: 32)
                        .opacity(pccReady ? 1 : 0.45)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(String(localized: "Apple Intelligence (PCC)", bundle: .module))
                                .font(.body.weight(.medium))
                                .foregroundStyle(pccReady ? .primary : .secondary)
                            Text(String(localized: "Cloud", bundle: .module))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.indigo)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.indigo.opacity(0.12), in: Capsule())
                        }
                        Text(pccStatus.localizedDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if effectiveSelection == .applePrivateCloudCompute, pccReady {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(theme.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!pccReady)

            Toggle(isOn: Binding(
                get: { store.privateCloudComputeEnabled },
                set: { store.privateCloudComputeEnabled = $0 }
            )) {
                HStack(spacing: 12) {
                    AssistantIOSFeatureBadge(systemImage: "lock.icloud.fill", tint: .blue, size: 28)
                    Text(String(localized: "Enable Private Cloud Compute", bundle: .module))
                }
            }
        } header: {
            Text(String(localized: "Apple Intelligence", bundle: .module))
        } footer: {
            Text(String(localized: "Private Cloud Compute runs larger Apple Intelligence models on Apple Silicon servers with verifiable privacy (requires iOS 27+ and entitlement).", bundle: .module))
        }
    }

    // MARK: Configured Providers

    private var configuredProvidersSection: some View {
        Section {
            ForEach(store.providers) { provider in
                let isActive = effectiveSelection == .custom(providerId: provider.id)
                let host = URL(string: provider.resolvedBaseURL)?.host()
                HStack(spacing: 10) {
                    Button {
                        if provider.isEnabled {
                            store.selectActive(.custom(providerId: provider.id))
                        }
                    } label: {
                        HStack(spacing: 12) {
                            AIProviderBadgeView(config: provider, badgeSize: .regular, isDimmed: !provider.isEnabled)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(provider.name)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(provider.isEnabled ? .primary : .secondary)
                                Text([provider.model, host].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                if !store.hasCredential(for: provider) {
                                    Label(String(localized: "API Key required", bundle: .module), systemImage: "exclamationmark.triangle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            if isActive {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(theme.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        editingProvider = provider
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Edit", bundle: .module))
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    // Deletion waits for confirmation; omit `role: .destructive` so UIKit
                    // does not trigger a conflicting UICollectionView row removal.
                    Button(String(localized: "Delete", bundle: .module)) {
                        providerPendingDelete = provider
                    }
                    .tint(.red)
                    Button(String(localized: "Edit", bundle: .module)) {
                        editingProvider = provider
                    }
                    .tint(.blue)
                }
            }
        } header: {
            Text(String(localized: "Configured Providers", bundle: .module))
        }
    }

    // MARK: Quick Add Gallery

    private var quickAddSection: some View {
        Section {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ],
                spacing: 10
            ) {
                ForEach(AIProviderKind.allCases) { kind in
                    Button {
                        addSheetContext = AddSheetContext(initialKind: kind, zoomSourceID: kind.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                AIProviderBadgeView(kind: kind, badgeSize: .regular)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(theme.accentColor.opacity(0.85))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.displayName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(kind.shortDescription)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(
                            Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .assistantZoomTransitionSource(id: kind.id, in: zoomNamespace)
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
        } header: {
            Text(String(localized: "Quick Add Provider", bundle: .module))
        }
    }

    // MARK: Memory & Context Preferences

    private var preferencesSection: some View {
        Section {
            Toggle(String(localized: "Cross-Session Memory", bundle: .module), isOn: $assistant.crossSessionMemoryEnabled)
            Toggle(String(localized: "Auto-Compact Long Chats", bundle: .module), isOn: $assistant.autoCompactContextEnabled)
            Toggle(String(localized: "Show Steps Inline", bundle: .module), isOn: $assistant.inlineActivityStepsEnabled)
            Toggle(String(localized: "Paste Large Text as File", bundle: .module), isOn: $assistant.pasteLargeTextAsAttachment)
            Toggle(String(localized: "Runtime System Prompt", bundle: .module), isOn: $assistant.includeDynamicSystemInfo)

            Picker(String(localized: "Context Budget", bundle: .module), selection: $assistant.contextTokenBudget) {
                ForEach(assistant.configuration.contextTokenBudgetPresets, id: \.self) { budget in
                    Text("\(budget / 1000)K").tag(budget)
                }
            }
        } header: {
            Text(String(localized: "Memory & Context", bundle: .module))
        } footer: {
            if !assistant.configuration.privacyFootnote.isEmpty {
                Text(assistant.configuration.privacyFootnote)
            }
        }
    }
}

private struct AssistantIOSFeatureBadge: View {
    let systemImage: String
    let tint: Color
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: round(size * 0.28), style: .continuous)
                .fill(tint.opacity(0.14))
            Image(systemName: systemImage)
                .font(.system(size: round(size * 0.48), weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Provider Editor Sheet

public struct AssistantIOSProviderEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.assistantTheme) private var theme

    let store: AIProviderStore
    let existing: AIProviderConfig?

    @State private var name: String
    @State private var kind: AIProviderKind
    @State private var baseURL: String
    @State private var appendV1Suffix: Bool
    @State private var apiKey: String
    @State private var showKey = false
    @State private var model: String
    @State private var availableModels: [String]
    @State private var customUserAgent: String
    @State private var customIcon: AIProviderCustomIcon?
    @State private var isEnabled: Bool
    @State private var makeActive = true

    @State private var isTesting = false
    @State private var testResult: AIProviderTestResult?
    @State private var showIconPicker = false
    @State private var showModelPicker = false
    @State private var saveError: String?

    public init(store: AIProviderStore, existing: AIProviderConfig?, initialKind: AIProviderKind = .openAI) {
        self.store = store
        self.existing = existing
        let resolved = existing?.kind ?? initialKind
        self._name = State(initialValue: existing?.name ?? resolved.displayName)
        self._kind = State(initialValue: resolved)
        self._baseURL = State(initialValue: existing?.baseURL ?? resolved.defaultBaseURL)
        self._appendV1Suffix = State(initialValue: existing?.appendV1Suffix ?? resolved.defaultAppendV1Suffix)
        self._apiKey = State(initialValue: existing.flatMap { store.apiKey(for: $0.id) } ?? "")
        self._model = State(initialValue: existing?.model ?? resolved.defaultModel)
        self._availableModels = State(initialValue: existing?.mergedModels ?? resolved.recommendedModels)
        self._customUserAgent = State(initialValue: existing?.customUserAgent ?? "")
        self._customIcon = State(initialValue: existing?.customIcon)
        self._isEnabled = State(initialValue: existing?.isEnabled ?? true)
    }

    private var currentIconSource: AIProviderIconSource {
        AIProviderIconSource.from(kind: kind, customIcon: customIcon)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var draftConfig: AIProviderConfig {
        let ua = customUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        return AIProviderConfig(
            id: existing?.id ?? UUID().uuidString,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind,
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            appendV1Suffix: appendV1Suffix,
            model: model.trimmingCharacters(in: .whitespacesAndNewlines),
            availableModels: availableModels,
            customUserAgent: ua.isEmpty ? nil : ua,
            customIcon: customIcon,
            isEnabled: isEnabled,
            createdAt: existing?.createdAt ?? Date()
        )
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Provider", bundle: .module)) {
                    HStack(spacing: 14) {
                        Button {
                            showIconPicker = true
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                AIProviderBadgeView(source: currentIconSource, badgeSize: .large)
                                Image(systemName: "pencil.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white, theme.accentColor)
                                    .offset(x: 4, y: 4)
                            }
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.displayName : name)
                                .font(.headline)
                            let pillTint = kind.tintColor == .primary ? Color.secondary : kind.tintColor
                            Text(kind.protocolBadgeText)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(pillTint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background((kind.tintColor == .primary ? Color.primary : kind.tintColor).opacity(0.12), in: Capsule())
                        }

                        Spacer()

                        Button(String(localized: "Icon", bundle: .module)) {
                            showIconPicker = true
                        }
                        .font(.caption.weight(.medium))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AIProviderKind.allCases) { item in
                                let selected = item == kind
                                Button {
                                    selectKind(item)
                                } label: {
                                    HStack(spacing: 6) {
                                        AIProviderBadgeView(kind: item, badgeSize: .compact)
                                        Text(item.displayName)
                                            .font(.caption.weight(selected ? .semibold : .medium))
                                            .foregroundStyle(selected ? theme.accentColor : .primary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        selected ? theme.accentFill : Color.primary.opacity(0.05),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(selected ? theme.accentColor.opacity(0.5) : .clear, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

                    TextField(String(localized: "Display Name", bundle: .module), text: $name)
                }

                Section {
                    TextField(String(localized: "Base URL", bundle: .module), text: $baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    Toggle(String(localized: "Append /v1 automatically", bundle: .module), isOn: $appendV1Suffix)

                    HStack(spacing: 8) {
                        let keyPlaceholder = kind.requiresAPIKey
                            ? String(localized: "API Key", bundle: .module)
                            : String(localized: "API Key (optional)", bundle: .module)
                        Group {
                            if showKey {
                                TextField(keyPlaceholder, text: $apiKey)
                            } else {
                                SecureField(keyPlaceholder, text: $apiKey)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        Button {
                            showKey.toggle()
                        } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(String(localized: "Endpoint & Credentials", bundle: .module))
                } footer: {
                    Text(String(localized: "Resolved endpoint: \(draftConfig.resolvedBaseURL)", bundle: .module))
                        .font(.caption.monospaced())
                }

                Section(String(localized: "Model", bundle: .module)) {
                    HStack {
                        TextField(String(localized: "Model ID", bundle: .module), text: $model)
                            .font(.body.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button(String(localized: "Browse", bundle: .module)) {
                            showModelPicker = true
                        }
                        .font(.subheadline.weight(.medium))
                    }
                }

                Section(String(localized: "Verification", bundle: .module)) {
                    Button {
                        Task { await runConnectionTest() }
                    } label: {
                        HStack(spacing: 8) {
                            if isTesting {
                                ProgressView().controlSize(.small)
                                Text(String(localized: "Testing connection…", bundle: .module))
                            } else {
                                Label(String(localized: "Test Connection & Fetch Models", bundle: .module), systemImage: "network")
                            }
                        }
                    }
                    .disabled(isTesting || baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let testResult {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: testResult.succeeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(testResult.succeeded ? AssistantTheme.successColor : AssistantTheme.dangerColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(testResult.message)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                if testResult.latencyMs > 0 {
                                    Text("\(testResult.latencyMs) ms")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section(String(localized: "Advanced", bundle: .module)) {
                    Toggle(String(localized: "Enabled", bundle: .module), isOn: $isEnabled)
                    if existing == nil {
                        Toggle(String(localized: "Set as Active Provider", bundle: .module), isOn: $makeActive)
                    }
                    TextField(String(localized: "Custom User-Agent (optional)", bundle: .module), text: $customUserAgent)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if let existing {
                    Section {
                        if store.activeSelection != .custom(providerId: existing.id) {
                            Button(String(localized: "Set as Active Provider", bundle: .module)) {
                                if saveWithoutDismiss() {
                                    store.selectActive(.custom(providerId: existing.id))
                                    dismiss()
                                }
                            }
                        }
                        Button(String(localized: "Delete Provider", bundle: .module), role: .destructive) {
                            store.deleteProvider(id: existing.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(
                existing == nil
                    ? String(localized: "Add AI Provider", bundle: .module)
                    : String(localized: "Edit AI Provider", bundle: .module)
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", bundle: .module)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save", bundle: .module)) {
                        if saveWithoutDismiss() {
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showIconPicker) {
                AIProviderIconPickerSheet(kind: kind, customIcon: $customIcon)
            }
            .sheet(isPresented: $showModelPicker) {
                AssistantIOSVendorModelPickerSheet(
                    providerName: name.isEmpty ? kind.displayName : name,
                    iconSource: currentIconSource,
                    selectedModel: $model,
                    availableModels: $availableModels,
                    recommendedModels: kind.recommendedModels,
                    onRefreshModels: {
                        let keyOverride = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        return try await store.fetchModels(for: draftConfig, apiKeyOverride: keyOverride)
                    }
                )
            }
            .alert(
                String(localized: "Error", bundle: .module),
                isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
            ) {
                Button(String(localized: "OK", bundle: .module), role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    private func selectKind(_ newKind: AIProviderKind) {
        let oldKind = kind
        kind = newKind
        if name.isEmpty || name == oldKind.displayName { name = newKind.displayName }
        if baseURL.isEmpty || baseURL == oldKind.defaultBaseURL { baseURL = newKind.defaultBaseURL }
        appendV1Suffix = newKind.defaultAppendV1Suffix
        if model.isEmpty || oldKind.recommendedModels.contains(model) { model = newKind.defaultModel }
        availableModels = newKind.recommendedModels
        testResult = nil
    }

    private func runConnectionTest() async {
        isTesting = true
        defer { isTesting = false }
        let keyOverride = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = await store.testConnection(for: draftConfig, apiKeyOverride: keyOverride)
        testResult = result
        if !result.discoveredModels.isEmpty {
            availableModels = result.discoveredModels
            if model.isEmpty, let first = result.discoveredModels.first {
                model = first
            }
        }
    }

    private func saveWithoutDismiss() -> Bool {
        do {
            if existing != nil {
                try store.updateProvider(draftConfig, apiKey: apiKey)
            } else {
                try store.addProvider(draftConfig, apiKey: apiKey, makeActive: makeActive)
            }
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }
}

// MARK: - Searchable Vendor-Grouped Model Picker Sheet (Editor)

public struct AssistantIOSVendorModelPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.assistantTheme) private var theme

    let providerName: String
    let iconSource: AIProviderIconSource
    @Binding var selectedModel: String
    @Binding var availableModels: [String]
    let recommendedModels: [String]
    let onRefreshModels: (() async throws -> [String])?

    @State private var searchText = ""
    @State private var selectedGroup: String?
    @State private var isRefreshing = false
    @State private var statusMessage: String?

    public init(
        providerName: String,
        iconSource: AIProviderIconSource = .appleIntelligence,
        selectedModel: Binding<String>,
        availableModels: Binding<[String]>,
        recommendedModels: [String],
        onRefreshModels: (() async throws -> [String])? = nil
    ) {
        self.providerName = providerName
        self.iconSource = iconSource
        self._selectedModel = selectedModel
        self._availableModels = availableModels
        self.recommendedModels = recommendedModels
        self.onRefreshModels = onRefreshModels
    }

    private var allModels: [String] {
        var result: [String] = []
        var seen = Set<String>()
        for m in ([selectedModel] + availableModels + recommendedModels) {
            let trimmed = m.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    static func vendorGroup(for modelID: String) -> String {
        if let slash = modelID.firstIndex(of: "/") {
            let prefix = String(modelID[..<slash]).trimmingCharacters(in: .whitespaces).lowercased()
            if !prefix.isEmpty { return prefix }
        }
        let lower = modelID.lowercased()
        if lower.hasPrefix("gpt-") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4") { return "openai" }
        if lower.hasPrefix("claude") { return "anthropic" }
        if lower.hasPrefix("gemini") || lower.hasPrefix("gemma") { return "google" }
        if lower.hasPrefix("deepseek") { return "deepseek" }
        if lower.hasPrefix("grok") { return "xai" }
        if lower.hasPrefix("qwen") || lower.hasPrefix("qwq") { return "qwen" }
        if lower.hasPrefix("llama") { return "meta" }
        return "other"
    }

    static func displayGroup(_ key: String) -> String {
        switch key {
        case "openai": "OpenAI"
        case "anthropic": "Anthropic"
        case "google": "Google"
        case "deepseek": "DeepSeek"
        case "xai", "x-ai": "xAI"
        case "qwen": "Qwen"
        case "meta", "meta-llama": "Meta"
        case "other": String(localized: "Other", bundle: .module)
        default: key
        }
    }

    private var groupKeys: [String] {
        let counts = Dictionary(grouping: allModels, by: Self.vendorGroup).mapValues(\.count)
        return counts.keys.sorted { a, b in
            if a == "other" { return false }
            if b == "other" { return true }
            let ca = counts[a] ?? 0
            let cb = counts[b] ?? 0
            return ca != cb ? ca > cb : a < b
        }
    }

    private var filteredModels: [String] {
        let tokens = searchText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return allModels.filter { model in
            if let selectedGroup, Self.vendorGroup(for: model) != selectedGroup { return false }
            guard !tokens.isEmpty else { return true }
            let lower = model.lowercased()
            return tokens.allSatisfy { lower.contains($0) }
        }
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        AIProviderBadgeView(source: iconSource, badgeSize: .compact)
                        Text(providerName)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(allModels.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                if groupKeys.count >= 2 {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                filterChip(String(localized: "All", bundle: .module), active: selectedGroup == nil) {
                                    selectedGroup = nil
                                }
                                ForEach(groupKeys, id: \.self) { key in
                                    filterChip(Self.displayGroup(key), active: selectedGroup == key) {
                                        selectedGroup = selectedGroup == key ? nil : key
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !trimmedQuery.isEmpty, !allModels.contains(where: { $0.caseInsensitiveCompare(trimmedQuery) == .orderedSame }) {
                    Section {
                        Button {
                            selectAndDismiss(trimmedQuery)
                        } label: {
                            Label(
                                String(localized: "Use custom model \"\(trimmedQuery)\"", bundle: .module),
                                systemImage: "plus.circle.fill"
                            )
                            .font(.callout.monospaced())
                        }
                    }
                }

                Section("\(providerName) · \(filteredModels.count)") {
                    ForEach(filteredModels, id: \.self) { modelID in
                        Button {
                            selectAndDismiss(modelID)
                        } label: {
                            HStack(spacing: 8) {
                                Text(modelID)
                                    .font(.callout.monospaced().weight(modelID == selectedModel ? .semibold : .regular))
                                    .foregroundStyle(modelID == selectedModel ? theme.accentColor : .primary)
                                if recommendedModels.contains(modelID) {
                                    Text(String(localized: "Recommended", bundle: .module))
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(theme.accentColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(theme.accentFill, in: Capsule())
                                }
                                Spacer()
                                if modelID == selectedModel {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(theme.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: Text(String(localized: "Search or enter custom model ID", bundle: .module)))
            .navigationTitle(String(localized: "Select Model", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Close", bundle: .module)) { dismiss() }
                }
                if onRefreshModels != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task { await refresh() }
                        } label: {
                            if isRefreshing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                        }
                        .disabled(isRefreshing)
                        .accessibilityLabel(String(localized: "Refresh Models", bundle: .module))
                    }
                }
            }
        }
    }

    private func filterChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? .white : .primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? theme.accentSolid : Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func selectAndDismiss(_ modelID: String) {
        selectedModel = modelID
        if !availableModels.contains(modelID) {
            availableModels.insert(modelID, at: 0)
        }
        dismiss()
    }

    private func refresh() async {
        guard let onRefreshModels else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let fetched = try await onRefreshModels()
            if !fetched.isEmpty {
                availableModels = fetched
                statusMessage = String(localized: "Fetched \(fetched.count) models", bundle: .module)
            } else {
                statusMessage = String(localized: "Provider returned no models", bundle: .module)
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

// MARK: - In-Chat Model Picker Sheet (Multi-Provider + Vendor Filter + Search)

public struct AssistantIOSModelPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.assistantTheme) private var theme

    @Bindable var assistant: AssistantManager
    let conversationID: UUID
    let onManageProviders: () -> Void

    @State private var searchText = ""
    @State private var selectedGroup: String?
    @State private var isRefreshing = false
    @State private var statusMessage: String?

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

    private var activeCustomProvider: AIProviderConfig? {
        if case let .custom(providerId) = activeSelection {
            return assistant.providerStore.provider(id: providerId)
        }
        return nil
    }

    private var allEnabledModels: [String] {
        var result: [String] = []
        var seen = Set<String>()
        for provider in assistant.providerStore.enabledProviders {
            for model in provider.mergedModels {
                if seen.insert(model).inserted {
                    result.append(model)
                }
            }
        }
        return result
    }

    private var groupKeys: [String] {
        let models = activeCustomProvider?.mergedModels ?? allEnabledModels
        let counts = Dictionary(grouping: models, by: AssistantIOSVendorModelPickerSheet.vendorGroup).mapValues(\.count)
        return counts.keys.sorted { a, b in
            if a == "other" { return false }
            if b == "other" { return true }
            let ca = counts[a] ?? 0
            let cb = counts[b] ?? 0
            return ca != cb ? ca > cb : a < b
        }
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func filteredModels(for provider: AIProviderConfig) -> [String] {
        let tokens = searchText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return provider.mergedModels.filter { model in
            if let selectedGroup, AssistantIOSVendorModelPickerSheet.vendorGroup(for: model) != selectedGroup {
                return false
            }
            guard !tokens.isEmpty else { return true }
            let haystack = "\(provider.name) \(model)".lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    public var body: some View {
        NavigationStack {
            List {
                if groupKeys.count >= 2 {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                filterChip(String(localized: "All", bundle: .module), active: selectedGroup == nil) {
                                    selectedGroup = nil
                                }
                                ForEach(groupKeys, id: \.self) { key in
                                    filterChip(
                                        AssistantIOSVendorModelPickerSheet.displayGroup(key),
                                        active: selectedGroup == key
                                    ) {
                                        selectedGroup = selectedGroup == key ? nil : key
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !trimmedQuery.isEmpty, let provider = activeCustomProvider,
                   !provider.mergedModels.contains(where: { $0.caseInsensitiveCompare(trimmedQuery) == .orderedSame })
                {
                    Section {
                        Button {
                            assistant.setActiveConversationModel(trimmedQuery, for: provider.id)
                            dismiss()
                        } label: {
                            Label(
                                String(localized: "Use custom model \"\(trimmedQuery)\"", bundle: .module),
                                systemImage: "plus.circle.fill"
                            )
                            .font(.callout.monospaced())
                        }
                    }
                }

                if trimmedQuery.isEmpty, selectedGroup == nil {
                    Section(String(localized: "Apple Intelligence", bundle: .module)) {
                        Button {
                            assistant.setActiveConversationProvider(.appleIntelligence)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                AIProviderBadgeView(source: .appleIntelligence, badgeSize: .compact, isDimmed: !assistant.providerStore.isAppleIntelligenceReady)
                                Text(String(localized: "On-Device Model", bundle: .module))
                                    .foregroundStyle(assistant.providerStore.isAppleIntelligenceReady ? .primary : .secondary)
                                Spacer()
                                if activeSelection == .appleIntelligence {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!assistant.providerStore.isAppleIntelligenceReady)

                        if assistant.providerStore.isPrivateCloudComputeReady {
                            Button {
                                assistant.setActiveConversationProvider(.applePrivateCloudCompute)
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    AssistantIOSFeatureBadge(systemImage: "cloud.fill", tint: .indigo, size: 24)
                                    Text(String(localized: "Private Cloud Compute", bundle: .module))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if activeSelection == .applePrivateCloudCompute {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accentColor)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                let orderedProviders = assistant.providerStore.enabledProviders.sorted { a, b in
                    let aActive = activeSelection == .custom(providerId: a.id)
                    let bActive = activeSelection == .custom(providerId: b.id)
                    if aActive != bActive { return aActive }
                    return false
                }

                ForEach(orderedProviders) { provider in
                    let models = filteredModels(for: provider)
                    if !models.isEmpty {
                        Section {
                            let activeModel = assistant.resolvedProviderConfig(for: conversationID, providerId: provider.id)?.model ?? provider.model
                            ForEach(models, id: \.self) { model in
                                let selected = activeSelection == .custom(providerId: provider.id) && activeModel == model
                                Button {
                                    assistant.setActiveConversationModel(model, for: provider.id)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 8) {
                                        Text(model)
                                            .font(.callout.monospaced().weight(selected ? .semibold : .regular))
                                            .foregroundStyle(selected ? theme.accentColor : .primary)
                                        if provider.kind.recommendedModels.contains(model) {
                                            Text(String(localized: "Recommended", bundle: .module))
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(theme.accentColor)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(theme.accentFill, in: Capsule())
                                        }
                                        Spacer()
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(theme.accentColor)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            HStack(spacing: 6) {
                                AIProviderInlineIcon(config: provider, size: 12)
                                Text("\(provider.name) · \(models.count)")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: Text(String(localized: "Search or enter custom model ID", bundle: .module)))
            .navigationTitle(String(localized: "Switch Model", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Done", bundle: .module)) { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let activeProvider = activeCustomProvider {
                        Button {
                            Task { await refreshModels(for: activeProvider) }
                        } label: {
                            if isRefreshing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                        }
                        .disabled(isRefreshing)
                        .accessibilityLabel(String(localized: "Refresh Models", bundle: .module))
                    }
                    Button(String(localized: "Manage", bundle: .module)) {
                        dismiss()
                        onManageProviders()
                    }
                }
            }
        }
    }

    private func filterChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? .white : .primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? theme.accentSolid : Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func refreshModels(for provider: AIProviderConfig) async {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let fetched = try await assistant.providerStore.fetchModels(for: provider)
            if !fetched.isEmpty {
                var updated = provider
                updated.availableModels = fetched
                try? assistant.providerStore.updateProvider(updated, apiKey: nil)
                statusMessage = String(localized: "Fetched \(fetched.count) models", bundle: .module)
            } else {
                statusMessage = String(localized: "Provider returned no models", bundle: .module)
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

// MARK: - iOS Skills Management

public struct AssistantIOSSkillsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.assistantTheme) private var theme
    @Bindable var assistant: AssistantManager
    var showsDoneButton: Bool
    var onRunSkill: ((AssistantSkill) -> Void)?

    @State private var searchQuery = ""
    @State private var selectedCategoryID: String?
    @State private var showImportSheet = false
    @State private var showFileImporter = false
    @State private var importURL = ""
    @State private var importMarkdown = ""
    @State private var importError: String?
    @State private var isImporting = false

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
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.skills.filter { skill in
            if let selectedCategoryID, skill.category != selectedCategoryID {
                return false
            }
            guard !query.isEmpty else { return true }
            let catName = store.categoryDescriptor(for: skill.category).displayName.lowercased()
            return skill.name.lowercased().contains(query)
                || skill.description.lowercased().contains(query)
                || catName.contains(query)
        }
    }

    public var body: some View {
        List {
            if store.categories.count > 1 {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            categoryChip(
                                String(localized: "All", bundle: .module),
                                icon: "square.grid.2x2",
                                active: selectedCategoryID == nil
                            ) {
                                selectedCategoryID = nil
                            }
                            ForEach(store.categories) { cat in
                                categoryChip(
                                    cat.displayName,
                                    icon: cat.systemImage,
                                    active: selectedCategoryID == cat.id
                                ) {
                                    selectedCategoryID = selectedCategoryID == cat.id ? nil : cat.id
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Color.clear)
            }

            Section {
                ForEach(filteredSkills) { skill in
                    let category = store.categoryDescriptor(for: skill.category)
                    let isPinned = assistant.pinnedSkillIDs.contains(skill.id)

                    NavigationLink {
                        AssistantIOSSkillDetailView(assistant: assistant, skill: skill) { chosen in
                            runSkill(chosen)
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: category.systemImage)
                                .font(.body)
                                .foregroundStyle(skill.isEnabled ? theme.accentColor : .secondary)
                                .frame(width: 24)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(skill.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(skill.isEnabled ? .primary : .secondary)
                                    if isPinned {
                                        Text(String(localized: "Pinned", bundle: .module))
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(theme.accentColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(theme.accentFill, in: Capsule())
                                    }
                                    if !skill.isBuiltIn {
                                        Text(String(localized: "Custom", bundle: .module))
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Color.primary.opacity(0.06), in: Capsule())
                                    }
                                }
                                Text(skill.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 4)

                            Toggle("", isOn: Binding(
                                get: { skill.isEnabled },
                                set: { _ in store.toggleEnabled(id: skill.id) }
                            ))
                            .labelsHidden()
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if skill.isEnabled {
                            Button {
                                runSkill(skill)
                            } label: {
                                Label(String(localized: "Run", bundle: .module), systemImage: "play.fill")
                            }
                            .tint(.green)

                            Button {
                                assistant.togglePinnedSkill(skill.id)
                            } label: {
                                Label(
                                    isPinned
                                        ? String(localized: "Unpin", bundle: .module)
                                        : String(localized: "Pin", bundle: .module),
                                    systemImage: isPinned ? "pin.slash" : "pin"
                                )
                            }
                            .tint(.orange)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        if !skill.isBuiltIn {
                            Button(String(localized: "Delete", bundle: .module)) {
                                store.deleteSkill(id: skill.id)
                            }
                            .tint(.red)
                        }
                    }
                }
            } header: {
                Text("\(String(localized: "Skills", bundle: .module)) · \(filteredSkills.count)")
            } footer: {
                Text(String(localized: "Enabled skills guide the AI assistant with reusable runbooks. Tap any skill to inspect its instructions or run it immediately.", bundle: .module))
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $searchQuery, prompt: Text(String(localized: "Search skills…", bundle: .module)))
        .navigationTitle(String(localized: "Skills", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Done", bundle: .module)) { dismiss() }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    importError = nil
                    showImportSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(String(localized: "Import Skill", bundle: .module))
            }
        }
        .sheet(isPresented: $showImportSheet) {
            importSkillSheet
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
                showImportSheet = false
            }
        }
    }

    private func runSkill(_ skill: AssistantSkill) {
        if let onRunSkill {
            onRunSkill(skill)
        } else {
            if !assistant.pinnedSkillIDs.contains(skill.id) {
                assistant.togglePinnedSkill(skill.id)
            }
            assistant.send(skill.effectiveRunPrompt)
        }
        if showsDoneButton {
            dismiss()
        }
    }

    private var importSkillSheet: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Import from GitHub or URL", bundle: .module)) {
                    TextField("https://github.com/user/repo/blob/main/SKILL.md", text: $importURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button {
                        Task { await performURLImport() }
                    } label: {
                        if isImporting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(String(localized: "Fetch SKILL.md", bundle: .module))
                        }
                    }
                    .disabled(isImporting || importURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label(String(localized: "Import SKILL.md File…", bundle: .module), systemImage: "doc")
                    }
                }

                Section(String(localized: "Or Paste SKILL.md", bundle: .module)) {
                    TextEditor(text: $importMarkdown)
                        .font(.caption.monospaced())
                        .frame(minHeight: 160)
                    Button(String(localized: "Save Custom Skill", bundle: .module)) {
                        store.importFromMarkdown(importMarkdown)
                        importMarkdown = ""
                        showImportSheet = false
                    }
                    .disabled(importMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let importError {
                    Section {
                        Text(importError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(String(localized: "Import Skill", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", bundle: .module)) {
                        showImportSheet = false
                    }
                }
            }
        }
    }

    private func categoryChip(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? .white : .primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(active ? theme.accentSolid : Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func performURLImport() async {
        isImporting = true
        importError = nil
        defer { isImporting = false }
        do {
            _ = try await store.importFromURL(importURL)
            importURL = ""
            showImportSheet = false
        } catch {
            importError = error.localizedDescription
        }
    }
}

// MARK: - Skill Detail View

private struct AssistantIOSSkillDetailView: View {
    @Environment(\.assistantTheme) private var theme
    @Bindable var assistant: AssistantManager
    let skill: AssistantSkill
    let onRunSkill: (AssistantSkill) -> Void

    private var currentSkill: AssistantSkill {
        assistant.skillStore.skills.first(where: { $0.id == skill.id }) ?? skill
    }

    var body: some View {
        let category = assistant.skillStore.categoryDescriptor(for: currentSkill.category)

        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: category.systemImage)
                        .font(.title3)
                        .foregroundStyle(theme.accentColor)
                        .frame(width: 38, height: 38)
                        .background(theme.accentFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(currentSkill.name)
                            .font(.headline)
                        Text(category.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)

                Text(currentSkill.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if currentSkill.isEnabled {
                    Button {
                        onRunSkill(currentSkill)
                    } label: {
                        Label(String(localized: "Run This Skill Now", bundle: .module), systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!assistant.isReadyToChat)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
            }

            Section(String(localized: "Status", bundle: .module)) {
                Toggle(String(localized: "Enabled", bundle: .module), isOn: Binding(
                    get: { currentSkill.isEnabled },
                    set: { _ in assistant.skillStore.toggleEnabled(id: currentSkill.id) }
                ))
                Toggle(String(localized: "Pin in Chat", bundle: .module), isOn: Binding(
                    get: { assistant.pinnedSkillIDs.contains(currentSkill.id) },
                    set: { _ in assistant.togglePinnedSkill(currentSkill.id) }
                ))
                .disabled(!currentSkill.isEnabled)
            }

            Section(String(localized: "Runbook Instructions", bundle: .module)) {
                Text(currentSkill.instructions)
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(currentSkill.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
