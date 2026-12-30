//
//  AssistantUI.swift
//  AssistantUI
//
//  Cross-platform SwiftUI components and turnkey workspaces powered by AssistantKit.
//

@_exported import AssistantKit
import SwiftUI

/// Renders `content` at its natural height up to `maxHeight`, switching to a
/// vertical `ScrollView` when `content` is taller. Keeps multi-line commands
/// and tool details readable in full without ellipsis truncation or overflowing
/// the surrounding panel.
public struct AssistantBoundedScrollView<Content: View>: View {
    public let maxHeight: CGFloat
    public let showsIndicators: Bool
    private let content: () -> Content

    public init(
        maxHeight: CGFloat,
        showsIndicators: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.maxHeight = maxHeight
        self.showsIndicators = showsIndicators
        self.content = content
    }

    public var body: some View {
        ViewThatFits(in: .vertical) {
            content()
            ScrollView(.vertical, showsIndicators: showsIndicators) {
                content()
            }
        }
        .frame(maxHeight: maxHeight)
    }
}
