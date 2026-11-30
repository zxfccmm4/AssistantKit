//
//  ToolApprovalCardView.swift
//  AssistantUI
//
//  Replaces the chat composer cleanly whenever a tool awaits approval,
//  rendering every parameter completely without truncation.
//

import AssistantKit
import SwiftUI

public struct ToolApprovalCardView: View {
    let request: AssistantApprovalRequest
    let onDecision: (AssistantApprovalDecision) -> Void

    @State private var showRawArguments = false

    public init(
        request: AssistantApprovalRequest,
        onDecision: @escaping (AssistantApprovalDecision) -> Void
    ) {
        self.request = request
        self.onDecision = onDecision
    }

    private var parameterRows: [ToolArgumentLabel.Row] {
        ToolArgumentLabel.rows(of: request.argumentsJSON, order: request.argumentOrder, title: request.title)
    }

    private var riskAccent: Color {
        switch request.risk.level {
        case .destructive: .red
        case .modify: .orange
        case .readOnly: .blue
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow

            if let reason = request.reason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "text.quote")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 1)
                    Text(reason)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
            }

            if showRawArguments {
                rawJSONBlock
            } else {
                parametersBlock
            }

            if !request.risk.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(request.risk.reasons, id: \.self) { warning in
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(request.isDestructive ? .red : .orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            actionButtons
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(request.isDestructive ? Color.red.opacity(0.05) : Color.orange.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            (request.isDestructive ? Color.red : Color.orange).opacity(0.32),
                            lineWidth: 1.25
                        )
                )
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                Circle()
                    .fill(riskAccent.opacity(0.16))
                    .frame(width: 30, height: 30)
                Image(systemName: request.isDestructive ? "exclamationmark.shield.fill" : request.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(riskAccent)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(request.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if request.isDestructive {
                        Text(String(localized: "High Risk", bundle: .module))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.red.opacity(0.14)))
                    }
                }

                HStack(spacing: 6) {
                    Text(request.toolName)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let source = request.source, !source.isEmpty {
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(source)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            if !request.argumentsJSON.isEmpty, request.argumentsJSON != "{}" {
                Button {
                    showRawArguments.toggle()
                } label: {
                    Image(systemName: showRawArguments ? "list.bullet.rectangle" : "curlybraces")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(6)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help(showRawArguments
                    ? String(localized: "Show Formatted Parameters", bundle: .module)
                    : String(localized: "Show Raw JSON", bundle: .module))
            }
        }
    }

    @ViewBuilder
    private var parametersBlock: some View {
        let rows = parameterRows
        if rows.isEmpty {
            if !request.detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(request.detail)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            if let label = row.label, !label.isEmpty {
                                Text(label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            Text(row.value)
                                .font(row.isMonospaced ? .system(.caption, design: .monospaced) : .caption)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(10)
            }
            .frame(maxHeight: 220)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        }
    }

    private var rawJSONBlock: some View {
        ScrollView {
            Text(request.argumentsJSON)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(maxHeight: 220)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button(role: .destructive) {
                onDecision(.deny)
            } label: {
                Label(String(localized: "Deny", bundle: .module), systemImage: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.escape, modifiers: [])

            Spacer(minLength: 4)

            if request.allowsOneHourTrust, !request.isDestructive {
                Button {
                    onDecision(.approveForOneHour)
                } label: {
                    Text(String(localized: "Allow for 1 Hour", bundle: .module))
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
            }

            Button {
                onDecision(.approve)
            } label: {
                Label(String(localized: "Allow", bundle: .module), systemImage: "checkmark")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(request.isDestructive ? .red : .accentColor)
        }
    }
}
