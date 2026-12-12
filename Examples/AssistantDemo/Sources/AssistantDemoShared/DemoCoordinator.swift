//
//  DemoCoordinator.swift
//  AssistantDemoShared
//
//  Shared Demo coordinator powering both the macOS (`AssistantDemo`) and
//  iOS / iPadOS (`AssistantDemoIOS`) demo apps with an in-process loopback
//  Mock OpenAI SSE + MCP server, one-click fixtures, and theme controls.
//

#if os(macOS)
import AppKit
#endif
import AssistantKit
import AssistantUI
import Foundation
import SwiftUI

@MainActor
@Observable
public final class DemoCoordinator {
    public let mockServer = MockLocalServer()
    public let assistant: AssistantManager
    public var surfaceStyle: AssistantComposerSurfaceStyle = .frosted
    public var accentPreset: DemoAccentPreset = .indigo
    public var bannerMessage: String?

    public static let visionProviderID = "demo-local-vision"
    public static let textOnlyProviderID = "demo-local-text-only"
    public static let customBackendProviderID = "demo-custom-backend"
    public static let mcpServerID = UUID(uuidString: "D3000000-0000-0000-0000-000000000001")!
    private let localBackend = DemoCustomLocalBackend()
    @ObservationIgnored private var cachedCodeActions: AssistantMarkdownCodeActions?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?

    public enum DemoAccentPreset: String, CaseIterable, Identifiable, Sendable {
        case indigo = "Indigo"
        case emerald = "Emerald"
        case orange = "Orange"

        public var id: String { rawValue }

        public var localizedTitle: String {
            switch self {
            case .indigo: String(localized: "Indigo", bundle: .module)
            case .emerald: String(localized: "Emerald", bundle: .module)
            case .orange: String(localized: "Orange", bundle: .module)
            }
        }

        public var color: Color {
            switch self {
            case .indigo: AssistantTheme.defaultAccentColor
            case .emerald: Color(red: 0.14, green: 0.63, blue: 0.36)
            case .orange: Color(red: 0.90, green: 0.45, blue: 0.12)
            }
        }
    }

    public var currentTheme: AssistantTheme {
        AssistantTheme(
            accentColor: accentPreset.color,
            composerCornerRadius: 18,
            composerSurfaceStyle: surfaceStyle
        )
    }

    public var serverPort: UInt16 {
        mockServer.port
    }

    public var welcomeSubtitleText: String {
        String(
            localized: "Built-in local Mock SSE + MCP server (port \(Int(mockServer.port))) — try every feature with zero API keys",
            bundle: .module
        )
    }

    public var codeActions: AssistantMarkdownCodeActions {
        if let cachedCodeActions {
            return cachedCodeActions
        }
        let actions = AssistantMarkdownCodeActions(
            onInsertCommand: { [weak self] cmd in
                self?.assistant.draftText = cmd
                self?.showBanner(String(localized: "Insert Command callback placed code into the composer", bundle: .module))
            },
            onRunCommand: { [weak self] cmd in
                let preview = cmd.components(separatedBy: .newlines).first ?? cmd
                self?.showBanner(String(localized: "Run Command callback triggered: \(preview)", bundle: .module))
            },
            onSaveSnippet: { [weak self] block in
                let lang = block.language ?? "text"
                self?.showBanner(String(localized: "Save Snippet callback triggered (\(lang) · \(block.content.count) chars)", bundle: .module))
            }
        )
        cachedCodeActions = actions
        return actions
    }

    public init() {
        let port = (try? mockServer.start()) ?? 0

        let demoPrompts: [AssistantPromptPreset] = [
            AssistantPromptPreset(
                id: "demo-ime-multiline",
                title: String(localized: "Test IME, Multiline & Echo", bundle: .module),
                subtitle: String(localized: "Verify composer clear-after-send, CJK sentence commit, and ⌘+Return newline", bundle: .module),
                systemImage: "keyboard",
                prompt: String(localized: "Line 1: Test full sentence input submission\nLine 2: Confirm the input clears after sending without truncating leading characters", bundle: .module)
            ),
            AssistantPromptPreset(
                id: "demo-tool-approval",
                title: String(localized: "Test Inline Tool Approval Card", bundle: .module),
                subtitle: String(localized: "Run a read-only tool first, then trigger Allow Once / 1h / Deny approval", bundle: .module),
                systemImage: "checkmark.shield",
                prompt: String(localized: "Please demonstrate a read-only tool followed by an approval-gated command (trigger approval)", bundle: .module)
            ),
            AssistantPromptPreset(
                id: "demo-mcp-call",
                title: String(localized: "Test Local MCP Tool Call", bundle: .module),
                subtitle: String(localized: "Query server time via the zero-dependency JSON-RPC 2.0 MCP client", bundle: .module),
                systemImage: "puzzlepiece.extension",
                prompt: String(localized: "Please call the local MCP tool to check the current server time", bundle: .module)
            ),
            AssistantPromptPreset(
                id: "demo-markdown-capture",
                title: String(localized: "Test Markdown & Image Export", bundle: .module),
                subtitle: String(localized: "Render tables & code blocks, then test Copy as Image and code actions", bundle: .module),
                systemImage: "photo.on.rectangle.angled",
                prompt: String(localized: "Please output a sample reply with a Markdown table and a Swift code block so I can test Copy as Image and code block actions", bundle: .module)
            ),
        ]

        let demoSkill = AssistantSkill(
            id: "demo-checklist",
            name: String(localized: "Demo Checklist", bundle: .module),
            description: String(localized: "Quick verification checklist for AssistantKit features", bundle: .module),
            category: "general",
            instructions: "When asked to verify features, output a concise checklist covering IME input, ImageIO attachments, VisualInputHintBar, PDF import, Templates, MCP, and Copy as Image.",
            isBuiltIn: true
        )

        let config = AssistantConfiguration(
            appName: "AssistantDemo",
            assistantName: "AssistantKit Demo",
            storageNamespace: "com.assistantkit.demo.v1",
            diskDirectoryName: "AssistantKitDemo",
            defaultClientName: "AssistantKit Demo",
            toolGroups: [
                AssistantToolGroupDescriptor(
                    id: "demo",
                    displayName: String(localized: "Demo Tools", bundle: .module),
                    subtitle: String(localized: "Built-in read-only & approval-gated demo tools", bundle: .module),
                    systemImage: "wrench.and.screwdriver",
                    isReadOnly: false
                ),
                .skillsDefault,
                .mcpDefault,
            ],
            builtInSkills: [demoSkill],
            defaultWelcomePrompts: demoPrompts,
            operationToolNames: ["demo_run_command"],
            privacyFootnote: String(localized: "Local mock server runs on 127.0.0.1:\(Int(port)) — zero API keys needed. You can also add real providers in Settings.", bundle: .module)
        )

        let manager = AssistantManager(configuration: config)
        self.assistant = manager
        manager.registerBackend(localBackend)

        // Wire host demo tools & dynamic system context
        manager.dynamicToolsProvider = { _, enabledGroups in
            guard enabledGroups.contains("demo") else { return [] }
            return [DemoInspectEnvTool(), DemoRunCommandTool()]
        }
        manager.dynamicSystemContextProvider = { _, compact in
            #if os(macOS)
            let target = "macOS"
            #else
            let target = "iOS"
            #endif
            return compact
                ? "Demo Mode (loopback)"
                : "Running inside AssistantKit standalone \(target) Demo (loopback port \(port))."
        }

        configureMockProvidersAndMCP()
    }

    private func configureMockProvidersAndMCP() {
        let visionConfig = AIProviderConfig(
            id: Self.visionProviderID,
            name: "Demo Vision (Mock)",
            kind: .ollama,
            baseURL: mockServer.baseURLString,
            appendV1Suffix: false,
            model: "demo-vision-pro",
            availableModels: ["demo-vision-pro", "demo-reasoner-text"],
            customIcon: AIProviderCustomIcon(kind: .symbol, value: "sparkles", tintName: "indigo"),
            capabilitiesOverride: [.visual, .tools, .reasoning],
            isEnabled: true
        )
        let textOnlyConfig = AIProviderConfig(
            id: Self.textOnlyProviderID,
            name: "Demo Text-Only (No Vision)",
            kind: .ollama,
            baseURL: mockServer.baseURLString,
            appendV1Suffix: false,
            model: "demo-reasoner-text",
            availableModels: ["demo-reasoner-text"],
            customIcon: AIProviderCustomIcon(kind: .symbol, value: "eye.slash", tintName: "orange"),
            capabilitiesOverride: [.tools, .reasoning],
            isEnabled: true
        )

        let customBackendConfig = AIProviderConfig(
            id: Self.customBackendProviderID,
            name: "Demo Custom Backend (Local)",
            kind: .ollama,
            baseURL: "http://127.0.0.1/local",
            appendV1Suffix: false,
            model: "demo-local-backend",
            availableModels: ["demo-local-backend"],
            customIcon: AIProviderCustomIcon(kind: .symbol, value: "cpu", tintName: "teal"),
            customBackendID: localBackend.id,
            isEnabled: true
        )

        upsertDemoProvider(visionConfig, makeActive: false)
        upsertDemoProvider(textOnlyConfig, makeActive: false)
        upsertDemoProvider(customBackendConfig, makeActive: false)

        // Default to the local vision mock provider so chat works immediately out of the box.
        if case .appleIntelligence = assistant.providerStore.activeSelection {
            assistant.providerStore.selectActive(.custom(providerId: Self.visionProviderID))
        }

        // Register & refresh local mock MCP server
        let mcpConfig = AssistantMCPServerConfig(
            id: Self.mcpServerID,
            name: "Demo MCP",
            endpointURL: mockServer.mcpEndpointString,
            transport: .streamableHTTP,
            isEnabled: true,
            requireApproval: true
        )
        assistant.mcpService.upsert(mcpConfig)
        Task {
            await assistant.mcpService.refreshTools(for: Self.mcpServerID)
        }
    }

    private func upsertDemoProvider(_ config: AIProviderConfig, makeActive: Bool) {
        if assistant.providerStore.provider(id: config.id) != nil {
            try? assistant.providerStore.updateProvider(config, apiKey: nil)
        } else {
            try? assistant.providerStore.addProvider(config, apiKey: nil, makeActive: makeActive)
        }
    }

    public func switchMockVision(enabled: Bool) {
        let targetID = enabled ? Self.visionProviderID : Self.textOnlyProviderID
        let model = enabled ? "demo-vision-pro" : "demo-reasoner-text"
        assistant.setActiveConversationProvider(.custom(providerId: targetID), modelOverride: model)
        AssistantHaptics.play(.selection, strength: assistant.hapticStrength)
        showBanner(
            enabled
                ? String(localized: "Switched to vision-capable Mock model", bundle: .module)
                : String(localized: "Switched to text-only Mock model (attaching an image will show the visual guard banner)", bundle: .module)
        )
    }

    public func attachSampleEXIFImage() {
        Task { @MainActor [weak self] in
            let attachment = await Task.detached(priority: .userInitiated) {
                DemoFixtures.makeSampleHighResEXIFImageAttachment()
            }.value
            guard let self, let att = attachment else { return }
            self.assistant.draftAttachments.append(att)
            AssistantHaptics.play(.lightTap, strength: self.assistant.hapticStrength)
            let details = att.subtitle ?? ""
            self.showBanner(String(localized: "Generated 2600×1600 GPS/EXIF photo and normalized via ImageIO to \(details)", bundle: .module))
        }
    }

    public func attachSamplePDFAsText() {
        guard let url = DemoFixtures.makeSamplePDFFileURL() else { return }
        Task { @MainActor [weak self] in
            let attachment = await Task.detached(priority: .userInitiated) {
                AssistantAttachmentBuilder.buildPDFTextAttachment(from: url)
            }.value
            guard let self, let att = attachment else { return }
            self.assistant.draftAttachments.append(att)
            AssistantHaptics.play(.lightTap, strength: self.assistant.hapticStrength)
            self.showBanner(String(localized: "Generated 2-page sample PDF and extracted text attachment (you can also drag \(url.lastPathComponent) to test the import dialog)", bundle: .module))
        }
    }

    public func attachSamplePDFAsImages() {
        guard let url = DemoFixtures.makeSamplePDFFileURL() else { return }
        Task { @MainActor [weak self] in
            let atts = await Task.detached(priority: .userInitiated) {
                AssistantAttachmentBuilder.renderPDFPagesAsImageAttachments(from: url, maxPages: 4)
            }.value
            guard let self else { return }
            self.assistant.draftAttachments.append(contentsOf: atts)
            AssistantHaptics.play(.lightTap, strength: self.assistant.hapticStrength)
            self.showBanner(String(localized: "Rendered sample PDF pages into \(atts.count) image attachments", bundle: .module))
        }
    }

    #if os(macOS)
    public func revealSamplePDFInFinder() {
        guard let url = DemoFixtures.makeSamplePDFFileURL() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        showBanner(String(localized: "Revealed sample PDF in Finder — drag it into the composer to test the import dialog", bundle: .module))
    }
    #endif

    public func copyLargeSampleLogToClipboard() {
        let log = DemoFixtures.makeLargeSampleLog()
        AssistantPasteboard.copy(log)
        AssistantHaptics.play(.success, strength: assistant.hapticStrength)
        #if os(macOS)
        showBanner(String(localized: "Copied \(log.count)-character log to clipboard — press ⌘V in the composer to test auto file attachment", bundle: .module))
        #else
        showBanner(String(localized: "Copied \(log.count)-character log to clipboard — paste in the composer to test auto file attachment", bundle: .module))
        #endif
    }

    public func triggerApprovalWorkflow() {
        assistant.activeSession.send(
            String(localized: "Please demonstrate a read-only tool followed by an approval-gated command (trigger approval)", bundle: .module)
        )
        AssistantHaptics.play(.impact, strength: assistant.hapticStrength)
    }

    public func triggerMCPWorkflow() {
        assistant.activeSession.send(
            String(localized: "Please call the local MCP tool to check the current server time", bundle: .module)
        )
        AssistantHaptics.play(.impact, strength: assistant.hapticStrength)
    }

    public func toggleSurfaceStyle() {
        surfaceStyle = surfaceStyle == .frosted ? .standard : .frosted
        AssistantHaptics.play(.selection, strength: assistant.hapticStrength)
    }

    public func eraseAllConversations() {
        assistant.eraseAllConversations()
        AssistantHaptics.play(.warning, strength: assistant.hapticStrength)
        showBanner(String(localized: "Reset all Demo conversations", bundle: .module))
    }

    public func showBanner(_ message: String) {
        bannerTask?.cancel()
        bannerMessage = message
        bannerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled else { return }
            if self?.bannerMessage == message {
                self?.bannerMessage = nil
            }
        }
    }
}
