//
//  AssistantConversationCapture.swift
//  AssistantUI
//
//  Native SwiftUI `ImageRenderer` snapshot generator inspired by FlowDown's
//  `ConversationCaptureView` for "Copy as Image" and "Save Image…".
//

import AssistantKit
import CoreGraphics
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

@MainActor
public enum AssistantConversationCapture {
    /// Renders a conversation (or a single exchange) into crisp PNG bytes.
    public static func renderPNGData(
        title: String,
        subtitle: String? = nil,
        messages: [AssistantChatMessage],
        theme: AssistantTheme = .default,
        colorScheme: ColorScheme = .light,
        width: CGFloat = 680,
        scale: CGFloat = 2.0
    ) -> Data? {
        let visible = messages.filter {
            ($0.role == .user || $0.role == .assistant)
                && !$0.trimmedText.isEmpty
                && !$0.isPlaceholderText
        }
        guard !visible.isEmpty else { return nil }

        let card = CaptureSnapshotView(
            title: title,
            subtitle: subtitle,
            messages: visible,
            theme: theme,
            colorScheme: colorScheme,
            width: width
        )

        let renderer = ImageRenderer(content: card)
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        guard let cgImage = renderer.cgImage else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

private struct CaptureSnapshotView: View {
    let title: String
    let subtitle: String?
    let messages: [AssistantChatMessage]
    let theme: AssistantTheme
    let colorScheme: ColorScheme
    let width: CGFloat

    private var canvasColor: Color {
        colorScheme == .dark
            ? Color(red: 0.11, green: 0.115, blue: 0.13)
            : Color(red: 0.975, green: 0.978, blue: 0.99)
    }

    private var cardSurface: Color {
        colorScheme == .dark
            ? Color(red: 0.15, green: 0.155, blue: 0.175)
            : Color.white
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                ForEach(messages) { message in
                    if message.role == .user {
                        HStack {
                            Spacer(minLength: 48)
                            Text(message.trimmedText)
                                .font(.system(size: 13.5))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(
                                    theme.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.13),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(theme.accentColor.opacity(0.24), lineWidth: 0.5)
                                )
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(renderedMarkdown(message.trimmedText))
                                .font(.system(size: 13.5))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let model = message.modelLabel, !model.isEmpty {
                                Text(model)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(24)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08), lineWidth: 0.75)
        )
        .padding(20)
        .frame(width: width, alignment: .leading)
        .background(canvasColor)
        .environment(\.colorScheme, colorScheme)
    }

    private func renderedMarkdown(_ source: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
    }
}
