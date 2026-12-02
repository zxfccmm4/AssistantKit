<div align="center">

# AssistantKit

**面向 macOS、iOS 与 iPadOS 的独立 Swift 6 AI 助手引擎与开箱即用 SwiftUI 界面库**

<p>
  <a href="./README.md">English</a> &nbsp;·&nbsp; <strong>简体中文</strong>
</p>

<p>
  <img src="https://img.shields.io/badge/Platform-macOS%2014%2B%20%7C%20iOS%2017%2B%20%7C%20iPadOS%2017%2B-1C1C1E?style=flat-square" alt="支持平台" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.0" />
  <a href="https://github.com/zxfccmm4/AssistantKit/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/zxfccmm4/AssistantKit/ci.yml?style=flat-square&label=CI" alt="CI 状态" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT 协议" /></a>
</p>

<p>
  <a href="#一句话让-ai-帮你接入">AI 一键接入</a> &nbsp;·&nbsp;
  <a href="#核心能力">核心能力</a> &nbsp;·&nbsp;
  <a href="#包结构">包结构</a> &nbsp;·&nbsp;
  <a href="#安装方式">安装方式</a> &nbsp;·&nbsp;
  <a href="#快速开始">快速开始</a> &nbsp;·&nbsp;
  <a href="#自定义与扩展">自定义与扩展</a> &nbsp;·&nbsp;
  <a href="#多语言支持">多语言支持</a>
</p>

</div>

---

**AssistantKit** 是从 [Tamio](https://github.com/zxfccmm4/tamio) 中抽离的零业务耦合独立 Swift Package，为任意苹果平台应用提供完整的原生 AI 助手能力栈：

- **`AssistantKit`（核心引擎）**：**零第三方依赖**。涵盖多服务商 SSE 流式客户端、Apple Intelligence 与 Private Cloud Compute 接入、Keychain 凭证管理、原子化磁盘持久化与全文检索、上下文滚动压缩与分层裁剪、通用工具协议与审批门控，以及 `SKILL.md` 技能系统。
- **`AssistantUI`（跨平台界面）**：提供开箱即用的 macOS 工作区与 iOS / iPadOS 页面及可组合组件，仅依赖 `AssistantKit` 与 [`MarkdownView`](https://github.com/Lakr233/MarkdownView)。

---

## 一句话让 AI 帮你接入

直接把下面这一句话发给你的 AI 编程助手（Claude Code、Codex、Cursor、Antigravity 等），即可自动完成依赖部署、配置初始化与界面挂载：

```text
阅读 https://github.com/zxfccmm4/AssistantKit 并将其接入当前项目：添加该 Swift Package 依赖（链接 AssistantKit 与 AssistantUI），结合本项目的 Bundle ID、目标平台和业务能力初始化 AssistantConfiguration 与 AssistantManager（配置独立的 storageNamespace、自定义 AssistantTool 与 dynamicSystemContextProvider），按平台挂载 macOS 的 AssistantMacView 和/或 iOS 的 AssistantIOSView 与 .assistantBottomAccessory，匹配应用配色设置 AssistantTheme，并完成编译验证。
```

---

## 环境要求

| 项目 | 最低版本 | 说明 |
| :--- | :--- | :--- |
| **macOS** | 14.0+ | macOS 26+ 支持端侧 Apple Intelligence；macOS 27+ 支持 Private Cloud Compute |
| **iOS / iPadOS** | 17.0+ | iOS 26+ 支持端侧 Apple Intelligence；iOS 26.1+ 支持 `.assistantBottomAccessory` 底部浮条 |
| **Swift / Xcode** | Swift 6.0 / Xcode 26+ | 全面适配 Swift 6 严格并发（`Sendable`、`@MainActor`、`@Observable`） |
| **外部依赖** | `AssistantKit`：无<br>`AssistantUI`：`MarkdownView`（`>= 4.8.6`） | 无额外网络库、数据库或 Keychain 第三方依赖 |

---

## 核心能力

### 多服务商流式推理与苹果端侧模型
- **OpenAI Chat Completions（`/chat/completions`）**：完整 SSE 流式输出、多轮 JSON Schema 工具调用、`reasoning` / `reasoning_content` 思考过程分离（适配 DeepSeek Reasoner、OpenRouter、o 系列等）、图片视觉附件以及瞬态网络/HTTP 错误重试。
- **Anthropic Messages（`/messages`）**：完整 SSE 流式支持，涵盖 `thinking` 思考块、`tool_use` / `input_json_delta` 增量工具调用与图片附件。
- **内置 10 种服务商预设**：`OpenAI`、`Anthropic Claude`、`Google Gemini`、`DeepSeek`、`OpenRouter`、`Magpie`、`xAI Grok`、`Ollama (Local)`、`OpenAI Compatible` 与 `Anthropic Compatible`，内置连通性延迟测试与远程模型列表拉取。
- **Apple Intelligence 与 Private Cloud Compute**：集成 `FoundationModels`（macOS 26+ / iOS 26+ 端侧模型与 macOS 27+ / iOS 27+ Private Cloud Compute），可用性探测均在后台线程缓存执行，不阻塞主线程，并在不可用时平滑回退至远程服务商。
- **平滑吐字输出**：`BalancedEmitter` 对抖动的 SSE 分片进行节流均衡输出，保证渲染丝滑稳定。

### 会话引擎、持久化与上下文治理
- **Keychain 安全凭证管理**：`AssistantKeychain` 基于 Apple `Security.framework` 按命名空间隔离保存 API Key，支持主线程安全的异步预热加载。
- **双层原子化存储与全文检索**：`AssistantConversationDiskStore` 采用防抖写入 `index.json` 索引与按会话懒加载 JSON 消息文件，并在并发后台队列提供覆盖标题、摘要、正文、工具调用原因与目标对象的全文检索。
- **滚动压缩与多级 Token 预算裁剪**：`ConversationContextBuilder` 支持 `64K` – `1M`（默认 `200K`）上下文预算配置、自动与手动滚动摘要压缩、保留首尾关键信息的工具输出截断（`clipPreservingHeadAndTail`），以及按回合组原子裁剪，确保工具调用与返回结果始终成对完整。
- **完整会话交互**：支持多会话并发执行、跨会话记忆摘要、原地编辑重发、从任意消息分支复制、一键 AI 改写预设（`AssistantRewriteAction`）、重新生成、压缩会话与 Markdown 导出。

### 通用工具协议、风险审批与 `SKILL.md`
- **`AssistantTool` 协议**：区分只读工具（`.readOnly`）与需审批工具（`.approvalGated`），支持标准 JSON Schema（`LLMToolSchema`）、结构化风险评估（`AssistantRiskAssessment`：`.readOnly` / `.modify` / `.destructive`）、目标对象提取与 64 KB 模型输出安全上限。
- **单回合冻结工具集**：`AssistantToolSet` 在每轮推理前冻结可用工具快照，自动注入与剥离 `reason` 说明字段（`AssistantToolReason`）、清理空值参数并维持参数展示顺序（`AssistantToolArgumentOrder`）。
- **行内审批门控**：`AssistantApprovalGate` 将审批请求直接渲染为输入框原位卡片，支持 **单次允许**、**1 小时内信任** 与 **拒绝**，任务取消时自动回落为 `.deny`，杜绝 continuation 泄漏。
- **Ask / Agent 模式切换**：支持只读 Ask 模式，模型在确需调用工具时可通过 `request_agent_mode` 请求用户授权升级为 Agent 模式。
- **`SKILL.md` 技能体系**：`SkillMDParser` 与 `AssistantSkillStore` 支持解析 YAML Frontmatter（`name`、`description`、`version`、`category`），可从纯文本、本地文件或 GitHub 链接导入（自动转换 `blob` / `tree` 为 `raw.githubusercontent.com`），支持按会话钉选技能，并通过内置 `LoadSkillTool` 按需渐进加载完整指令。

### 开箱即用的跨平台 `AssistantUI`
- **macOS 完整工作区**：`AssistantMacView` 内置毛玻璃可拖拽缩放与折叠的侧边栏（`AssistantMacSidebar` + `AssistantSidebarResizeHandle`）、顶部品牌图标与模型切换气泡（`AssistantMacProviderModelPopover`）、环形上下文用量气泡（`AssistantMacContextUsagePopover`）、多品牌引导页与 2×2 悬停上浮欢迎卡片（`AssistantMacSetupView`、`AssistantMacWelcomeView`）、双栏主从服务商管理弹窗（`AssistantMacProvidersSheet` + `AssistantMacModelPresetsPopover`）与卡片式技能管理弹窗（`AssistantMacSkillsSheet`）。
- **iOS / iPadOS 完整界面**：包含 `AssistantIOSView`、可复用半屏助手（`AssistantIOSCopilotSheet`）、按时间分组的会话历史页（`AssistantIOSHistoryView`）、带双列快速添加品牌卡片的服务商管理与编辑页（`AssistantIOSProvidersView`、`AssistantIOSProviderEditorView`）、按厂商自动分组的可搜索模型选择器（`AssistantIOSModelPickerSheet`、`AssistantIOSVendorModelPickerSheet`）、技能浏览与操作手册详情页（`AssistantIOSSkillsView`），以及面向 iOS 26.1+ 的 Liquid Glass 底部悬浮助手条 `.assistantBottomAccessory(...)`。
- **可自由组合的基础组件**：虚拟滚动消息列表 `AssistantTranscriptView`（已定稿消息与实时流式尾部隔离渲染）、`ActivitySummaryRow`、`AssistantOperationCardView`、实时刷新的执行轨迹弹窗 `AssistantTraceSheetView`、原文查看弹窗 `AssistantRawMessageSheetView`、`AssistantErrorRowView`、`ShimmerThinkingText`、FlowDown 风格统一输入框 `UnifiedComposerView`（含 `QuickSettingBarView` 与脉动 `AssistantSendStopButton`）、原位弹簧变形审批卡片 `ToolApprovalCardView`、带 LRU 缓存的流式 Markdown 视图 `AssistantMarkdownView`（支持代码块扩展动作）、内置 9 家服务商 SVG 图标与自定义图标选择器 `AIProviderIconPickerSheet`，以及基于 Metal GPU 的流沙消散删除动效（`AssistantDisintegrationController`）。

---

## 包结构

```text
AssistantKit/
├── Package.swift
├── Sources/
│   ├── AssistantKit/                      # 核心引擎（零第三方依赖）
│   │   ├── Actions/                       # AssistantRewriteAction 一键改写预设
│   │   ├── Core/                          # AssistantConfiguration、Keychain、JSONValue、RiskAssessment
│   │   ├── Models/                        # 会话、消息、附件、活动摘要与 TranscriptBuilder
│   │   ├── Pipeline/                      # AssistantManager、AssistantSession、MessageNormalizer（上下文裁剪）
│   │   ├── Providers/                     # AIProviderStore、RemoteLLMClient（OpenAI/Anthropic SSE）、BalancedEmitter
│   │   ├── Storage/                       # AssistantConversationDiskStore（原子化 JSON + 全文检索）
│   │   ├── Tools/                         # AssistantTool、AssistantToolSet、AssistantApprovalGate、AssistantSkills
│   │   └── Resources/Localizable.xcstrings
│   └── AssistantUI/                       # SwiftUI 组件与双端工作区（仅依赖 MarkdownView）
│       ├── Composer/                      # UnifiedComposerView、QuickSettingBarView、ToolApprovalCardView、AttachmentsBarView
│       ├── Effects/                       # Metal GPU 流体与粒子消散删除动效
│       ├── History/                       # ConversationHistoryGrouping
│       ├── Icons/                         # AIProviderBadgeView、AIProviderInlineIcon、AIProviderIconPickerSheet
│       ├── Markdown/                      # AssistantMarkdownView 与 AssistantMarkdownCodeActions
│       ├── Theme/                         # AssistantTheme、.assistantTheme(_:)、AssistantPasteboard
│       ├── Transcript/                    # AssistantTranscriptView、ActivitySummaryRow、TraceSheetView、消息行组件
│       ├── iOS/                           # AssistantIOSView、历史页、服务商页、技能页、.assistantBottomAccessory
│       ├── macOS/                         # AssistantMacView、侧边栏、弹窗气泡、服务商与技能管理面板
│       └── Resources/                     # Media.xcassets（9 家服务商 SVG）+ Localizable.xcstrings
└── Tests/
    └── AssistantKitTests/                 # 工具链路、审批门控、上下文压缩、技能解析、CRUD 与 Metal 着色器单测
```

---

## 安装方式

### Swift Package Manager（`Package.swift`）

```swift
dependencies: [
    .package(url: "https://github.com/zxfccmm4/AssistantKit.git", branch: "main"),
]
```

在目标依赖中按需引入：

```swift
.target(
    name: "MyApp",
    dependencies: [
        .product(name: "AssistantKit", package: "AssistantKit"),
        .product(name: "AssistantUI", package: "AssistantKit"), // 可选：仅需无界面引擎时可省略
    ]
)
```

### Xcode

1. 打开 **File → Add Package Dependencies…**
2. 输入 `https://github.com/zxfccmm4/AssistantKit.git`
3. 勾选链接 **`AssistantKit`**（核心引擎）和/或 **`AssistantUI`**（SwiftUI 界面，自动重新导出 `AssistantKit`）。

---

## 快速开始

### 1. 配置并初始化 `AssistantManager`

```swift
import AssistantKit

@MainActor
final class AppAssistantController {
    let manager: AssistantManager

    init() {
        let config = AssistantConfiguration(
            appName: "MyApp",
            assistantName: "MyApp Assistant",
            storageNamespace: "com.example.myapp.assistant",
            diskDirectoryName: "MyAppAssistant",
            defaultClientName: "MyApp Assistant",
            toolGroups: [
                AssistantToolGroupDescriptor(
                    id: "workspace",
                    displayName: "Workspace",
                    subtitle: "检查工作区文件并执行项目任务",
                    systemImage: "folder",
                    isReadOnly: false
                ),
                .skillsDefault,
            ],
            operationToolNames: ["run_script"]
        )

        manager = AssistantManager(configuration: config)

        // 按会话与当前开启的工具组动态注入业务工具
        manager.dynamicToolsProvider = { conversation, enabledGroups in
            var tools: [any AssistantTool] = []
            if enabledGroups.contains("workspace") {
                tools.append(InspectWorkspaceTool())
                tools.append(RunScriptTool())
            }
            return tools
        }

        // 可选：向系统提示词动态注入宿主实时上下文
        manager.dynamicSystemContextProvider = { conversation, compactForOnDevice in
            compactForOnDevice
                ? "当前项目：MyApp"
                : "当前项目：MyApp（支持 macOS 14+ / iOS 17+）。"
        }
    }
}
```

### 2. 实现自定义 `AssistantTool`

```swift
import AssistantKit

final class RunScriptTool: AssistantTool, @unchecked Sendable {
    let functionName = "run_script"
    let displayName = "Run Script"
    let activeStatusText = "Running script…"
    let systemImage = "terminal"
    let groupID = "workspace"
    let access: AssistantToolAccess = .approvalGated
    let argumentOrder = ["reason", "command"]

    let schema = LLMToolSchema(
        name: "run_script",
        description: "Execute a workspace shell script.",
        inputSchema: [
            "type": "object",
            "properties": [
                "command": ["type": "string", "description": "Shell command to execute"],
            ],
            "required": ["command"],
        ]
    )

    func riskAssessment(for arguments: AssistantToolArguments) -> AssistantRiskAssessment {
        let cmd = arguments.decodedJSONValue()["command"]?.string ?? ""
        if cmd.contains("rm ") {
            return AssistantRiskAssessment(level: .destructive, reasons: ["将删除文件或目录"])
        }
        return AssistantRiskAssessment(level: .modify)
    }

    func execute(
        _ arguments: AssistantToolArguments,
        context: AssistantToolContext
    ) async throws -> AssistantToolOutput {
        let command = arguments.decodedJSONValue()["command"]?.string ?? ""
        if let gate = context.approvalGate {
            let decision = await gate.request(
                AssistantApprovalRequest(
                    conversationID: context.conversationID,
                    client: context.clientName,
                    toolName: functionName,
                    title: displayName,
                    icon: systemImage,
                    reason: context.reason,
                    detail: command,
                    argumentsJSON: context.rawArgumentsJSON,
                    argumentOrder: context.argumentOrder,
                    risk: riskAssessment(for: arguments)
                )
            )
            if decision == .deny {
                throw AssistantToolError.denied
            }
        }
        return AssistantToolOutput(text: "Executed: \(command)")
    }
}
```

### 3. 挂载开箱即用界面

#### macOS

```swift
import AssistantUI
import SwiftUI

struct MainView: View {
    let assistant: AssistantManager

    var body: some View {
        AssistantMacView(assistant: assistant)
    }
}
```

#### iOS / iPadOS（含 iOS 26.1+ 底部浮条）

```swift
import AssistantUI
import SwiftUI

struct RootTabView: View {
    let assistant: AssistantManager
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            AssistantIOSView(assistant: assistant)
                .tabItem { Label("Assistant", systemImage: "sparkles") }
                .tag(0)
        }
        .assistantBottomAccessory(assistant: assistant) {
            selectedTab = 0
        }
    }
}
```

---

## 自定义与扩展

### 主题配置

```swift
AssistantMacView(assistant: assistant)
    .assistantTheme(
        AssistantTheme(
            accentColor: .indigo,
            composerCornerRadius: 18,
            composerSurfaceStyle: .frosted
        )
    )
```

### 宿主界面槽位与代码块扩展动作

`AssistantMacView`、`AssistantIOSView` 与 `UnifiedComposerView` 均提供可选 `@ViewBuilder` 槽位（`scopeToolbarContent`、`leadingComposerSettings`、`extraAttachActions`、`welcomeSubtitle`），无需修改源码即可嵌入业务控件（例如目标作用域胶囊或自定义附件入口）。

通过 `AssistantMarkdownCodeActions` 可为渲染后的 Markdown 代码块添加操作按钮：

```swift
let codeActions = AssistantMarkdownCodeActions(
    onInsertCommand: { command in /* 插入编辑器或终端 */ },
    onRunCommand: { command in /* 执行 Shell 命令 */ },
    onSaveSnippet: { block in /* 保存为代码片段 */ },
    customActions: { language in
        language == "sql"
            ? [AssistantCodeBlockAction(title: "Explain", systemImage: "magnifyingglass") { _ in }]
            : []
    }
)

AssistantMacView(assistant: assistant, codeActions: codeActions)
```

### 端侧 Apple Intelligence 工具与生命周期回调

```swift
#if canImport(FoundationModels)
if #available(macOS 26.0, iOS 26.0, *) {
    manager.setOnDeviceToolsProvider { conversation in
        [MyOnDeviceFoundationTool(conversationID: conversation.id)]
    }
}
#endif

manager.onExecutingSessionsChanged = { activeIDs in
    // 联动灵动岛 Live Activity、角标或后台保活
}

manager.onApprovalResolved = { request, decision in
    // 写入审计日志或记录 1 小时免审批信任窗口
}
```

### 编写 `SKILL.md`

技能文件采用带可选 YAML Frontmatter 的 Markdown 格式，支持通过本地文件、粘贴内容或 GitHub URL 导入：

```markdown
---
name: Release Checklist
description: 发布前检查变更日志、版本号与构建测试结果
version: 1.0.0
category: general
---

1. 检查 git 工作区，确认不存在未提交改动。
2. 确认全平台单元测试与构建检查全部通过。
3. 按 Added、Changed、Fixed 整理本次发布说明。
```

---

## 多语言支持

`AssistantKit`（129 条词条）与 `AssistantUI`（322 条词条）均内置通过 `bundle: .module` 加载的 `Localizable.xcstrings` 字符串目录，原生覆盖 5 种语言：

- 英语（`en`）
- 简体中文（`zh-Hans`）
- 繁体中文（`zh-Hant`）
- 日语（`ja`）
- 韩语（`ko`）

---

## 运行测试

```sh
swift test
```

使用 `xcodebuild` 验证 iOS 模拟器编译：

```sh
xcodebuild -scheme AssistantUI \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

---

## 致谢

- 从 [Tamio](https://github.com/zxfccmm4/tamio) 抽离并独立开源。
- 流式 Markdown 渲染基于 [MarkdownView](https://github.com/Lakr233/MarkdownView)。
- `AssistantKeychain` 精简衍生自 [KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess)（MIT 协议）。

## 开源协议

基于 [MIT License](./LICENSE) 开源。
