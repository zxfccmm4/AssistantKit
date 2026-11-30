//
//  ShimmerThinkingText.swift
//  AssistantUI
//
//  Animated "Thinking…" sweep text shown while an assistant turn is streaming.
//

import SwiftUI

public struct ShimmerThinkingText: View {
    let text: String
    var font: Font

    @State private var phase: CGFloat = -0.35

    public init(_ text: String, font: Font = .subheadline.weight(.medium)) {
        self.text = text
        self.font = font
    }

    public var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(.secondary)
            .overlay {
                GeometryReader { proxy in
                    let width = max(proxy.size.width, 40)
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .primary.opacity(0.65), location: 0.5),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: width * 0.55)
                    .offset(x: phase * width)
                    .mask(
                        Text(text)
                            .font(font)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    )
                }
            }
            .onAppear {
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                    phase = 1.2
                }
            }
    }
}
