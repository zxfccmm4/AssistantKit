//
//  AssistantTranscriptView.swift
//  AssistantUI
//
//  Virtual-scrolled conversation transcript isolating settled history rows
//  from the live streaming tail so token deltas never re-render old messages.
//

import AssistantKit
import SwiftUI

public struct AssistantTranscriptView: View {
    @Bindable var assistant: AssistantManager
    let session: AssistantSession
    var codeActions: AssistantMarkdownCodeActions
    var zoomNamespace: Namespace.ID?
    var maxReadingWidth: CGFloat?
    var horizontalPadding: CGFloat
    var bottomInset: CGFloat
    var onEditToComposer: ((String, [AssistantAttachment]) -> Void)?

    @State private var traceTarget: AssistantActivitySummary?
    @State private var followBottom = true
    @State private var scrollProxy: ScrollViewProxy?
    @State private var disintegration = AssistantDisintegrationController()

    public init(
        assistant: AssistantManager,
        session: AssistantSession,
        codeActions: AssistantMarkdownCodeActions = AssistantMarkdownCodeActions(),
        zoomNamespace: Namespace.ID? = nil,
        maxReadingWidth: CGFloat? = 820,
        horizontalPadding: CGFloat = 20,
        bottomInset: CGFloat = 16,
        onEditToComposer: ((String, [AssistantAttachment]) -> Void)? = nil
    ) {
        self.assistant = assistant
        self.session = session
        self.codeActions = codeActions
        self.zoomNamespace = zoomNamespace
        self.maxReadingWidth = maxReadingWidth
        self.horizontalPadding = horizontalPadding
        self.bottomInset = bottomInset
        self.onEditToComposer = onEditToComposer
    }

    private var settled: AssistantTranscriptBuilder.SettledSnapshot {
        session.settledSnapshot(showsInlineSteps: assistant.inlineActivityStepsEnabled)
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(settled.entries) { entry in
                            entryRow(entry)
                        }

                        LiveTranscriptTailView(
                            assistant: assistant,
                            session: session,
                            codeActions: codeActions,
                            zoomNamespace: zoomNamespace,
                            disintegration: disintegration,
                            onInspectTrace: { traceTarget = $0 },
                            onEditToComposer: onEditToComposer
                        )

                        if session.canContinueAfterToolLimit, !session.isStreaming {
                            continueBanner
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("assistant-transcript-bottom")
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, 14)
                    .padding(.bottom, bottomInset)
                    .frame(maxWidth: maxReadingWidth ?? .infinity, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .modifier(ScrollBottomFollower(followBottom: $followBottom))
                .onAppear {
                    scrollProxy = proxy
                    scrollToBottom(proxy: proxy, animated: false)
                }
                .onChange(of: session.conversationID) { _, _ in
                    followBottom = true
                    scrollToBottom(proxy: proxy, animated: false)
                }
                .onChange(of: session.messages.count) { _, _ in
                    if followBottom {
                        scrollToBottom(proxy: proxy, animated: true)
                    }
                }
                .onChange(of: session.streamText.count) { _, _ in
                    if followBottom {
                        scrollToBottom(proxy: proxy, animated: false)
                    }
                }
                .onChange(of: session.activeToolStatus) { _, _ in
                    if followBottom {
                        scrollToBottom(proxy: proxy, animated: true)
                    }
                }

                if !followBottom {
                    Button {
                        followBottom = true
                        scrollToBottom(proxy: proxy, animated: true)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                            .background(.regularMaterial, in: Circle())
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 18)
                    .padding(.bottom, 12)
                    .help(String(localized: "Jump to Latest", bundle: .module))
                }
            }
            .assistantDisintegrationHost(
                disintegration,
                toastAlignment: .bottom,
                toastBottomPadding: 14
            )
        }
        .sheet(item: $traceTarget) { summary in
            AssistantTraceSheetView(summary: summary)
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: AssistantTranscriptEntry) -> some View {
        AssistantTranscriptEntryRow(
            entry: entry,
            assistant: assistant,
            session: session,
            codeActions: codeActions,
            zoomNamespace: zoomNamespace,
            disintegration: disintegration,
            onInspectTrace: { traceTarget = $0 },
            onEditToComposer: onEditToComposer
        )
    }

    private var continueBanner: some View {
        HStack(spacing: 10) {
            Text(String(localized: "Reached maximum tool steps for this turn.", bundle: .module))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                session.continueExecution()
            } label: {
                Label(String(localized: "Continue", bundle: .module), systemImage: "play.fill")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
        )
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        if animated {
            withAnimation(.easeOut(duration: 0.16)) {
                proxy.scrollTo("assistant-transcript-bottom", anchor: .bottom)
            }
        } else {
            proxy.scrollTo("assistant-transcript-bottom", anchor: .bottom)
        }
    }
}

// MARK: - Isolated Live Streaming Tail

private struct LiveTranscriptTailView: View {
    @Bindable var assistant: AssistantManager
    let session: AssistantSession
    var codeActions: AssistantMarkdownCodeActions
    var zoomNamespace: Namespace.ID?
    var disintegration: AssistantDisintegrationController?
    let onInspectTrace: (AssistantActivitySummary) -> Void
    var onEditToComposer: ((String, [AssistantAttachment]) -> Void)?

    var body: some View {
        let entries = session.liveTailEntries(showsInlineSteps: assistant.inlineActivityStepsEnabled)
        ForEach(entries) { entry in
            AssistantTranscriptEntryRow(
                entry: entry,
                assistant: assistant,
                session: session,
                codeActions: codeActions,
                zoomNamespace: zoomNamespace,
                disintegration: disintegration,
                onInspectTrace: onInspectTrace,
                onEditToComposer: onEditToComposer
            )
        }
    }
}

// MARK: - Shared Entry Row Dispatcher

private struct AssistantTranscriptEntryRow: View {
    let entry: AssistantTranscriptEntry
    let assistant: AssistantManager
    let session: AssistantSession
    var codeActions: AssistantMarkdownCodeActions
    var zoomNamespace: Namespace.ID?
    var disintegration: AssistantDisintegrationController?
    let onInspectTrace: (AssistantActivitySummary) -> Void
    var onEditToComposer: ((String, [AssistantAttachment]) -> Void)?

    var body: some View {
        switch entry {
        case let .dateSeparator(_, title):
            HStack {
                Spacer()
                Text(title)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.045)))
                Spacer()
            }
            .padding(.vertical, 4)

        case let .userMessage(msg):
            AssistantUserMessageRow(
                message: msg,
                session: session,
                assistant: assistant,
                zoomNamespace: zoomNamespace,
                disintegration: disintegration,
                onEditToComposer: onEditToComposer
            )

        case let .activity(summary):
            ActivitySummaryRow(
                summary: summary,
                onInspectTrace: { onInspectTrace(summary) },
                onInsertCommand: codeActions.onInsertCommand,
                onRunCommand: codeActions.onRunCommand
            )

        case let .assistantMessage(msg, isStreaming):
            AssistantAssistantMessageRow(
                message: msg,
                isStreaming: isStreaming,
                session: session,
                assistant: assistant,
                codeActions: codeActions,
                disintegration: disintegration
            )

        case let .notice(msg):
            AssistantNoticeRowView(msg.text)

        case let .error(msg):
            AssistantErrorRowView(message: msg) {
                session.retryAfterError()
            }

        case let .activityReporting(status):
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.75)
                ShimmerThinkingText(status, font: .caption.weight(.medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.primary.opacity(0.05)))
        }
    }
}

// MARK: - Bottom Distance Observer

private struct ScrollBottomFollower: ViewModifier {
    @Binding var followBottom: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15.0, iOS 18.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { geo in
                let maxY = max(0, geo.contentSize.height - geo.containerSize.height)
                return geo.contentOffset.y >= maxY - 80
            } action: { _, nearBottom in
                if !nearBottom && followBottom {
                    followBottom = false
                } else if nearBottom && !followBottom {
                    followBottom = true
                }
            }
        } else {
            content
        }
    }
}
