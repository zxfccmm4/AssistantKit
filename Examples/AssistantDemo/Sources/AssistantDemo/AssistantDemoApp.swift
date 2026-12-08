//
//  AssistantDemoApp.swift
//  AssistantDemo
//
//  Turnkey macOS Demo app for exercising every AssistantKit & AssistantUI
//  capability locally with zero API keys required (plus full support for real
//  OpenAI / Anthropic / Gemini / DeepSeek / Ollama / Apple Intelligence).
//

import AppKit
import AssistantKit
import AssistantUI
import SwiftUI

final class DemoAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }
}

@MainActor
@Observable
final class DemoCoordinator {
    let mockServer = MockLocalServer()
    let assistant: AssistantManager
    var surfaceStyle: AssistantComposerSurfaceStyle = .frosted
    var accentPreset: DemoAccentPreset = .indigo
    var bannerMessage: String?

    static let visionProviderID = "demo-local-vision"
    static let textOnlyProviderID = "demo-local-text-only"
    static let mcpServerID = UUID(uuidString: "D3000000-0000-0000-0000-000000000001")!

    enum DemoAccentPreset: String, CaseIterable, Identifiable {
        case indigo = "Indigo"
        case emerald = "Emerald"
        case orange = "Orange"

        var id: String { rawValue }

        var color: Color {
            switch self {
            case .indigo: AssistantTheme.defaultAccentColor
            case .emerald: Color(red: 0.14, green: 0.63, blue: 0.36)
            case .orange: Color(red: 0.90, green: 0.45, blue: 0.12)
            }
        }
    }

    var currentTheme: AssistantTheme {
        AssistantTheme(
            accentColor: accentPreset.color,
            composerCornerRadius: 18,
            composerSurfaceStyle: surfaceStyle
        )
    }

    init() {
        let port = (try? mockServer.start()) ?? 0

        let demoPrompts: [AssistantPromptPreset] = [
            AssistantPromptPreset(
                id: "demo-ime-multiline",
                title: "测试输入法、多行与回显",
                subtitle: "验证发送后清空、中文整句提交与 ⌘+回车 换行",
                systemImage: "keyboard",
                prompt: "第一行：测试中文完整句子提交\n第二行：确认发送后输入框已清空，且不会截断前两个字"
            ),
            AssistantPromptPreset(
                id: "demo-tool-approval",
                title: "测试内联工具审批卡片",
                subtitle: "先运行只读工具，再触发 Allow Once / 1h / Deny 审批",
                systemImage: "checkmark.shield",
                prompt: "请演示只读工具与带风险审批卡片的命令执行（触发审批）"
            ),
            AssistantPromptPreset(
                id: "demo-mcp-call",
                title: "测试本地 MCP 工具调用",
                subtitle: "通过零依赖 JSON-RPC 2.0 MCP 客户端查询服务器时间",
                systemImage: "puzzlepiece.extension",
                prompt: "请调用本地 MCP 工具查询当前服务器时间"
            ),
            AssistantPromptPreset(
                id: "demo-markdown-capture",
                title: "测试 Markdown 与长图导出",
                subtitle: "渲染表格/代码块，右键可测「复制为图片」与代码动作",
                systemImage: "photo.on.rectangle.angled",
                prompt: "请输出一段带表格和 Swift 代码块的示例回复，方便我测试复制为图片和代码块按钮"
            ),
        ]

        let demoSkill = AssistantSkill(
            id: "demo-checklist",
            name: "Demo Checklist",
            description: "Quick verification checklist for AssistantKit features",
            category: "general",
            instructions: "When asked to verify features, output a concise checklist covering IME input, Command+Return newline, ImageIO attachments, VisualInputHintBar, PDF import, Templates, MCP, and Copy as Image.",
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
                    displayName: "Demo Tools",
                    subtitle: "Built-in read-only & approval-gated demo tools",
                    systemImage: "wrench.and.screwdriver",
                    isReadOnly: false
                ),
                .skillsDefault,
                .mcpDefault,
            ],
            builtInSkills: [demoSkill],
            defaultWelcomePrompts: demoPrompts,
            operationToolNames: ["demo_run_command"],
            privacyFootnote: "Local mock server runs on 127.0.0.1:\(port) — zero API keys needed. You can also add real providers in Settings."
        )

        let manager = AssistantManager(configuration: config)
        self.assistant = manager

        // Wire host demo tools & dynamic system context
        manager.dynamicToolsProvider = { _, enabledGroups in
            guard enabledGroups.contains("demo") else { return [] }
            return [DemoInspectEnvTool(), DemoRunCommandTool()]
        }
        manager.dynamicSystemContextProvider = { _, compact in
            compact
                ? "Demo Mode (loopback)"
                : "Running inside AssistantKit standalone macOS Demo (loopback port \(port))."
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

        upsertDemoProvider(visionConfig, makeActive: false)
        upsertDemoProvider(textOnlyConfig, makeActive: false)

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

    func switchMockVision(enabled: Bool) {
        let targetID = enabled ? Self.visionProviderID : Self.textOnlyProviderID
        let model = enabled ? "demo-vision-pro" : "demo-reasoner-text"
        assistant.setActiveConversationProvider(.custom(providerId: targetID), modelOverride: model)
        showBanner(enabled ? "已切换到支持视觉的 Mock 模型" : "已切换到纯文本 Mock 模型（附带图片将显示视觉拦截提示条）")
    }

    func attachSampleEXIFImage() {
        guard let att = DemoFixtures.makeSampleHighResEXIFImageAttachment() else { return }
        assistant.draftAttachments.append(att)
        showBanner("已生成 2600×1600 带 GPS/EXIF 原图并经 ImageIO 标准化为 \(att.subtitle ?? "")")
    }

    func attachSamplePDFAsText() {
        guard let url = DemoFixtures.makeSamplePDFFileURL(),
              let att = AssistantAttachmentBuilder.buildPDFTextAttachment(from: url)
        else { return }
        assistant.draftAttachments.append(att)
        showBanner("已生成示例 2 页 PDF 并提取文本附件（也可拖拽 \(url.lastPathComponent) 测试双模式弹窗）")
    }

    func attachSamplePDFAsImages() {
        guard let url = DemoFixtures.makeSamplePDFFileURL() else { return }
        let atts = AssistantAttachmentBuilder.renderPDFPagesAsImageAttachments(from: url, maxPages: 4)
        assistant.draftAttachments.append(contentsOf: atts)
        showBanner("已将示例 PDF 逐页渲染为 \(atts.count) 张图片附件")
    }

    func revealSamplePDFInFinder() {
        guard let url = DemoFixtures.makeSamplePDFFileURL() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        showBanner("已在 Finder 定位示例 PDF，可直接拖入输入框测试导入弹窗")
    }

    func copyLargeSampleLogToClipboard() {
        let log = DemoFixtures.makeLargeSampleLog()
        AssistantPasteboard.copy(log)
        showBanner("已复制 \(log.count) 字符日志到剪贴板 — 点击输入框按 ⌘V 即可测试大文本自动转文件附件")
    }

    func showBanner(_ message: String) {
        bannerMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.0))
            if bannerMessage == message {
                bannerMessage = nil
            }
        }
    }
}

@main
struct AssistantDemoApp: App {
    @NSApplicationDelegateAdaptor(DemoAppDelegate.self) private var appDelegate
    @State private var coordinator = DemoCoordinator()

    var body: some Scene {
        WindowGroup("AssistantKit Demo") {
            DemoRootView(coordinator: coordinator)
                .frame(minWidth: 920, minHeight: 640)
        }
        .defaultSize(width: 1120, height: 760)
    }
}

private struct DemoRootView: View {
    @Bindable var coordinator: DemoCoordinator

    private var codeActions: AssistantMarkdownCodeActions {
        AssistantMarkdownCodeActions(
            onInsertCommand: { cmd in
                coordinator.assistant.draftText = cmd
                coordinator.showBanner("Insert Command 回调已将代码填入输入框")
            },
            onRunCommand: { cmd in
                let preview = cmd.components(separatedBy: .newlines).first ?? cmd
                coordinator.showBanner("Run Command 回调触发：\(preview)")
            },
            onSaveSnippet: { block in
                coordinator.showBanner("Save Snippet 回调触发（\(block.language ?? "text") · \(block.content.count) chars）")
            }
        )
    }

    var body: some View {
        AssistantMacView(
            assistant: coordinator.assistant,
            codeActions: codeActions,
            scopeToolbarContent: {
                demoToolsMenu
            },
            leadingComposerSettings: { EmptyView() },
            extraAttachActions: {
                Button {
                    coordinator.attachSampleEXIFImage()
                } label: {
                    Label("Attach Sample EXIF Photo", systemImage: "photo.badge.plus")
                }
                Button {
                    coordinator.attachSamplePDFAsText()
                } label: {
                    Label("Attach Sample PDF (Text)", systemImage: "doc.richtext")
                }
                Button {
                    coordinator.attachSamplePDFAsImages()
                } label: {
                    Label("Attach Sample PDF (Images)", systemImage: "rectangle.stack")
                }
            },
            welcomeSubtitle: {
                Text("内置本地 Mock SSE + MCP 服务（端口 \(coordinator.mockServer.port)），无需 API Key 即可体验全部功能")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        )
        .assistantTheme(coordinator.currentTheme)
        .overlay(alignment: .bottomTrailing) {
            if let banner = coordinator.bannerMessage {
                Text(banner)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(coordinator.currentTheme.accentSolid, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
                    .padding(16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: coordinator.bannerMessage)
    }

    private var demoToolsMenu: some View {
        Menu {
            Section("附件与视觉能力测试") {
                Button {
                    coordinator.attachSampleEXIFImage()
                } label: {
                    Label("生成并附加 2600px EXIF 大图", systemImage: "photo")
                }
                Button {
                    coordinator.revealSamplePDFInFinder()
                } label: {
                    Label("生成示例 PDF 并在 Finder 打开（拖入测试）", systemImage: "doc.richtext")
                }
                Button {
                    coordinator.copyLargeSampleLogToClipboard()
                } label: {
                    Label("复制 1500 字日志到剪贴板（测 ⌘V 转附件）", systemImage: "doc.on.clipboard")
                }
                Divider()
                Button {
                    coordinator.switchMockVision(enabled: true)
                } label: {
                    Label("切到视觉模型 (Demo Vision)", systemImage: "eye")
                }
                Button {
                    coordinator.switchMockVision(enabled: false)
                } label: {
                    Label("切到纯文本模型（测 VisualInputHintBar）", systemImage: "eye.slash")
                }
            }

            Section("发送键与工作流") {
                Button {
                    let next: AssistantComposerSendBehavior = coordinator.assistant.composerSendBehavior == .returnToSend
                        ? .commandReturnToSend
                        : .returnToSend
                    coordinator.assistant.composerSendBehavior = next
                    coordinator.showBanner("发送快捷键已切换为：\(next.localizedTitle)")
                } label: {
                    Label(
                        "切换发送键（当前：\(coordinator.assistant.composerSendBehavior.localizedTitle)）",
                        systemImage: "return"
                    )
                }
                Button {
                    coordinator.assistant.activeSession.send("请演示只读工具与带风险审批卡片的命令执行（触发审批）")
                } label: {
                    Label("一键触发工具审批卡片", systemImage: "checkmark.shield")
                }
                Button {
                    coordinator.assistant.activeSession.send("请调用本地 MCP 工具查询当前服务器时间")
                } label: {
                    Label("一键触发本地 MCP 工具", systemImage: "puzzlepiece.extension")
                }
            }

            Section("主题预览") {
                Button {
                    coordinator.surfaceStyle = coordinator.surfaceStyle == .frosted ? .standard : .frosted
                } label: {
                    Label(
                        coordinator.surfaceStyle == .frosted ? "切到 Standard 卡片质感" : "切到 Frosted 毛玻璃质感",
                        systemImage: "square.on.square"
                    )
                }
                ForEach(DemoCoordinator.DemoAccentPreset.allCases) { preset in
                    Button {
                        coordinator.accentPreset = preset
                    } label: {
                        Label(
                            preset.rawValue,
                            systemImage: coordinator.accentPreset == preset ? "checkmark" : "paintpalette"
                        )
                    }
                }
            }

            Divider()

            Button(role: .destructive) {
                coordinator.assistant.eraseAllConversations()
                coordinator.showBanner("已重置所有 Demo 会话")
            } label: {
                Label("清空全部 Demo 会话", systemImage: "trash")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "flask")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(coordinator.currentTheme.accentColor)
                Text("Demo 实验室")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(coordinator.currentTheme.accentFill, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}
