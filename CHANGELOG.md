# Changelog

All notable changes to AssistantKit are documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com) and follows [Semantic Versioning](https://semver.org).

## 0.2.0 - 2026-12-08

### Features
- **Native macOS `NSTextView` composer (`MacComposerTextView`)**: Replace SwiftUI `TextField` on macOS with a dedicated AppKit multiline editor supporting IME-safe Return handling, configurable send shortcut modes (`Return to Send` vs `⌘ + Return to Send`), `⌘/⇧/⌥/⌃ + Return` newline insertion at the cursor, clipboard image/file pasting, automatic conversion of large pasted text into `.textFile` attachments, and "Paste as Attachment" / "Paste as Plain Text" context menu items.
- **ImageIO attachment normalization & privacy scrubbing (`AssistantImageProcessor`)**: Decode images directly to a bounded `2048px` bitmap via ImageIO thumbnails, bake EXIF orientation, strip GPS and sensitive EXIF metadata, preserve PNG only when real translucent pixels are present (JPEG `0.8` otherwise), and generate `480px` `previewImageData` thumbnails for attachment strips.
- **PDF import, iOS `PhotosPicker`, and per-conversation draft attachments**: Support importing PDFs as extracted text or rendered page images (`PDFKit`), add native iOS photo library selection, and persist unsent `draftAttachments` per conversation across switches.
- **Model capabilities & visual input guard (`AssistantModelCapabilities`)**: Infer `.visual`, `.tools`, and `.reasoning` capabilities per model (with optional per-provider overrides), display an inline non-vision warning bar blocking accidental image sends in `UnifiedComposerView`, and emit a visible notice when image attachments reach a non-vision model.
- **Long-reasoning streaming & Prompt Caching controls**: Raise default streaming request timeout to 15 minutes (`900s`, configurable via `AssistantConfiguration.streamingRequestTimeout`), add optional `temperature` and `maxOutputTokens` provider parameters, and add `additionalSystemPrompt` and `includeDynamicSystemInfo` toggles in preferences.
- **Chat templates (`AssistantChatTemplate` & `AssistantChatTemplateStore`)**: Ship built-in Code Reviewer, Technical Writer, and Translator templates with one-tap template creation from the New Conversation menu on macOS and iOS.
- **Zero-dependency MCP client (`AssistantMCP`)**: Connect external Model Context Protocol servers over Streamable HTTP / SSE (JSON-RPC 2.0 `initialize`, `tools/list`, `tools/call`) and bridge discovered tools directly into `AssistantToolSet` and `AssistantApprovalGate`, with a management card in macOS preferences.
- **Conversation & reply image export (`AssistantConversationCapture`)**: Render single replies or full conversations to crisp PNG snapshots via SwiftUI `ImageRenderer` for **Copy as Image** and macOS **Save Image…**.
- **Desktop shortcuts & opt-in native voice dictation**: Add macOS shortcuts (`⌘N` new chat, `⌘K` focus search, `⌘.` stop generating, `⌘⇧C` copy latest reply) and opt-in native `Speech` dictation (`AssistantConfiguration.enableVoiceInput`).
- **Standalone macOS Demo app (`Examples/AssistantDemo`)**: Add a self-contained SwiftPM Demo with a built-in loopback mock OpenAI SSE & MCP server and one-click fixture generators for exercising every feature without API keys.
- **Updated 5-language localization**: Expanded `AssistantKit` (148 keys) and `AssistantUI` (373 keys) catalogs across `en`, `zh-Hans`, `zh-Hant`, `ja`, and `ko`.

### Fixes
- **macOS Private Cloud Compute entitlement detection**: Detect `com.apple.developer.private-cloud-compute` via `SecTaskCopyValueForEntitlement` and `Contents/embedded.provisionprofile` on macOS.
- **Composer text lingering after send**: Remove `@ObservationIgnored` from `AssistantManager.draftBuffer`, flush drafts when switching or sending on both macOS and iOS, and explicitly clear `NSTextView` content and IME state on send.
- **Premature partial submission during CJK IME composition**: Respect `hasMarkedText()` and `interpretKeyEvents` on Return, and commit active marked text before mouse-triggered Send so full composed sentences are never truncated.
- **`Command + Return` newline insertion**: Intercept `⌘ + Return` / `⌘ + KeypadEnter` in `performKeyEquivalent` and insert a newline at the caret position.

## 0.1.0 - 2026-12-02

### Features
- **Standalone `AssistantKit` core engine (zero third-party dependencies)**: Multi-provider OpenAI (`/chat/completions`) and Anthropic (`/messages`) SSE streaming with `BalancedEmitter`, Apple Intelligence (`SystemLanguageModel`) and Private Cloud Compute (`PrivateCloudComputeLanguageModel`) support with cached off-main-thread probes, 10 built-in provider presets (OpenAI, Anthropic Claude, Google Gemini, DeepSeek, OpenRouter, Magpie, xAI Grok, Ollama, OpenAI Compatible, Anthropic Compatible), Keychain credential storage, atomic two-tier disk persistence with background full-text search, rolling context compaction and multi-tier pruning (64K–1M budgets), protocol-driven `AssistantTool` calling with inline `AssistantApprovalGate`, Ask/Agent mode switching, and `SKILL.md` runbook import & execution.
- **Complete native macOS & iOS / iPadOS `AssistantUI`**:
  - Self-contained Light/Dark `AssistantTheme` tokens, frosted/solid card chrome, arrival motion modifiers, 9 bundled SVG provider brand logos, and customizable `AIProviderIconPickerSheet`.
  - Streaming `AssistantMarkdownView` (160-entry LRU cache, async parsing, fade-in, extensible code-block actions), virtualized `AssistantTranscriptView` isolating settled rows from the live streaming tail, collapsible timeline `ActivitySummaryRow`, `AssistantOperationCardView`, live `AssistantTraceSheetView`, `AssistantRawMessageSheetView`, inspectable `AssistantErrorRowView`, and GPU Metal particle-dust disintegration FX (`AssistantDisintegrationController`).
  - FlowDown-style `UnifiedComposerView` with iOS 26+ Liquid Glass & macOS focus halo/drag-and-drop, `QuickSettingBarView`, pulsing `AssistantSendStopButton`, and in-place spring-morphed `ToolApprovalCardView`.
  - Turnkey macOS workspace (`AssistantMacView`, frosted resizable `AssistantMacSidebar`, searchable `AssistantMacProviderModelPopover`, circular `AssistantMacContextUsagePopover`, 2-column master-detail `AssistantMacProvidersSheet`, and card-based `AssistantMacSkillsSheet`).
  - Turnkey iOS & iPadOS views (`AssistantIOSView`, `AssistantIOSCopilotSheet`, `AssistantIOSHistoryView`, `AssistantIOSProvidersView` with Quick Add brand gallery and vendor-grouped searchable model pickers, `AssistantIOSSkillsView`, and iOS 26.1+ Liquid Glass `.assistantBottomAccessory(...)`).
- **Optional API key input for Magpie & local providers**: Always show the API Key field (with show/hide toggle) for Magpie and Ollama while keeping it optional and falling back cleanly when left blank.
- **5-language localization**: Complete `Localizable.xcstrings` catalogs for `AssistantKit` (129 keys) and `AssistantUI` (322 keys) covering `en`, `zh-Hans`, `zh-Hant`, `ja`, and `ko`.

### Documentation
- Add bilingual `README.md` and `README.zh-CN.md` with quick start examples, customization guides, and a copy-ready One-Line AI Setup prompt.
- Add GitHub Actions CI covering macOS `swift test` and iOS Simulator `xcodebuild`.
