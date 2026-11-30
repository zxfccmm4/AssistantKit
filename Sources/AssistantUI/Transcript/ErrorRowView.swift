//
//  ErrorRowView.swift
//  AssistantUI
//
//  Inline error presentation card with copyable error text and Retry action.
//

import AssistantKit
import SwiftUI

public struct AssistantErrorRowView: View {
    let message: AssistantChatMessage
    let onRetry: (() -> Void)?

    public init(message: AssistantChatMessage, onRetry: (() -> Void)? = nil) {
        self.message = message
        self.onRetry = onRetry
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.red)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                Text(message.text)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    if let onRetry {
                        Button {
                            onRetry()
                        } label: {
                            Label(String(localized: "Retry", bundle: .module), systemImage: "arrow.clockwise")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button {
                        AssistantPasteboard.copy(message.text)
                    } label: {
                        Label(String(localized: "Copy", bundle: .module), systemImage: "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.red.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.24), lineWidth: 1)
                )
        )
    }
}
