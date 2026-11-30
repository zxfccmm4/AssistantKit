//
//  ActivitySummaryRow.swift
//  AssistantUI
//
//  Collapsible FlowDown-style activity summary row (thoughts + tool calls)
//  plus structured operation cards (`AssistantOperationCardView`) that show
//  reason, command/query, targets, exit status, and lazy-clipped output.
//

import AssistantKit
import SwiftUI

public struct ActivitySummaryRow: View {
    let summary: AssistantActivitySummary
    let onInspectTrace: () -> Void
    var onInsertCommand: ((String) -> Void)?
    var onRunCommand: ((String) -> Void)?

    @State private var inlineExpanded = false

    public init(
        summary: AssistantActivitySummary,
        onInspectTrace: @escaping () -> Void,
        onInsertCommand: ((String) -> Void)? = nil,
        onRunCommand: ((String) -> Void)? = nil
    ) {
        self.summary = summary
        self.onInspectTrace = onInspectTrace
        self.onInsertCommand = onInsertCommand
        self.onRunCommand = onRunCommand
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    if summary.showsSteps {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            inlineExpanded.toggle()
                        }
                    } else {
                        onInspectTrace()
                    }
                } label: {
                    HStack(spacing: 7) {
                        statusIndicator
                        if summary.isRunning {
                            ShimmerThinkingText(summary.title, font: .caption.weight(.medium))
                        } else {
                            Text(summary.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        if summary.showsSteps {
                            Image(systemName: inlineExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)

                if !summary.steps.isEmpty {
                    Button {
                        onInspectTrace()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(5)
                            .background(Circle().fill(Color.primary.opacity(0.05)))
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Inspect Activity Trace", bundle: .module))
                }

                Spacer(minLength: 0)
            }

            if summary.showsSteps, inlineExpanded || summary.isRunning {
                inlineStepsList
            }

            if !summary.operations.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(summary.operations) { op in
                        AssistantOperationCardView(
                            operation: op,
                            onInsertCommand: onInsertCommand,
                            onRunCommand: onRunCommand
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusIndicator: some View {
        if summary.isRunning {
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.75)
        } else if summary.failedToolCount > 0 {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.orange)
        } else {
            Image(systemName: "sparkles")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var inlineStepsList: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(summary.allInlineSteps) { step in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    switch step.kind {
                    case .thought:
                        Image(systemName: "brain")
                            .font(.caption2)
                            .foregroundStyle(.purple)
                        Text(AssistantTraceStep.excerpt(step.text))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    case let .call(status, durationMs, targets):
                        callStatusIcon(status)
                        Text(step.text)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        if !targets.isEmpty {
                            Text(targets.joined(separator: ", "))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        if durationMs > 0 {
                            Text("\(durationMs) ms")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .padding(.leading, 10)
    }

    @ViewBuilder
    private func callStatusIcon(_ status: AssistantToolExecutionStatus) -> some View {
        switch status {
        case .running:
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.65)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.green)
        case .failed, .denied:
            Image(systemName: "xmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "stop.circle")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Structured Operation Card

public struct AssistantOperationCardView: View {
    let operation: AssistantActivitySummary.Operation
    var onInsertCommand: ((String) -> Void)?
    var onRunCommand: ((String) -> Void)?

    @State private var outputExpanded = false
    @State private var copied = false

    public init(
        operation: AssistantActivitySummary.Operation,
        onInsertCommand: ((String) -> Void)? = nil,
        onRunCommand: ((String) -> Void)? = nil
    ) {
        self.operation = operation
        self.onInsertCommand = onInsertCommand
        self.onRunCommand = onRunCommand
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                statusBadge

                VStack(alignment: .leading, spacing: 2) {
                    Text(operation.reason ?? operation.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        if operation.elevated {
                            Text("sudo")
                                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange.opacity(0.14)))
                        }
                        ForEach(operation.targets, id: \.self) { target in
                            Text(target)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                        }
                        if operation.durationMs > 0 {
                            Text("\(operation.durationMs) ms")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Spacer(minLength: 8)

                if let command = operation.command {
                    HStack(spacing: 4) {
                        Button {
                            AssistantPasteboard.copy(command)
                            copied = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.5))
                                copied = false
                            }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                                .foregroundStyle(copied ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Copy", bundle: .module))

                        if let onInsertCommand {
                            Button {
                                onInsertCommand(command)
                            } label: {
                                Image(systemName: "text.insert")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(String(localized: "Insert", bundle: .module))
                        }

                        if let onRunCommand {
                            Button {
                                onRunCommand(command)
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                            .help(String(localized: "Run", bundle: .module))
                        }
                    }
                }
            }

            if let command = operation.command {
                Text(command)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
            }

            if operation.hasOutput {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            outputExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: outputExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption2.weight(.semibold))
                            Text(String(localized: "Output (\(operation.outputLineCount) lines)", bundle: .module))
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    if outputExpanded {
                        let preview = operation.outputPreview(maxLines: 80)
                        ScrollView([.horizontal, .vertical]) {
                            Text(preview.text)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 240)
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )

                        if preview.remainingLines > 0 {
                            Text(String(localized: "+\(preview.remainingLines) more lines (open Trace for full output)", bundle: .module))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            operation.isError ? Color.red.opacity(0.28) : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                )
        )
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch operation.status {
        case .running:
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.75)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .failed, .denied:
            Image(systemName: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "stop.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
