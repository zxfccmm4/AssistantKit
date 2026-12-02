# Changelog

All notable changes to AssistantKit are documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com) and follows [Semantic Versioning](https://semver.org).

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
