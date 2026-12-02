<div align="center">

# AssistantKit

**Standalone Swift 6 AI Assistant Engine & Drop-In SwiftUI Workspace for macOS, iOS & iPadOS**

<p>
  <strong>English</strong> &nbsp;·&nbsp; <a href="./README.zh-CN.md">简体中文</a>
</p>

<p>
  <img src="https://img.shields.io/badge/Platform-macOS%2014%2B%20%7C%20iOS%2017%2B%20%7C%20iPadOS%2017%2B-1C1C1E?style=flat-square" alt="Platform" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.0" />
  <a href="https://github.com/zxfccmm4/AssistantKit/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/zxfccmm4/AssistantKit/ci.yml?style=flat-square&label=CI" alt="CI Status" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" /></a>
</p>

<p>
  <a href="#one-line-ai-setup">AI Setup</a> &nbsp;·&nbsp;
  <a href="#features">Features</a> &nbsp;·&nbsp;
  <a href="#package-structure">Structure</a> &nbsp;·&nbsp;
  <a href="#installation">Installation</a> &nbsp;·&nbsp;
  <a href="#quick-start">Quick Start</a> &nbsp;·&nbsp;
  <a href="#customization">Customization</a> &nbsp;·&nbsp;
  <a href="#localization">Localization</a>
</p>

</div>

---

**AssistantKit** is a zero-business-coupling Swift Package extracted from [Tamio](https://github.com/zxfccmm4/tamio) that gives any Apple-platform app a complete, production-ready AI assistant stack:

- **`AssistantKit`** — Zero third-party dependencies. Multi-provider SSE streaming, Apple Intelligence & Private Cloud Compute support, Keychain credential storage, atomic disk persistence with full-text search, rolling context compaction, protocol-driven tool calling with inline approval gating, and `SKILL.md` runbooks.
- **`AssistantUI`** — Cross-platform SwiftUI components and turnkey workspaces for macOS, iOS, and iPadOS, powered only by `AssistantKit` and [`MarkdownView`](https://github.com/Lakr233/MarkdownView).

---

## One-Line AI Setup

Paste this single sentence into your AI coding agent (Claude Code, Codex, Cursor, Antigravity, etc.) to install, configure, and wire `AssistantKit` into your app automatically:

```text
Read https://github.com/zxfccmm4/AssistantKit and integrate it into this project: add the Swift Package dependency (linking AssistantKit and AssistantUI), inspect my app's bundle ID, platforms, and features to configure AssistantConfiguration and AssistantManager with an isolated storageNamespace, custom AssistantTool implementations, and dynamicSystemContextProvider, then mount AssistantMacView on macOS and/or AssistantIOSView with .assistantBottomAccessory on iOS using matching AssistantTheme styling and verify the build passes.
```

---

## Requirements

| Requirement | Minimum | Notes |
| :--- | :--- | :--- |
| **macOS** | 14.0+ | On-device Apple Intelligence on macOS 26+; Private Cloud Compute on macOS 27+ |
| **iOS / iPadOS** | 17.0+ | On-device Apple Intelligence on iOS 26+; `.assistantBottomAccessory` on iOS 26.1+ |
| **Swift / Xcode** | Swift 6.0 / Xcode 26+ | Uses strict concurrency (`Sendable`, `@MainActor`, `@Observable`) |
| **Dependencies** | `AssistantKit`: None<br>`AssistantUI`: `MarkdownView` (`>= 4.8.6`) | No networking, keychain, or persistence third-party dependencies |

---

## Features

### Multi-Provider Streaming & On-Device Models
- **OpenAI Chat Completions (`/chat/completions`)**: Full SSE streaming, multi-round JSON Schema tool calls, `reasoning` / `reasoning_content` stream separation (o-series, DeepSeek Reasoner, OpenRouter), vision attachments, and resilient exponential retry on transient network/HTTP errors.
- **Anthropic Messages (`/messages`)**: Full SSE streaming with `thinking` blocks, `tool_use` / `input_json_delta` tool calls, and image attachments.
- **10 Built-In Provider Presets**: `OpenAI`, `Anthropic Claude`, `Google Gemini`, `DeepSeek`, `OpenRouter`, `Magpie`, `xAI Grok`, `Ollama (Local)`, `OpenAI Compatible`, and `Anthropic Compatible` — with connection latency testing and remote model discovery.
- **Apple Intelligence & Private Cloud Compute**: Integrates Apple's `FoundationModels` (`SystemLanguageModel` on macOS 26+ / iOS 26+ and `PrivateCloudComputeLanguageModel` on macOS 27+ / iOS 27+) with off-main-thread cached availability probes and graceful fallback to remote providers.
- **Smooth Streaming Output**: `BalancedEmitter` smooths bursty SSE token chunks for fluid, jitter-free UI updates.

### Conversation Engine, Storage & Context Management
- **Keychain-Backed Credentials**: `AssistantKeychain` (`Security.framework`) stores provider API keys under your configured `keychainService`, with non-blocking background preloading.
- **Two-Tier Disk Persistence & Search**: `AssistantConversationDiskStore` saves debounced `index.json` metadata plus lazy per-conversation JSON message files, with concurrent background full-text search across titles, summaries, messages, tool reasons, and targets.
- **Rolling Context Compaction & Multi-Tier Pruning**: `ConversationContextBuilder` supports configurable token budgets (presets `64K` – `1M`, default `200K`), rolling summaries, head/tail-preserving clipping (`clipPreservingHeadAndTail`) for long tool logs, and atomic turn-group pruning so tool-call / tool-result pairs are never orphaned.
- **Rich Session Operations**: Multi-session concurrent execution, cross-session memory summaries, in-place message editing, fork/duplicate from any turn, one-tap AI rewrite presets (`AssistantRewriteAction`), regenerate, compress, and Markdown export.

### Protocol-Driven Tools, Risk Approval & `SKILL.md`
- **`AssistantTool` Protocol**: Define read-only (`.readOnly`) or approval-gated (`.approvalGated`) tools with structured JSON Schema definitions (`LLMToolSchema`), `AssistantRiskAssessment` (`.readOnly`, `.modify`, `.destructive`), target extraction, and a 64 KB safety cap on model-visible output.
- **Frozen Per-Turn Tool Sets**: `AssistantToolSet` snapshots offered tools for a turn, automatically injects/strips the required `reason` parameter (`AssistantToolReason`), strips `null` values, and preserves parameter display order (`AssistantToolArgumentOrder`).
- **Inline Approval Gate**: `AssistantApprovalGate` suspends tool execution until the user chooses **Allow Once**, **Allow for 1 Hour**, or **Deny** directly inside the composer card, automatically resolving `.deny` on task cancellation.
- **Ask / Agent Modes**: Optional read-only Ask mode that lets the model call `request_agent_mode` to request switching to Agent mode with tools.
- **`SKILL.md` Runbooks**: `SkillMDParser` and `AssistantSkillStore` parse YAML frontmatter (`name`, `description`, `version`, `category`), import from raw Markdown, local files, or GitHub URLs (auto-resolving `github.com/blob` or `tree` links to `raw.githubusercontent.com`), support pinning skills per conversation, and enable progressive disclosure via `LoadSkillTool`.

### Drop-In Cross-Platform `AssistantUI`
- **Turnkey macOS Workspace**: `AssistantMacView` includes a frosted-glass resizable collapsible sidebar (`AssistantMacSidebar` + `AssistantSidebarResizeHandle`), top bar brand-rich provider/model switcher (`AssistantMacProviderModelPopover`), circular context usage meter (`AssistantMacContextUsagePopover`), onboarding hero & 2×2 hover-lift welcome cards (`AssistantMacSetupView`, `AssistantMacWelcomeView`), two-column master-detail provider manager (`AssistantMacProvidersSheet` + `AssistantMacModelPresetsPopover`), and card-based skills manager (`AssistantMacSkillsSheet`).
- **Turnkey iOS & iPadOS Views**: `AssistantIOSView`, half-sheet copilot (`AssistantIOSCopilotSheet`), grouped conversation history (`AssistantIOSHistoryView`), provider list with 2-column Quick Add gallery & editor (`AssistantIOSProvidersView`, `AssistantIOSProviderEditorView`), vendor-grouped searchable model pickers (`AssistantIOSModelPickerSheet`, `AssistantIOSVendorModelPickerSheet`), skills browser & runbook inspector (`AssistantIOSSkillsView`), and the iOS 26.1+ Liquid Glass floating tab bar accessory `.assistantBottomAccessory(...)`.
- **Composable Building Blocks**: `AssistantTranscriptView` (isolates settled history rows from the live streaming tail), `ActivitySummaryRow`, `AssistantOperationCardView`, live-updating `AssistantTraceSheetView`, `AssistantRawMessageSheetView`, `AssistantErrorRowView`, `ShimmerThinkingText`, FlowDown `UnifiedComposerView` with `QuickSettingBarView` & `AssistantSendStopButton`, in-place spring-morphed `ToolApprovalCardView`, `AssistantMarkdownView` (LRU-cached streaming Markdown + extensible code-block actions), `AIProviderBadgeView` & `AIProviderIconPickerSheet` (9 bundled SVG brand logos + 12 SF Symbols + 10 tints), and a Metal GPU particle-dust disintegration effect (`AssistantDisintegrationController`) on message/conversation deletion.

---

## Package Structure

```text
AssistantKit/
├── Package.swift
├── Sources/
│   ├── AssistantKit/                      # Core engine (zero third-party dependencies)
│   │   ├── Actions/                       # AssistantRewriteAction presets
│   │   ├── Core/                          # AssistantConfiguration, AssistantKeychain, AssistantJSONValue, AssistantRiskAssessment
│   │   ├── Models/                        # Conversation, Message, Attachment, ActivitySummary & TranscriptBuilder
│   │   ├── Pipeline/                      # AssistantManager, AssistantSession, MessageNormalizer (ContextBuilder)
│   │   ├── Providers/                     # AIProviderStore, RemoteLLMClient (OpenAI/Anthropic SSE), BalancedEmitter
│   │   ├── Storage/                       # AssistantConversationDiskStore (atomic JSON + full-text search)
│   │   ├── Tools/                         # AssistantTool, AssistantToolSet, AssistantApprovalGate, AssistantSkills
│   │   └── Resources/Localizable.xcstrings
│   └── AssistantUI/                       # SwiftUI components & workspaces (depends on MarkdownView)
│       ├── Composer/                      # UnifiedComposerView, QuickSettingBarView, ToolApprovalCardView, AttachmentsBarView
│       ├── Effects/                       # Metal GPU fluid + particle-dust disintegration effect
│       ├── History/                       # ConversationHistoryGrouping
│       ├── Icons/                         # AIProviderBadgeView, AIProviderInlineIcon, AIProviderIconPickerSheet
│       ├── Markdown/                      # AssistantMarkdownView & AssistantMarkdownCodeActions
│       ├── Theme/                         # AssistantTheme, .assistantTheme(_:), AssistantPasteboard
│       ├── Transcript/                    # AssistantTranscriptView, ActivitySummaryRow, TraceSheetView, MessageRows
│       ├── iOS/                           # AssistantIOSView, History, Providers, Skills, .assistantBottomAccessory
│       ├── macOS/                         # AssistantMacView, Sidebar, Popovers, ProvidersSheet, SkillsSheet
│       └── Resources/                     # Media.xcassets (9 provider SVGs) + Localizable.xcstrings
└── Tests/
    └── AssistantKitTests/                 # Unit tests for tools, approval gate, context pruning, skills, CRUD, Metal shaders
```

---

## Installation

### Swift Package Manager (`Package.swift`)

```swift
dependencies: [
    .package(url: "https://github.com/zxfccmm4/AssistantKit.git", branch: "main"),
]
```

Then add the products you need to your target:

```swift
.target(
    name: "MyApp",
    dependencies: [
        .product(name: "AssistantKit", package: "AssistantKit"),
        .product(name: "AssistantUI", package: "AssistantKit"), // Optional: omit for headless engine use
    ]
)
```

### Xcode

1. Open **File → Add Package Dependencies…**
2. Enter `https://github.com/zxfccmm4/AssistantKit.git`
3. Link **`AssistantKit`** (engine) and/or **`AssistantUI`** (SwiftUI views; re-exports `AssistantKit`).

---

## Quick Start

### 1. Configure and Initialize `AssistantManager`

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
                    subtitle: "Inspect files and run project tasks",
                    systemImage: "folder",
                    isReadOnly: false
                ),
                .skillsDefault,
            ],
            operationToolNames: ["run_script"]
        )

        manager = AssistantManager(configuration: config)

        // Inject tools dynamically per conversation and enabled tool groups
        manager.dynamicToolsProvider = { conversation, enabledGroups in
            var tools: [any AssistantTool] = []
            if enabledGroups.contains("workspace") {
                tools.append(InspectWorkspaceTool())
                tools.append(RunScriptTool())
            }
            return tools
        }

        // Optional: inject live domain context into the system prompt
        manager.dynamicSystemContextProvider = { conversation, compactForOnDevice in
            compactForOnDevice
                ? "Active project: MyApp"
                : "Active project: MyApp (macOS 14+ / iOS 17+)."
        }
    }
}
```

### 2. Implement a Custom `AssistantTool`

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
            return AssistantRiskAssessment(level: .destructive, reasons: ["Deletes files"])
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

### 3. Mount the Drop-In UI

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

#### iOS / iPadOS (with iOS 26.1+ Floating Tab Bar Accessory)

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

## Customization

### Environment Theming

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

### Host View Slots & Code-Block Actions

`AssistantMacView`, `AssistantIOSView`, and `UnifiedComposerView` expose optional `@ViewBuilder` slots (`scopeToolbarContent`, `leadingComposerSettings`, `extraAttachActions`, `welcomeSubtitle`) so you can embed domain-specific controls (such as a target selector pill or custom attachment picker) without forking the views.

Pass `AssistantMarkdownCodeActions` to add buttons directly on rendered Markdown code blocks:

```swift
let codeActions = AssistantMarkdownCodeActions(
    onInsertCommand: { command in /* insert into editor/terminal */ },
    onRunCommand: { command in /* execute shell snippet */ },
    onSaveSnippet: { block in /* save code block */ },
    customActions: { language in
        language == "sql"
            ? [AssistantCodeBlockAction(title: "Explain", systemImage: "magnifyingglass") { _ in }]
            : []
    }
)

AssistantMacView(assistant: assistant, codeActions: codeActions)
```

### On-Device Apple Intelligence Tools & Lifecycle Hooks

```swift
#if canImport(FoundationModels)
if #available(macOS 26.0, iOS 26.0, *) {
    manager.setOnDeviceToolsProvider { conversation in
        [MyOnDeviceFoundationTool(conversationID: conversation.id)]
    }
}
#endif

manager.onExecutingSessionsChanged = { activeIDs in
    // Update Live Activities, badges, or background execution grace periods
}

manager.onApprovalResolved = { request, decision in
    // Record audit logs or cache 1-hour trust decisions
}
```

### Authoring `SKILL.md` Files

Skills use Markdown with optional YAML frontmatter and can be imported from disk, pasted text, or a GitHub URL:

```markdown
---
name: Release Checklist
description: Verify changelog, version numbers, and build checks before tagging a release
version: 1.0.0
category: general
---

1. Check git status and confirm no uncommitted changes remain.
2. Verify unit tests pass across supported platforms.
3. Summarize release notes grouped by Added, Changed, and Fixed.
```

---

## Localization

Both `AssistantKit` (129 keys) and `AssistantUI` (322 keys) ship with `Localizable.xcstrings` catalogs loaded via `bundle: .module`, with complete translations for:

- English (`en`)
- Simplified Chinese (`zh-Hans`)
- Traditional Chinese (`zh-Hant`)
- Japanese (`ja`)
- Korean (`ko`)

---

## Testing

```sh
swift test
```

To verify iOS compilation via `xcodebuild`:

```sh
xcodebuild -scheme AssistantUI \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

---

## Acknowledgements

- Extracted from [Tamio](https://github.com/zxfccmm4/tamio).
- Rich streaming Markdown rendering powered by [MarkdownView](https://github.com/Lakr233/MarkdownView).
- `AssistantKeychain` is a trimmed-down derivative of [KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess) (MIT).

## License

Released under the [MIT License](./LICENSE).
