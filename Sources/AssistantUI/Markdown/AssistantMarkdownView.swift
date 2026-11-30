//
//  AssistantMarkdownView.swift
//  AssistantUI
//
//  Renders rich Markdown via Lakr233's `MarkdownView` with smooth streaming fade-in,
//  link opening, and extensible per-language code-block actions (e.g. Run, Insert,
//  Save Snippet, or host-defined buttons).
//

import AssistantKit
import MarkdownParser
import MarkdownView
import SwiftUI

// MARK: - Extensible Code Block Actions

public struct AssistantCodeBlock: Equatable, Sendable {
    public let language: String?
    public let content: String

    public init(language: String?, content: String) {
        self.language = language
        self.content = content
    }
}

public struct AssistantCodeBlockAction {
    public let title: String
    public let systemImage: String
    public let handler: @MainActor (AssistantCodeBlock) -> Void

    public init(
        title: String,
        systemImage: String,
        handler: @escaping @MainActor (AssistantCodeBlock) -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.handler = handler
    }
}

public struct AssistantMarkdownCodeActions: @unchecked Sendable {
    public var onInsertCommand: (@MainActor (String) -> Void)?
    public var onRunCommand: (@MainActor (String) -> Void)?
    public var onSaveSnippet: (@MainActor (AssistantCodeBlock) -> Void)?
    public var customActions: (@MainActor (_ language: String?) -> [AssistantCodeBlockAction])?

    public init(
        onInsertCommand: (@MainActor (String) -> Void)? = nil,
        onRunCommand: (@MainActor (String) -> Void)? = nil,
        onSaveSnippet: (@MainActor (AssistantCodeBlock) -> Void)? = nil,
        customActions: (@MainActor (_ language: String?) -> [AssistantCodeBlockAction])? = nil
    ) {
        self.onInsertCommand = onInsertCommand
        self.onRunCommand = onRunCommand
        self.onSaveSnippet = onSaveSnippet
        self.customActions = customActions
    }

    public var isEmpty: Bool {
        onInsertCommand == nil && onRunCommand == nil && onSaveSnippet == nil && customActions == nil
    }

    public static func isShellLanguage(_ language: String?) -> Bool {
        guard let normalized = language?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty
        else {
            return false
        }
        return ["sh", "bash", "zsh", "shell", "fish", "ksh", "console", "terminal"].contains(normalized)
    }
}

// MARK: - SwiftUI Wrapper

public struct AssistantMarkdownView: View {
    @Environment(\.openURL) private var openURL

    let text: String
    var isStreaming: Bool
    var theme: MarkdownTheme
    var codeActions: AssistantMarkdownCodeActions

    public init(
        _ text: String,
        isStreaming: Bool = false,
        theme: MarkdownTheme = .default,
        codeActions: AssistantMarkdownCodeActions = AssistantMarkdownCodeActions()
    ) {
        self.text = text
        self.isStreaming = isStreaming
        self.theme = theme
        self.codeActions = codeActions
    }

    public var body: some View {
        AssistantMarkdownRepresentable(
            text: text,
            isStreaming: isStreaming,
            theme: theme,
            codeActions: codeActions,
            onOpenURL: { url in openURL(url) }
        )
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - Platform Representable + Coordinator

#if os(macOS)
import AppKit

private struct AssistantMarkdownRepresentable: NSViewRepresentable {
    let text: String
    let isStreaming: Bool
    let theme: MarkdownTheme
    let codeActions: AssistantMarkdownCodeActions
    let onOpenURL: @MainActor (URL) -> Void

    func makeNSView(context: Context) -> MarkdownStreamView {
        context.coordinator.makeStreamView(theme: theme)
    }

    func updateNSView(_ nsView: MarkdownStreamView, context: Context) {
        context.coordinator.update(
            view: nsView,
            text: text,
            isStreaming: isStreaming,
            theme: theme,
            codeActions: codeActions,
            onOpenURL: onOpenURL
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MarkdownStreamView, context: Context) -> CGSize? {
        context.coordinator.sizeThatFits(proposal, for: nsView)
    }

    func makeCoordinator() -> AssistantMarkdownCoordinator {
        AssistantMarkdownCoordinator()
    }
}
#elseif canImport(UIKit)
import UIKit

private struct AssistantMarkdownRepresentable: UIViewRepresentable {
    let text: String
    let isStreaming: Bool
    let theme: MarkdownTheme
    let codeActions: AssistantMarkdownCodeActions
    let onOpenURL: @MainActor (URL) -> Void

    func makeUIView(context: Context) -> MarkdownStreamView {
        context.coordinator.makeStreamView(theme: theme)
    }

    func updateUIView(_ uiView: MarkdownStreamView, context: Context) {
        context.coordinator.update(
            view: uiView,
            text: text,
            isStreaming: isStreaming,
            theme: theme,
            codeActions: codeActions,
            onOpenURL: onOpenURL
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MarkdownStreamView, context: Context) -> CGSize? {
        context.coordinator.sizeThatFits(proposal, for: uiView)
    }

    func makeCoordinator() -> AssistantMarkdownCoordinator {
        AssistantMarkdownCoordinator()
    }
}
#endif

@MainActor
private final class AssistantMarkdownCoordinator: CodeBlockActionProvider {
    static let throttleInterval: TimeInterval = 1.0 / 20.0

    var lastText: String = ""
    var lastIsStreaming = false
    var lastTheme: MarkdownTheme = .default
    var lastParsedText: String = ""
    var lastParseResult: MarkdownParser.ParseResult?
    var width: CGFloat = 0

    var codeActions = AssistantMarkdownCodeActions()
    var onOpenURL: (@MainActor (URL) -> Void)?

    private var pendingText: String?
    private var pendingTheme: MarkdownTheme?
    private var pendingIsStreaming: Bool?
    private var lastApplyDate: Date = .distantPast
    private var scheduledTask: Task<Void, Never>?

    func makeStreamView(theme: MarkdownTheme) -> MarkdownStreamView {
        let view = MarkdownStreamView()
        view.theme = theme
        view.codeBlockActionProvider = self
        view.setContentHuggingPriority(.required, for: .vertical)
        view.setContentCompressionResistancePriority(.required, for: .vertical)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func update(
        view: MarkdownStreamView,
        text: String,
        isStreaming: Bool,
        theme: MarkdownTheme,
        codeActions: AssistantMarkdownCodeActions,
        onOpenURL: @escaping @MainActor (URL) -> Void
    ) {
        self.codeActions = codeActions
        self.onOpenURL = onOpenURL
        view.codeBlockActionProvider = self
        view.linkHandler = { [weak self] payload, _, _ in
            guard let self else { return }
            switch payload {
            case let .url(url):
                self.onOpenURL?(url)
            case let .string(raw):
                if let url = URL(string: raw) {
                    self.onOpenURL?(url)
                }
            }
        }

        view.isStreaming = isStreaming
        let targetText = pendingText ?? lastText
        let targetTheme = pendingTheme ?? lastTheme
        let targetIsStreaming = pendingIsStreaming ?? lastIsStreaming

        if targetText != text || targetTheme != theme || targetIsStreaming != isStreaming || lastApplyDate == .distantPast {
            setTextThrottled(text, theme: theme, isStreaming: isStreaming, on: view)
        }
    }

    func codeBlockActions(forLanguage language: String?) -> [CodeBlockAction] {
        var result: [CodeBlockAction] = []

        if AssistantMarkdownCodeActions.isShellLanguage(language) {
            if let onInsert = codeActions.onInsertCommand {
                result.append(
                    CodeBlockAction(
                        title: String(localized: "Insert", bundle: .module),
                        systemImage: "text.insert"
                    ) { block in
                        onInsert(block.content.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                )
            }
            if let onRun = codeActions.onRunCommand {
                result.append(
                    CodeBlockAction(
                        title: String(localized: "Run", bundle: .module),
                        systemImage: "play.fill"
                    ) { block in
                        onRun(block.content.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                )
            }
        }

        if let onSave = codeActions.onSaveSnippet {
            result.append(
                CodeBlockAction(
                    title: String(localized: "Save Snippet", bundle: .module),
                    systemImage: "square.and.arrow.down"
                ) { block in
                    onSave(AssistantCodeBlock(language: block.language, content: block.content))
                }
            )
        }

        if let custom = codeActions.customActions?(language) {
            for item in custom {
                result.append(
                    CodeBlockAction(title: item.title, systemImage: item.systemImage) { block in
                        item.handler(AssistantCodeBlock(language: block.language, content: block.content))
                    }
                )
            }
        }

        return result
    }

    func sizeThatFits(_ proposal: ProposedViewSize, for view: MarkdownTextView) -> CGSize? {
        if proposal.width == 0 {
            return .zero
        }
        let fittingWidth: CGFloat
        if let proposed = proposal.width, proposed.isFinite, proposed > 0 {
            fittingWidth = proposed
            width = proposed
        } else if width > 0 {
            fittingWidth = width
        } else if view.bounds.width > 0 {
            fittingWidth = view.bounds.width
        } else {
            return nil
        }
        let height = ceil(view.boundingSize(for: fittingWidth).height)
        return CGSize(width: fittingWidth, height: height)
    }

    private func setTextThrottled(
        _ text: String,
        theme: MarkdownTheme,
        isStreaming: Bool,
        on view: MarkdownStreamView
    ) {
        let now = Date()
        if scheduledTask == nil, now.timeIntervalSince(lastApplyDate) >= Self.throttleInterval {
            apply(text: text, theme: theme, isStreaming: isStreaming, to: view)
            return
        }
        pendingText = text
        pendingTheme = theme
        pendingIsStreaming = isStreaming
        guard scheduledTask == nil else { return }
        let delay = max(0, lastApplyDate.addingTimeInterval(Self.throttleInterval).timeIntervalSince(now))
        scheduledTask = Task { @MainActor [weak self, weak view] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            self.scheduledTask = nil
            guard let view, let nextText = self.pendingText else { return }
            self.apply(
                text: nextText,
                theme: self.pendingTheme ?? self.lastTheme,
                isStreaming: self.pendingIsStreaming ?? self.lastIsStreaming,
                to: view
            )
        }
    }

    private func apply(
        text: String,
        theme: MarkdownTheme,
        isStreaming: Bool,
        to view: MarkdownStreamView
    ) {
        scheduledTask?.cancel()
        scheduledTask = nil
        pendingText = nil
        pendingTheme = nil
        pendingIsStreaming = nil

        let parsedText = isStreaming
            ? MarkdownParser.StreamingTail(closing: text).applied(to: text)
            : text
        let cached = lastParsedText == parsedText ? lastParseResult : nil
        lastText = text
        lastIsStreaming = isStreaming
        if cached != nil, theme == lastTheme, lastApplyDate != .distantPast {
            return
        }
        let result = cached ?? MarkdownParser().parse(parsedText)
        let content = MarkdownContent(parserResult: result, theme: theme)
        lastParsedText = parsedText
        lastParseResult = result

        if view.isStreaming, lastApplyDate != .distantPast, theme == lastTheme {
            view.setContent(content)
        } else {
            view.setContentImmediately(content, theme: theme)
        }
        lastTheme = theme
        lastApplyDate = Date()
    }
}
