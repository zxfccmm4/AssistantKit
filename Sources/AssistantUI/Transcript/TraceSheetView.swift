//
//  TraceSheetView.swift
//  AssistantUI
//
//  Drill-down sheet showing ordered reasoning blocks, structured tool
//  arguments, and full tool results for an `AssistantActivitySummary`.
//

import AssistantKit
import SwiftUI

public struct AssistantTraceSheetView: View {
    @Environment(\.dismiss) private var dismiss

    let summary: AssistantActivitySummary
    let subtitle: String?

    @State private var copiedStepID: String?

    public init(summary: AssistantActivitySummary, subtitle: String? = nil) {
        self.summary = summary
        self.subtitle = subtitle
    }

    private var traceSteps: [AssistantTraceStep] {
        summary.steps.map(AssistantTraceStep.init)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(traceSteps) { step in
                        traceCard(for: step)
                    }
                }
                .padding(16)
            }
            .navigationTitle(summary.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done", bundle: .module)) {
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 540, idealWidth: 640, minHeight: 440, idealHeight: 580)
        #endif
    }

    private func traceCard(for step: AssistantTraceStep) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                stepIcon(for: step)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.title)
                        .font(.callout.weight(.semibold))
                    if !step.subtitle.isEmpty {
                        Text(step.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                copyButton(for: step)
            }

            switch step.kind {
            case let .thought(text):
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )
                }

            case let .tool(execution, detail):
                HStack(spacing: 8) {
                    Text(execution.toolName)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)

                    if execution.durationMs > 0 {
                        Text("\(execution.durationMs) ms")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }

                    ForEach(execution.targets, id: \.self) { target in
                        Text(target)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                }

                if !detail.sections.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(detail.sections) { section in
                            VStack(alignment: .leading, spacing: 3) {
                                if let name = section.name, !name.isEmpty {
                                    Text(name)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                Text(section.value)
                                    .font(section.isMonospaced ? .system(.caption2, design: .monospaced) : .caption)
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    @ViewBuilder
    private func stepIcon(for step: AssistantTraceStep) -> some View {
        switch step.kind {
        case .thought:
            Image(systemName: "brain")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.purple)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.purple.opacity(0.12)))
        case let .tool(execution, _):
            let color: Color = switch execution.status {
            case .running: .accentColor
            case .succeeded: .green
            case .failed, .denied: .red
            case .cancelled: .secondary
            }
            let icon = switch execution.status {
            case .running: "gearshape.2"
            case .succeeded: "checkmark"
            case .failed: "xmark"
            case .denied: "hand.raised"
            case .cancelled: "stop"
            }
            Image(systemName: icon)
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
                .frame(width: 24, height: 24)
                .background(Circle().fill(color.opacity(0.14)))
        }
    }

    private func copyButton(for step: AssistantTraceStep) -> some View {
        let payload: String = switch step.kind {
        case let .thought(text): text
        case let .tool(_, detail): detail.plainText
        }
        return Button {
            AssistantPasteboard.copy(payload)
            copiedStepID = step.id
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if copiedStepID == step.id { copiedStepID = nil }
            }
        } label: {
            Image(systemName: copiedStepID == step.id ? "checkmark" : "doc.on.doc")
                .font(.caption)
                .foregroundStyle(copiedStepID == step.id ? .green : .secondary)
        }
        .buttonStyle(.plain)
        .help(String(localized: "Copy", bundle: .module))
    }
}
