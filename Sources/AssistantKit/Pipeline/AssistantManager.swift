//
//  AssistantManager.swift
//  AssistantKit
//
//  Multi-session AI Assistant orchestrator:
//  - Conversation CRUD, pinning, renaming, duplication, forking, compression, search
//  - Per-conversation Provider / Model / Interaction Mode / Tools toggle / Custom metadata
//  - Host-extensible tool groups, dynamic system context, skills, and memory ranking
//

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif
import Observation

#if canImport(FoundationModels)
@available(macOS 26.0, iOS 26.0, *)
private final class OnDeviceToolsHolder {
    let factory: @MainActor (AssistantConversation) -> [any FoundationModels.Tool]
    init(_ factory: @escaping @MainActor (AssistantConversation) -> [any FoundationModels.Tool]) {
        self.factory = factory
    }
}
#endif

@MainActor
@Observable
public final class AssistantManager {
    public let configuration: AssistantConfiguration
    public let providerStore: AIProviderStore
    public let skillStore: AssistantSkillStore
    public let templateStore: AssistantChatTemplateStore
    public let mcpService: AssistantMCPService

    public private(set) var conversations: [AssistantConversation] = []
    public private(set) var activeConversationID: UUID
    public private(set) var executingConversationIDs: Set<UUID> = []

    /// Transient floating notice above the composer when offered tools change mid-chat.
    public private(set) var toolsChangeHintText: String?
    private var toolsChangeHintTask: Task<Void, Never>?

    public var crossSessionMemoryEnabled: Bool {
        didSet { defaults.set(crossSessionMemoryEnabled, forKey: crossSessionMemoryKey) }
    }

    public var autoCompactContextEnabled: Bool {
        didSet { defaults.set(autoCompactContextEnabled, forKey: autoCompactContextKey) }
    }

    public var contextTokenBudget: Int {
        didSet { defaults.set(contextTokenBudget, forKey: contextBudgetKey) }
    }

    /// Lists every thought and tool call line directly under the ActivitySummary header.
    public var inlineActivityStepsEnabled: Bool {
        didSet { defaults.set(inlineActivityStepsEnabled, forKey: inlineActivityStepsKey) }
    }

    /// Keyboard send shortcut mode (`Return` vs `⌘ + Return` to send).
    public var composerSendBehavior: AssistantComposerSendBehavior {
        didSet { defaults.set(composerSendBehavior.rawValue, forKey: composerSendBehaviorKey) }
    }

    /// Automatically turns large pasted clipboard text into a `.textFile` attachment.
    public var pasteLargeTextAsAttachment: Bool {
        didSet { defaults.set(pasteLargeTextAsAttachment, forKey: pasteLargeTextAsAttachmentKey) }
    }

    /// Minimum character length before pasted text converts into an attachment.
    public var largeTextPasteThreshold: Int {
        didSet { defaults.set(max(128, largeTextPasteThreshold), forKey: largeTextPasteThresholdKey) }
    }

    /// Optional extra instructions appended to the system prompt (language, style, rules).
    public var additionalSystemPrompt: String {
        didSet { defaults.set(additionalSystemPrompt, forKey: additionalSystemPromptKey) }
    }

    /// Appends runtime metadata (current date / model name). Turn off for stricter Prompt Caching.
    public var includeDynamicSystemInfo: Bool {
        didSet { defaults.set(includeDynamicSystemInfo, forKey: includeDynamicSystemInfoKey) }
    }

    /// Globally enabled tool group IDs offered in Agent mode.
    public var enabledToolGroupIDs: Set<String> {
        didSet {
            let raw = Array(enabledToolGroupIDs).sorted()
            defaults.set(raw, forKey: enabledToolGroupsKey)
        }
    }

    // MARK: - Host Extension Hooks

    /// Supplies extra domain-specific system instructions for a conversation turn.
    @ObservationIgnored public var dynamicSystemContextProvider: (@MainActor (_ conversation: AssistantConversation, _ compactForOnDevice: Bool) -> String)?

    /// Supplies host tools for a conversation turn in Agent mode.
    @ObservationIgnored public var dynamicToolsProvider: (@MainActor (_ conversation: AssistantConversation, _ enabledGroupIDs: Set<String>) -> [any AssistantTool])?

    /// Optional extra fingerprint input included in context usage refresh caching.
    @ObservationIgnored public var contextFingerprintExtraProvider: (@MainActor (_ conversation: AssistantConversation) -> Int)?

    /// Optional priority predicate for cross-session memory selection.
    @ObservationIgnored public var crossSessionMemoryPriority: (@MainActor (_ candidate: AssistantConversation, _ active: AssistantConversation) -> Bool)?

    /// Notifies host (e.g., Live Activity or background task grace controller) when active runs change.
    @ObservationIgnored public var onExecutingSessionsChanged: (@MainActor (Set<UUID>) -> Void)?

    /// Notifies host when a conversation's approval gate resolves (e.g. 1-hour trust window).
    @ObservationIgnored public var onApprovalResolved: (@MainActor (AssistantApprovalRequest, AssistantApprovalDecision) -> Void)?

    @ObservationIgnored private var onDeviceToolsBox: AnyObject?

    #if canImport(FoundationModels)
    @available(macOS 26.0, iOS 26.0, *)
    public func setOnDeviceToolsProvider(
        _ provider: @escaping @MainActor (AssistantConversation) -> [any FoundationModels.Tool]
    ) {
        onDeviceToolsBox = OnDeviceToolsHolder(provider)
    }

    @available(macOS 26.0, iOS 26.0, *)
    internal func resolveOnDeviceTools(for conversationID: UUID) -> [any FoundationModels.Tool] {
        guard let holder = onDeviceToolsBox as? OnDeviceToolsHolder else { return [] }
        let conv = conversation(id: conversationID) ?? activeConversation
        return holder.factory(conv)
    }
    #endif

    public struct ContextUsageSnapshot: Equatable, Sendable {
        public let usedTokens: Int
        public let budget: Int
        public let isCompacted: Bool
        public let didPrune: Bool

        public init(usedTokens: Int, budget: Int, isCompacted: Bool, didPrune: Bool) {
            self.usedTokens = usedTokens
            self.budget = budget
            self.isCompacted = isCompacted
            self.didPrune = didPrune
        }
    }

    public private(set) var contextUsageCache: [UUID: ContextUsageSnapshot] = [:]

    /// True while the user is actively typing in compact/accessory mobile composer.
    public var isComposerActive = false

    private let crossSessionMemoryKey: String
    private let autoCompactContextKey: String
    private let contextBudgetKey: String
    private let inlineActivityStepsKey: String
    private let enabledToolGroupsKey: String
    private let composerSendBehaviorKey: String
    private let pasteLargeTextAsAttachmentKey: String
    private let largeTextPasteThresholdKey: String
    private let additionalSystemPromptKey: String
    private let includeDynamicSystemInfoKey: String

    private let defaults: UserDefaults
    private let diskStore: AssistantConversationDiskStore
    private let remoteClient: RemoteLLMClient
    private var sessions: [UUID: AssistantSession] = [:]
    private var draftBuffer: [UUID: String] = [:]
    private var draftAttachmentsBuffer: [UUID: [AssistantAttachment]] = [:]
    @ObservationIgnored private var draftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var contextUsageFingerprints: [UUID: Int] = [:]
    @ObservationIgnored private var contextUsageTasks: [UUID: Task<Void, Never>] = [:]

    private static let memoryDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM d"
        return df
    }()

    public init(
        configuration: AssistantConfiguration = .default,
        providerStore: AIProviderStore? = nil,
        skillStore: AssistantSkillStore? = nil,
        templateStore: AssistantChatTemplateStore? = nil,
        mcpService: AssistantMCPService? = nil,
        diskStore: AssistantConversationDiskStore? = nil,
        remoteClient: RemoteLLMClient? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.configuration = configuration
        self.defaults = defaults
        self.providerStore = providerStore ?? AIProviderStore(
            storageNamespace: configuration.storageNamespace,
            keychainService: configuration.keychainService,
            defaults: defaults
        )
        self.skillStore = skillStore ?? AssistantSkillStore(
            storageNamespace: configuration.storageNamespace,
            builtInSkills: configuration.builtInSkills,
            categories: configuration.skillCategories,
            defaults: defaults
        )
        self.templateStore = templateStore ?? AssistantChatTemplateStore(
            storageNamespace: configuration.storageNamespace,
            builtInTemplates: configuration.builtInTemplates,
            defaults: defaults
        )
        self.mcpService = mcpService ?? AssistantMCPService(
            storageNamespace: configuration.storageNamespace,
            defaults: defaults
        )
        self.diskStore = diskStore ?? AssistantConversationDiskStore(
            baseDirectory: configuration.diskDirectoryURL,
            directoryName: configuration.diskDirectoryName,
            storageNamespace: configuration.storageNamespace
        )
        self.remoteClient = remoteClient ?? RemoteLLMClient(
            session: RemoteLLMClient.makeStreamingSession(timeoutInterval: configuration.streamingRequestTimeout),
            requestTimeout: configuration.streamingRequestTimeout
        )

        let ns = configuration.storageNamespace
        self.crossSessionMemoryKey = "\(ns).crossSessionMemory"
        self.autoCompactContextKey = "\(ns).autoCompactContext"
        self.contextBudgetKey = "\(ns).contextTokenBudget"
        self.inlineActivityStepsKey = "\(ns).inlineActivitySteps"
        self.enabledToolGroupsKey = "\(ns).enabledToolGroups"
        self.composerSendBehaviorKey = "\(ns).composerSendBehavior"
        self.pasteLargeTextAsAttachmentKey = "\(ns).pasteLargeTextAsAttachment"
        self.largeTextPasteThresholdKey = "\(ns).largeTextPasteThreshold"
        self.additionalSystemPromptKey = "\(ns).additionalSystemPrompt"
        self.includeDynamicSystemInfoKey = "\(ns).includeDynamicSystemInfo"

        self.crossSessionMemoryEnabled = defaults.object(forKey: crossSessionMemoryKey) as? Bool ?? true
        self.autoCompactContextEnabled = defaults.object(forKey: autoCompactContextKey) as? Bool ?? true
        let savedBudget = defaults.integer(forKey: contextBudgetKey)
        self.contextTokenBudget = savedBudget > 0 ? savedBudget : configuration.defaultContextTokenBudget
        self.inlineActivityStepsEnabled = defaults.bool(forKey: inlineActivityStepsKey)
        if let rawSendBehavior = defaults.string(forKey: composerSendBehaviorKey),
           let parsed = AssistantComposerSendBehavior(rawValue: rawSendBehavior)
        {
            self.composerSendBehavior = parsed
        } else {
            self.composerSendBehavior = configuration.defaultComposerSendBehavior
        }
        self.pasteLargeTextAsAttachment = defaults.object(forKey: pasteLargeTextAsAttachmentKey) as? Bool ?? true
        let savedThreshold = defaults.integer(forKey: largeTextPasteThresholdKey)
        self.largeTextPasteThreshold = savedThreshold >= 128 ? savedThreshold : configuration.defaultLargeTextPasteThreshold
        self.additionalSystemPrompt = defaults.string(forKey: additionalSystemPromptKey) ?? ""
        self.includeDynamicSystemInfo = defaults.object(forKey: includeDynamicSystemInfoKey) as? Bool ?? true

        let validGroupIDs = Set(configuration.toolGroups.map(\.id))
        if let rawGroups = defaults.stringArray(forKey: enabledToolGroupsKey) {
            self.enabledToolGroupIDs = Set(rawGroups).intersection(validGroupIDs)
        } else {
            self.enabledToolGroupIDs = validGroupIDs
        }

        let loaded = self.diskStore.loadIndex()
        if let first = Self.sorted(loaded).first {
            self.conversations = Self.sorted(loaded)
            self.activeConversationID = first.id
            if first.messageCount > 0 {
                preloadSessionAsync(for: first.id)
            }
        } else {
            let initial = AssistantConversation()
            self.conversations = [initial]
            self.activeConversationID = initial.id
            self.diskStore.saveIndex([initial])
        }
    }

    private func makeSessionInstance(
        conversationID: UUID,
        messages: [AssistantChatMessage],
        isLoadingMessages: Bool = false
    ) -> AssistantSession {
        let created = AssistantSession(
            conversationID: conversationID,
            messages: messages,
            manager: self,
            remoteClient: remoteClient,
            isLoadingMessages: isLoadingMessages
        )
        created.approvalGate.onResolveDecision = { [weak self] request, decision in
            self?.onApprovalResolved?(request, decision)
        }
        return created
    }

    private func preloadSessionAsync(for id: UUID) {
        guard sessions[id] == nil else { return }
        let expectsMessages = (conversation(id: id)?.messageCount ?? 0) > 0
        let created = makeSessionInstance(conversationID: id, messages: [], isLoadingMessages: expectsMessages)
        sessions[id] = created
        guard expectsMessages else { return }
        let store = diskStore
        Task { @MainActor [weak self, weak created] in
            let msgs = await store.loadMessagesAsync(for: id)
            guard let self, let created, self.sessions[id] === created else { return }
            created.hydrateMessagesFromDisk(msgs)
        }
    }

    // MARK: - Active Conversation & Session Accessors

    public var activeConversation: AssistantConversation {
        conversation(id: activeConversationID) ?? conversations.first ?? AssistantConversation()
    }

    public var activeSession: AssistantSession {
        session(for: activeConversationID)
    }

    public func conversation(id: UUID) -> AssistantConversation? {
        conversations.first { $0.id == id }
    }

    public func sessionIfLoaded(for id: UUID) -> AssistantSession? {
        sessions[id]
    }

    public func session(for id: UUID) -> AssistantSession {
        if let cached = sessions[id] { return cached }
        let msgs = diskStore.loadMessages(for: id)
        let created = makeSessionInstance(conversationID: id, messages: msgs)
        sessions[id] = created
        return created
    }

    public var pendingApprovalConversationIDs: Set<UUID> {
        Set(sessions.values.compactMap { $0.approvalGate.hasPendingRequest ? $0.conversationID : nil })
    }

    public var totalPendingApprovalCount: Int {
        pendingApprovalConversationIDs.count
    }

    public func hasPendingApproval(for conversationID: UUID) -> Bool {
        sessionIfLoaded(for: conversationID)?.approvalGate.hasPendingRequest ?? false
    }

    public var backgroundActivityCount: Int {
        let runningOthers = executingConversationIDs.filter { $0 != activeConversationID }.count
        let approvalOthers = pendingApprovalConversationIDs.filter { $0 != activeConversationID }.count
        return runningOthers + approvalOthers
    }

    public func denyAllPendingApprovals() {
        for session in sessions.values {
            session.approvalGate.denyPending()
        }
    }

    // MARK: - Convenience Forwarding

    public var messages: [AssistantChatMessage] { activeSession.messages }
    public var streamText: String { activeSession.streamText }
    public var streamReasoning: String { activeSession.streamReasoning }
    public var isStreaming: Bool { activeSession.isStreaming }
    public var activeToolStatus: String? { activeSession.activeToolStatus }

    public var pinnedSkillIDs: Set<String> {
        get { activeConversation.pinnedSkillIDs }
        set {
            updateMetadata(activeConversationID) { $0.pinnedSkillIDs = newValue }
            activeSession.resetOnDeviceContext()
        }
    }

    public var draftText: String {
        get {
            if let buffered = draftBuffer[activeConversationID] {
                return buffered
            }
            return activeConversation.draftText
        }
        set {
            let cid = activeConversationID
            let current = draftBuffer[cid] ?? conversation(id: cid)?.draftText ?? ""
            guard current != newValue else { return }
            draftBuffer[cid] = newValue
            scheduleDraftPersist(for: cid)
        }
    }

    /// Per-conversation in-memory unsent attachments, preserved when switching conversations.
    public var draftAttachments: [AssistantAttachment] {
        get { draftAttachmentsBuffer[activeConversationID] ?? [] }
        set {
            let cid = activeConversationID
            if newValue.isEmpty {
                draftAttachmentsBuffer.removeValue(forKey: cid)
            } else {
                draftAttachmentsBuffer[cid] = newValue
            }
        }
    }

    public func draftAttachments(for conversationID: UUID) -> [AssistantAttachment] {
        draftAttachmentsBuffer[conversationID] ?? []
    }

    public func setDraftAttachments(_ attachments: [AssistantAttachment], for conversationID: UUID) {
        if attachments.isEmpty {
            draftAttachmentsBuffer.removeValue(forKey: conversationID)
        } else {
            draftAttachmentsBuffer[conversationID] = attachments
        }
    }

    public func flushDraft(for conversationID: UUID? = nil) {
        let cid = conversationID ?? activeConversationID
        draftPersistTask?.cancel()
        draftPersistTask = nil
        guard let buffered = draftBuffer[cid],
              let idx = conversations.firstIndex(where: { $0.id == cid })
        else { return }
        if conversations[idx].draftText != buffered {
            conversations[idx].draftText = buffered
            diskStore.saveIndex(conversations)
        }
    }

    private func scheduleDraftPersist(for cid: UUID) {
        draftPersistTask?.cancel()
        draftPersistTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let self else { return }
            self.flushDraft(for: cid)
        }
    }

    public func togglePinnedSkill(_ skillID: String) {
        var set = pinnedSkillIDs
        if set.contains(skillID) { set.remove(skillID) } else { set.insert(skillID) }
        pinnedSkillIDs = set
    }

    public func send(_ text: String, attachments: [AssistantAttachment] = []) {
        activeSession.send(text, attachments: attachments)
    }

    public func stopGenerating() {
        activeSession.stopGenerating()
    }

    // MARK: - Tools Configuration & Cache-Invalidation Hint

    public var availableToolGroups: [AssistantToolGroupDescriptor] {
        configuration.toolGroups
    }

    public func toolsEnabled(for conversationID: UUID) -> Bool {
        conversation(id: conversationID)?.effectiveToolsEnabled ?? true
    }

    public func setToolsEnabled(_ enabled: Bool, for conversationID: UUID) {
        let before = toolsEnabled(for: conversationID)
        updateMetadata(conversationID) { $0.toolsEnabled = enabled }
        maybeShowToolsChangeHint(
            conversationID: conversationID,
            toolsEnabledBefore: before,
            toolsEnabledAfter: enabled,
            selectionChanged: false
        )
    }

    public func toggleToolGroup(_ groupID: String, in conversationID: UUID) {
        let beforeTools = toolsEnabled(for: conversationID)
        let turnedOn: Bool
        if enabledToolGroupIDs.contains(groupID) {
            enabledToolGroupIDs.remove(groupID)
            turnedOn = false
        } else {
            enabledToolGroupIDs.insert(groupID)
            turnedOn = true
        }
        let afterTools = AssistantToolsSelectionPolicy.toolsEnabledAfterSelection(
            selectionTurnedOn: turnedOn,
            toolsEnabled: beforeTools,
            modelSupportsTools: true
        )
        if afterTools != beforeTools {
            updateMetadata(conversationID) { $0.toolsEnabled = afterTools }
        }
        maybeShowToolsChangeHint(
            conversationID: conversationID,
            toolsEnabledBefore: beforeTools,
            toolsEnabledAfter: afterTools,
            selectionChanged: true
        )
    }

    private func maybeShowToolsChangeHint(
        conversationID: UUID,
        toolsEnabledBefore: Bool,
        toolsEnabledAfter: Bool,
        selectionChanged: Bool
    ) {
        let msgs = session(for: conversationID).messages
        guard AssistantToolsSelectionPolicy.shouldHintToolsChange(
            toolsEnabledBefore: toolsEnabledBefore,
            toolsEnabledAfter: toolsEnabledAfter,
            selectionChanged: selectionChanged,
            conversationHasMessages: AssistantToolsSelectionPolicy.conversationHasMessages(msgs)
        ) else { return }

        toolsChangeHintTask?.cancel()
        toolsChangeHintText = String(localized: "Tools changed. The next reply may take a little longer.", bundle: .module)
        toolsChangeHintTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.toolsChangeHintText = nil
        }
    }

    /// Builds a frozen `AssistantToolSet` snapshot for one turn of `conversationID`.
    public func makeToolSet(for conversationID: UUID) -> AssistantToolSet {
        guard toolsEnabled(for: conversationID) else {
            return .empty
        }
        let conv = conversation(id: conversationID) ?? activeConversation
        let mode = interactionMode(for: conversationID)
        if mode == .ask {
            if configuration.supportsAgentModeUpgrade {
                return AssistantToolSet(tools: [RequestAgentModeTool()], injectReason: false)
            }
            return .empty
        }
        var active = dynamicToolsProvider?(conv, enabledToolGroupIDs) ?? []
        if enabledToolGroupIDs.contains(AssistantToolGroupDescriptor.skillsGroupID) || configuration.toolGroups.isEmpty,
           !skillStore.enabledSkills.isEmpty
        {
            active.append(LoadSkillTool(lookupSkill: { [skillStore] query in
                skillStore.skill(idOrName: query)
            }))
        }
        let mcpGroupAllowed = !configuration.toolGroups.contains(where: { $0.id == AssistantToolGroupDescriptor.mcpGroupID })
            || enabledToolGroupIDs.contains(AssistantToolGroupDescriptor.mcpGroupID)
        if mcpGroupAllowed {
            active.append(contentsOf: mcpService.makeAssistantTools())
        }
        return AssistantToolSet(tools: active, injectReason: true)
    }

    // MARK: - Provider Resolution

    public func effectiveSelection(for conversationID: UUID? = nil) -> AIActiveSelection {
        let appleReady = providerStore.isAppleIntelligenceReady
        let pccReady = providerStore.isPrivateCloudComputeReady
        if let cid = conversationID ?? Optional(activeConversationID),
           let override = conversation(id: cid)?.providerSelection
        {
            switch override {
            case .appleIntelligence where appleReady:
                return .appleIntelligence
            case .applePrivateCloudCompute where pccReady:
                return .applePrivateCloudCompute
            case let .custom(id) where providerStore.providers.contains(where: { $0.id == id && $0.isEnabled }):
                return .custom(providerId: id)
            default:
                break
            }
        }
        return providerStore.effectiveSelection(appleIntelligenceAvailable: appleReady, pccAvailable: pccReady)
    }

    public func resolvedProviderConfig(for conversationID: UUID, providerId: String) -> AIProviderConfig? {
        guard var config = providerStore.provider(id: providerId), config.isEnabled else { return nil }
        if let overrideModel = conversation(id: conversationID)?.modelOverride, !overrideModel.isEmpty {
            config.model = overrideModel
        }
        return config
    }

    public func activeModelCapabilities(for conversationID: UUID? = nil) -> AssistantModelCapabilities {
        let cid = conversationID ?? activeConversationID
        let selection = effectiveSelection(for: cid)
        let config: AIProviderConfig? = {
            if case let .custom(providerId) = selection {
                return resolvedProviderConfig(for: cid, providerId: providerId)
            }
            return nil
        }()
        return AssistantModelCapabilities.resolved(for: selection, config: config)
    }

    /// True when `attachments` contains image(s) without text fallbacks and the selected
    /// model does not advertise `.visual` capability.
    public func hasUnsupportedVisualAttachments(
        _ attachments: [AssistantAttachment],
        for conversationID: UUID? = nil
    ) -> Bool {
        guard !activeModelCapabilities(for: conversationID).contains(.visual) else { return false }
        return attachments.contains(where: \.requiresVisualInput)
    }

    public var isReadyToChat: Bool {
        switch effectiveSelection(for: activeConversationID) {
        case .appleIntelligence:
            return providerStore.isAppleIntelligenceReady
        case .applePrivateCloudCompute:
            return providerStore.isPrivateCloudComputeReady
        case let .custom(providerId):
            guard let config = resolvedProviderConfig(for: activeConversationID, providerId: providerId) else { return false }
            return providerStore.hasCredential(for: config) && !config.model.isEmpty
        }
    }

    public var activeProviderLabel: String {
        let appleReady = providerStore.isAppleIntelligenceReady
        switch effectiveSelection(for: activeConversationID) {
        case .appleIntelligence:
            return String(localized: "Apple Intelligence", bundle: .module)
        case .applePrivateCloudCompute:
            return String(localized: "Apple Intelligence (PCC)", bundle: .module)
        case let .custom(id):
            return providerStore.provider(id: id)?.name ?? providerStore.activeDisplayName(appleIntelligenceAvailable: appleReady)
        }
    }

    public func activeModelLabel(for conversationID: UUID? = nil) -> String {
        let cid = conversationID ?? activeConversationID
        switch effectiveSelection(for: cid) {
        case .appleIntelligence:
            return String(localized: "On-Device", bundle: .module)
        case .applePrivateCloudCompute:
            return String(localized: "Private Cloud Compute", bundle: .module)
        case let .custom(id):
            return resolvedProviderConfig(for: cid, providerId: id)?.model ?? ""
        }
    }

    public func setActiveConversationProvider(_ selection: AIActiveSelection, modelOverride: String? = nil) {
        providerStore.selectActive(selection)
        updateMetadata(activeConversationID) { conv in
            conv.providerSelection = selection
            conv.modelOverride = modelOverride
        }
    }

    public func setActiveConversationModel(_ model: String, for providerId: String) {
        providerStore.setModel(model, for: providerId)
        updateMetadata(activeConversationID) { conv in
            conv.providerSelection = .custom(providerId: providerId)
            conv.modelOverride = model
        }
    }

    // MARK: - Conversation CRUD

    @discardableResult
    public func createNewConversation(
        pinnedSkills: Set<String>? = nil,
        customMetadata: [String: AssistantJSONValue] = [:],
        select: Bool = true
    ) -> AssistantConversation {
        if select,
           let current = conversation(id: activeConversationID),
           current.messageCount == 0,
           activeSession.messages.isEmpty,
           !activeSession.isStreaming,
           customMetadata.isEmpty
        {
            return current
        }

        let conv = AssistantConversation(
            pinnedSkillIDs: pinnedSkills ?? [],
            customMetadata: customMetadata
        )
        conversations.insert(conv, at: 0)
        conversations = Self.sorted(conversations)
        diskStore.saveIndex(conversations)
        if select {
            flushDraft(for: activeConversationID)
            activeConversationID = conv.id
        }
        return conv
    }

    @discardableResult
    public func createConversation(
        from template: AssistantChatTemplate,
        select: Bool = true
    ) -> AssistantConversation {
        let conv = AssistantConversation(
            title: template.name,
            icon: template.icon,
            shouldAutoRename: true,
            templateID: template.id,
            templateSystemPrompt: template.systemPrompt,
            templateInheritDefaultPrompt: template.inheritDefaultPrompt
        )
        conversations.insert(conv, at: 0)
        conversations = Self.sorted(conversations)
        diskStore.saveIndex(conversations)
        if select {
            flushDraft(for: activeConversationID)
            activeConversationID = conv.id
        }
        return conv
    }

    public func selectConversation(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        flushDraft(for: activeConversationID)
        activeConversationID = id
        preloadSessionAsync(for: id)
    }

    public func renameConversation(_ id: UUID, title: String, icon: String? = nil) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updateMetadata(id) { conv in
            conv.title = trimmed
            if let icon, !icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                conv.icon = icon.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            conv.shouldAutoRename = false
        }
    }

    public func togglePin(_ id: UUID) {
        updateMetadata(id) { conv in
            conv.isPinned.toggle()
        }
    }

    @discardableResult
    public func duplicateConversation(_ id: UUID, upToMessageID: UUID? = nil) -> AssistantConversation? {
        guard let source = conversation(id: id) else { return nil }
        var sourceMessages = session(for: id).messages
        if let cutoff = upToMessageID, let idx = sourceMessages.firstIndex(where: { $0.id == cutoff }) {
            sourceMessages = Array(sourceMessages[...idx])
        }
        let clonedMessages = sourceMessages.map { msg in
            AssistantChatMessage(
                id: UUID(),
                role: msg.role,
                text: msg.text,
                reasoning: msg.reasoning,
                thinkingDuration: msg.thinkingDuration,
                isPlaceholderText: msg.isPlaceholderText,
                turnGroupID: msg.turnGroupID,
                toolExecution: msg.toolExecution,
                attachments: msg.attachments,
                timestamp: msg.timestamp,
                modelLabel: msg.modelLabel
            )
        }
        let copyTitle = String(localized: "\(source.title) Copy", bundle: .module)
        let cloned = AssistantConversation(
            title: copyTitle,
            icon: source.icon,
            shouldAutoRename: false,
            isPinned: false,
            lastMessagePreview: Self.previewText(from: clonedMessages),
            messageCount: clonedMessages.count,
            providerSelection: source.providerSelection,
            modelOverride: source.modelOverride,
            pinnedSkillIDs: source.pinnedSkillIDs,
            interactionMode: source.interactionMode,
            toolsEnabled: source.toolsEnabled,
            customMetadata: source.customMetadata
        )
        conversations.insert(cloned, at: 0)
        conversations = Self.sorted(conversations)
        diskStore.saveMessages(clonedMessages, for: cloned.id)
        diskStore.saveIndex(conversations)
        sessions[cloned.id] = makeSessionInstance(conversationID: cloned.id, messages: clonedMessages)
        flushDraft(for: activeConversationID)
        activeConversationID = cloned.id
        return cloned
    }

    public func compressConversation(_ id: UUID) {
        guard let source = conversation(id: id) else { return }
        let sourceMessages = session(for: id).messages
        guard !sourceMessages.isEmpty else { return }

        guard case let .custom(providerId) = effectiveSelection(for: id),
              let config = resolvedProviderConfig(for: id, providerId: providerId)
        else {
            let digest = ConversationContextBuilder.buildOnDeviceHistoryDigest(from: sourceMessages, maxChars: 2_400)
            let fresh = AssistantConversation(
                title: source.title,
                icon: "🗜️",
                shouldAutoRename: false,
                lastMessagePreview: String(digest.prefix(120)),
                messageCount: 1,
                pinnedSkillIDs: source.pinnedSkillIDs,
                customMetadata: source.customMetadata
            )
            let msg = AssistantChatMessage(role: .assistant, text: digest)
            conversations.insert(fresh, at: 0)
            conversations = Self.sorted(conversations)
            diskStore.saveMessages([msg], for: fresh.id)
            diskStore.saveIndex(conversations)
            sessions[fresh.id] = makeSessionInstance(conversationID: fresh.id, messages: [msg])
            flushDraft(for: activeConversationID)
            activeConversationID = fresh.id
            return
        }

        let transcript = ConversationContextBuilder.exportMarkdown(conversation: source, messages: sourceMessages)
        let fresh = AssistantConversation(
            title: source.title,
            icon: "🗜️",
            shouldAutoRename: false,
            providerSelection: source.providerSelection,
            modelOverride: source.modelOverride,
            pinnedSkillIDs: source.pinnedSkillIDs,
            interactionMode: source.interactionMode,
            toolsEnabled: source.toolsEnabled,
            customMetadata: source.customMetadata
        )
        conversations.insert(fresh, at: 0)
        conversations = Self.sorted(conversations)
        diskStore.saveIndex(conversations)
        flushDraft(for: activeConversationID)
        activeConversationID = fresh.id

        let newSession = session(for: fresh.id)
        Task { @MainActor in
            let apiKey = await providerStore.apiKeyAsync(for: config.id)
            newSession.runCompressionStream(
                sourceTitle: source.title,
                sourceTranscript: transcript,
                config: config,
                apiKey: apiKey
            )
        }
    }

    public func deleteConversation(_ id: UUID) {
        sessions[id]?.stopGenerating()
        sessions.removeValue(forKey: id)
        draftBuffer.removeValue(forKey: id)
        draftAttachmentsBuffer.removeValue(forKey: id)
        contextUsageCache.removeValue(forKey: id)
        contextUsageFingerprints.removeValue(forKey: id)
        contextUsageTasks[id]?.cancel()
        contextUsageTasks.removeValue(forKey: id)
        executingConversationIDs.remove(id)
        conversations.removeAll { $0.id == id }
        diskStore.deleteMessages(for: id)

        if conversations.isEmpty {
            let fresh = AssistantConversation()
            conversations = [fresh]
            activeConversationID = fresh.id
        } else if activeConversationID == id {
            activeConversationID = conversations[0].id
        }
        diskStore.saveIndex(conversations)
        onExecutingSessionsChanged?(executingConversationIDs)
    }

    public func eraseAllConversations() {
        for (_, sess) in sessions {
            sess.stopGenerating()
        }
        sessions.removeAll()
        draftBuffer.removeAll()
        draftAttachmentsBuffer.removeAll()
        contextUsageCache.removeAll()
        contextUsageFingerprints.removeAll()
        for (_, task) in contextUsageTasks { task.cancel() }
        contextUsageTasks.removeAll()
        executingConversationIDs.removeAll()
        diskStore.eraseAll()

        let fresh = AssistantConversation()
        conversations = [fresh]
        activeConversationID = fresh.id
        diskStore.saveIndex(conversations)
        onExecutingSessionsChanged?(executingConversationIDs)
    }

    public func exportMarkdown(for id: UUID) -> String {
        guard let conv = conversation(id: id) else { return "" }
        let msgs = session(for: id).messages
        return ConversationContextBuilder.exportMarkdown(conversation: conv, messages: msgs)
    }

    public func searchConversationIDs(query: String) async -> Set<UUID> {
        await diskStore.matchingConversationIDs(query: query, in: conversations)
    }

    // MARK: - Internal & Host Metadata Callbacks

    func persistMessages(_ messages: [AssistantChatMessage], for id: UUID) {
        diskStore.saveMessages(messages, for: id)
        updateMetadata(id, touchUpdatedAt: true) { conv in
            conv.messageCount = messages.count
            conv.lastMessagePreview = Self.previewText(from: messages)
        }
    }

    func markExecuting(_ id: UUID, running: Bool) {
        if running {
            executingConversationIDs.insert(id)
        } else {
            executingConversationIDs.remove(id)
        }
        onExecutingSessionsChanged?(executingConversationIDs)
    }

    func applyAutoTitle(for id: UUID, title: String, emoji: String?) {
        guard let conv = conversation(id: id), conv.shouldAutoRename else { return }
        updateMetadata(id) { item in
            item.title = title
            if let emoji, !emoji.isEmpty {
                item.icon = emoji
            }
            item.shouldAutoRename = false
        }
    }

    func saveSummary(_ summary: String, messageCount: Int, for id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        updateMetadata(id) { item in
            item.summary = summary
            item.summaryMessageCount = messageCount
        }
    }

    public func saveCompactedSummary(_ summary: String, upToMessageID: UUID, for id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        updateMetadata(id) { item in
            item.compactedSummary = summary
            item.compactedUpToMessageID = upToMessageID
        }
    }

    public func clearCompactedSummary(for id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        updateMetadata(id) { item in
            item.compactedSummary = nil
            item.compactedUpToMessageID = nil
        }
    }

    public func cachedContextUsage(for conversationID: UUID) -> ContextUsageSnapshot {
        if let hit = contextUsageCache[conversationID], hit.budget == contextTokenBudget {
            return hit
        }
        let conv = conversation(id: conversationID)
        let sess = sessionIfLoaded(for: conversationID)
        return ContextUsageSnapshot(
            usedTokens: sess?.lastEstimatedTokens ?? 0,
            budget: contextTokenBudget,
            isCompacted: conv?.compactedSummary != nil,
            didPrune: sess?.didPruneContext ?? false
        )
    }

    public func scheduleContextUsageRefresh(for conversationID: UUID) {
        let conv = conversation(id: conversationID) ?? activeConversation
        let sess = sessionIfLoaded(for: conversationID)
        let messages = sess?.messages ?? []

        var hasher = Hasher()
        hasher.combine(sess?.messageRevision ?? 0)
        hasher.combine(contextTokenBudget)
        hasher.combine(conv.compactedUpToMessageID)
        hasher.combine(conv.compactedSummary?.count ?? 0)
        hasher.combine(conv.effectiveToolsEnabled)
        hasher.combine(conv.effectiveMode)
        hasher.combine(conv.pinnedSkillIDs.count)
        hasher.combine(conv.customMetadata)
        hasher.combine(enabledToolGroupIDs.count)
        hasher.combine(crossSessionMemoryEnabled)
        if let extra = contextFingerprintExtraProvider?(conv) {
            hasher.combine(extra)
        }
        let fingerprint = hasher.finalize()

        if contextUsageFingerprints[conversationID] == fingerprint,
           contextUsageCache[conversationID] != nil
        {
            return
        }
        contextUsageFingerprints[conversationID] = fingerprint
        contextUsageTasks[conversationID]?.cancel()

        let base = buildInstructions(for: conversationID, compactForOnDevice: false)
        let tools = makeToolSet(for: conversationID).schemas
        let budget = contextTokenBudget
        let summary = conv.compactedSummary
        let boundary = conv.compactedUpToMessageID

        contextUsageTasks[conversationID] = Task { @MainActor [weak self] in
            let prepared = await Task.detached(priority: .utility) {
                ConversationContextBuilder.build(
                    messages: messages,
                    baseSystemPrompt: base,
                    tools: tools,
                    tokenBudget: budget,
                    compactedSummary: summary,
                    compactedUpToMessageID: boundary
                )
            }.value
            guard !Task.isCancelled, let self else { return }
            let snapshot = ContextUsageSnapshot(
                usedTokens: prepared.estimatedTokens,
                budget: budget,
                isCompacted: prepared.didCompact,
                didPrune: prepared.didPrune
            )
            if self.contextUsageCache[conversationID] != snapshot {
                self.contextUsageCache[conversationID] = snapshot
            }
        }
    }

    public func estimatedContextUsage(for conversationID: UUID) -> (usedTokens: Int, budget: Int, isCompacted: Bool, didPrune: Bool) {
        let conv = conversation(id: conversationID)
        let sess = session(for: conversationID)
        let base = buildInstructions(for: conversationID, compactForOnDevice: false)
        let tools = makeToolSet(for: conversationID).schemas
        let prepared = ConversationContextBuilder.build(
            messages: sess.messages,
            baseSystemPrompt: base,
            tools: tools,
            tokenBudget: contextTokenBudget,
            compactedSummary: conv?.compactedSummary,
            compactedUpToMessageID: conv?.compactedUpToMessageID
        )
        let snapshot = ContextUsageSnapshot(
            usedTokens: prepared.estimatedTokens,
            budget: contextTokenBudget,
            isCompacted: prepared.didCompact,
            didPrune: prepared.didPrune
        )
        contextUsageCache[conversationID] = snapshot
        return (snapshot.usedTokens, snapshot.budget, snapshot.isCompacted, snapshot.didPrune)
    }

    public func updateMetadata(_ id: UUID, touchUpdatedAt: Bool = false, _ mutate: (inout AssistantConversation) -> Void) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        mutate(&conversations[idx])
        if touchUpdatedAt {
            conversations[idx].updatedAt = Date()
        }
        conversations = Self.sorted(conversations)
        diskStore.saveIndex(conversations)
    }

    // MARK: - Mode & System Prompt

    public func interactionMode(for conversationID: UUID) -> AssistantInteractionMode {
        conversation(id: conversationID)?.effectiveMode ?? .agent
    }

    public func setInteractionMode(_ mode: AssistantInteractionMode, for conversationID: UUID) {
        let before = interactionMode(for: conversationID)
        updateMetadata(conversationID) { conv in
            conv.interactionMode = mode
        }
        if before != mode {
            maybeShowToolsChangeHint(
                conversationID: conversationID,
                toolsEnabledBefore: toolsEnabled(for: conversationID),
                toolsEnabledAfter: toolsEnabled(for: conversationID),
                selectionChanged: true
            )
        }
    }

    public func buildInstructions(for conversationID: UUID, compactForOnDevice: Bool) -> String {
        let conv = conversation(id: conversationID) ?? activeConversation
        let baseDefault = conv.effectiveMode == .ask
            ? configuration.askModeSystemPrompt
            : configuration.agentModeSystemPrompt

        var prompt: String
        if let templatePrompt = conv.templateSystemPrompt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !templatePrompt.isEmpty
        {
            if conv.templateInheritDefaultPrompt ?? true {
                prompt = baseDefault + "\n\n" + templatePrompt
            } else {
                prompt = templatePrompt
            }
        } else {
            prompt = baseDefault
        }

        let extraPrompt = additionalSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extraPrompt.isEmpty {
            prompt += "\n\n" + extraPrompt
        }

        if includeDynamicSystemInfo, !compactForOnDevice {
            let modelLabel = activeModelLabel(for: conversationID)
            let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
            var infoParts = ["Current date: \(day)"]
            if !modelLabel.isEmpty {
                infoParts.append("Active model: \(modelLabel)")
            }
            prompt += "\n\n" + infoParts.joined(separator: " · ")
        }

        if let dynamic = dynamicSystemContextProvider?(conv, compactForOnDevice),
           !dynamic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            prompt += "\n\n" + dynamic
        }

        let skillsActive = enabledToolGroupIDs.contains(AssistantToolGroupDescriptor.skillsGroupID)
            || configuration.toolGroups.isEmpty
        if skillsActive && conv.effectiveToolsEnabled {
            let skillFragment = skillStore.buildSystemPromptFragment(
                pinnedSkillIDs: conv.pinnedSkillIDs,
                compactForOnDevice: compactForOnDevice
            )
            if !skillFragment.isEmpty {
                prompt += "\n\n" + skillFragment
            }
        }

        if crossSessionMemoryEnabled, !compactForOnDevice {
            let recent = recentMemorySummaries(excluding: conversationID, active: conv)
            if !recent.isEmpty {
                prompt += "\n\n" + recent
            }
        }
        return prompt
    }

    private func recentMemorySummaries(excluding currentID: UUID, active: AssistantConversation) -> String {
        let candidates = conversations.filter { $0.id != currentID && !($0.summary ?? "").isEmpty }
        guard !candidates.isEmpty else { return "" }

        let items: [AssistantConversation]
        if let priority = crossSessionMemoryPriority {
            let prioritized = candidates.filter { priority($0, active) }
            let remaining = candidates.filter { !priority($0, active) }
            items = Array((prioritized + remaining).prefix(12))
        } else {
            items = Array(candidates.prefix(12))
        }

        let df = Self.memoryDateFormatter
        var lines = ["Recent conversation summaries (background context only):"]
        for (i, item) in items.enumerated() {
            lines.append("\(i + 1). [\(df.string(from: item.updatedAt))] \(item.title): \(item.summary ?? "")")
        }
        return lines.joined(separator: "\n")
    }

    private static func sorted(_ items: [AssistantConversation]) -> [AssistantConversation] {
        items.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.updatedAt > b.updatedAt
        }
    }

    private static func previewText(from messages: [AssistantChatMessage]) -> String {
        guard let last = messages.last(where: { ($0.role == .assistant || $0.role == .user) && !$0.trimmedText.isEmpty && !$0.isPlaceholderText }) else {
            return ""
        }
        let cleaned = last.trimmedText.replacingOccurrences(of: "\n", with: " ")
        return cleaned.count > 120 ? String(cleaned.prefix(120)) + "…" : cleaned
    }
}
