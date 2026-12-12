# AssistantKit AGENTS.md

本文件补充全局 `AGENTS.md`，约束本仓库（`AssistantKit`）的开发、验证与发布流程。

---

## 项目速览

- 类型：Swift 6 Swift Package（`AssistantKit` 零依赖引擎 + `AssistantUI` 跨平台界面）+ 独立跨平台示例工程（`Examples/AssistantDemo`）
- 平台：macOS 14+ / iOS 17+ / iPadOS 17+（Swift 6 严格并发）
- 关键目录：
  - `Sources/AssistantKit/` — 核心引擎（**必须保持零第三方依赖**）
  - `Sources/AssistantUI/` — macOS / iOS / iPadOS SwiftUI 组件（仅依赖 `AssistantKit` 与 `MarkdownView`）
  - `Tests/AssistantKitTests/` — macOS 单元测试 + iOS 模拟器界面测试
  - `Examples/AssistantDemo/` — macOS / iOS / iPadOS Demo（`Package.swift` + `project.yml` + `AssistantDemo.xcodeproj`）

---

## 常用命令

| 目的 | 命令 |
| --- | --- |
| macOS 单元测试 | `swift test` |
| iOS Simulator 编译检查 | `xcodebuild -scheme AssistantUI -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build` |
| iOS 模拟器焦点测试 | `xcodebuild test -scheme AssistantKit-Package -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:AssistantKitTests/IOSComposerFocusTests` |
| 编译 Demo（SwiftPM macOS） | `swift build --package-path Examples/AssistantDemo` |
| 编译 Demo（Xcode iOS） | `xcodebuild -project Examples/AssistantDemo/AssistantDemo.xcodeproj -scheme AssistantDemoIOS -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build` |
| 编译 Demo（Xcode macOS） | `xcodebuild -project Examples/AssistantDemo/AssistantDemo.xcodeproj -scheme AssistantDemoMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` |
| 重新生成 Demo Xcode 工程 | `cd Examples/AssistantDemo && xcodegen generate` |

> 环境提示：若系统默认 `xcode-select` 指向 CommandLineTools（缺少 `actool` / `xcstringstool`），命令前加 `DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"`（或本机对应 Xcode 路径）。打开 `Examples/AssistantDemo/AssistantDemo.xcodeproj` 前，需先关闭在另一个 Xcode 窗口打开的根目录 `Package.swift`。

---

## 开发与本地化约定

- 严格遵守 MIT clean-room 实现；`AssistantKit` 不引入任何第三方依赖。
- 新增用户可见文案时，同步补齐对应 `Localizable.xcstrings` 的 5 种语言：`en`、`zh-Hans`、`zh-Hant`、`ja`、`ko`。
- 修改 `Examples/AssistantDemo/project.yml` 后必须运行 `xcodegen generate` 同步更新 `AssistantDemo.xcodeproj`；不要为 `AssistantDemoShared` 引入中间静态库 target（会导致 SwiftPM 传递 C 模块 `cmark_gfm` 找不到 modulemap）。
- 提交遵循 `<type>(<scope>): <subject>`，按功能边界拆分原子提交；不提交 `.DS_Store`、`xcuserdata`、`Package.resolved`、`.build` 与密钥。

---

## 发布流程（每次功能/修复推送必做）

每次向 `origin/main` 推送包含功能更新或问题修复的改动时，**必须同步完成版本发布与 GitHub Releases 更新**（纯仓库元信息如仅调整本文件可不升版本）：

1. **检查与验证**
   - 确认 `swift test`、iOS Simulator `xcodebuild`（`AssistantUI` 与 `AssistantDemoIOS`）及 `AssistantDemoMac` 全部通过。
   - 检查工作区干净或所有代码改动已按 `<type>(<scope>): <subject>` 拆分为清晰提交。

2. **确定 SemVer 版本号**
   - 查看最近标签：`git tag --sort=-v:refname | head -1`。
   - 有破坏性变更升 `MAJOR`，有 `feat` 升 `MINOR`，仅 `fix`/`perf` 升 `PATCH`。

3. **同步更新版本与双语文档**
   - 在 `CHANGELOG.md` 顶部插入 `## X.Y.Z - YYYY-MM-DD` 章节（按 `### Features` / `### Fixes` / `### Documentation` 分组，省略空分组）。
   - 更新以下文件中的版本号引用至 `X.Y.Z`：
     - `README.md` 与 `README.zh-CN.md`（安装片段 `from: "X.Y.Z"`，以及如有变化的特性、词条数、测试数）
     - `Examples/AssistantDemo/project.yml`（`MARKETING_VERSION: "X.Y.Z"`）
     - `Examples/AssistantDemo/AssistantDemo.xcodeproj/project.pbxproj`（`MARKETING_VERSION = X.Y.Z;`）

4. **创建发布提交与 Annotated Tag**
   - 提取 `CHANGELOG.md` 中 `## X.Y.Z - YYYY-MM-DD` 段落到临时 UTF-8 文件 `<notes-file>`（不要在命令行内联多行文本）。
   - 创建发布提交（**不加** `Co-Authored-By`）：
     ```bash
     git add CHANGELOG.md README.md README.zh-CN.md Examples/AssistantDemo/project.yml Examples/AssistantDemo/AssistantDemo.xcodeproj/project.pbxproj
     git commit -m "chore: release vX.Y.Z"
     git tag -a vX.Y.Z -F <notes-file>
     ```

5. **推送并发布 GitHub Release**
   ```bash
   git push origin main
   git push origin vX.Y.Z
   if gh release view vX.Y.Z >/dev/null 2>&1; then
     gh release edit vX.Y.Z --title "vX.Y.Z" --notes-file <notes-file>
   else
     gh release create vX.Y.Z --title "vX.Y.Z" --notes-file <notes-file> --verify-tag
   fi
   ```
   - 发布完成后删除临时 `<notes-file>`，用 `gh release list --limit 3` 确认 `vX.Y.Z` 已标记为 `Latest`。
