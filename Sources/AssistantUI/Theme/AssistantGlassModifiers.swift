//
//  AssistantGlassModifiers.swift
//  AssistantUI
//
//  Shared iOS 26+ / macOS 26+ Liquid Glass modifiers with clean fallbacks for older OS versions.
//

import SwiftUI

struct AssistantGlassContainer<Content: View>: View {
    let spacing: CGFloat
    private let content: () -> Content

    init(spacing: CGFloat, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

private struct AssistantGlassCapsuleButtonStyle: ButtonStyle {
    var tint: Color?
    var fallback: Color
    var strokeColor: Color?

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .assistantGlassCapsule(
                tint: tint,
                interactive: true,
                fallback: fallback,
                strokeColor: strokeColor,
                strokeWidth: 0.75
            )
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.45)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

extension View {
    func assistantGlassButton(
        tint: Color? = nil,
        fallback: Color = Color.primary.opacity(0.06),
        strokeColor: Color? = Color.primary.opacity(0.10)
    ) -> some View {
        buttonStyle(
            AssistantGlassCapsuleButtonStyle(
                tint: tint,
                fallback: fallback,
                strokeColor: strokeColor
            )
        )
    }

    @ViewBuilder
    func assistantGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = true,
        fallback: Color,
        strokeColor: Color? = nil,
        strokeWidth: CGFloat = 0.5
    ) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            let glass: Glass = {
                var value = Glass.regular
                if let tint { value = value.tint(tint) }
                if interactive { value = value.interactive() }
                return value
            }()
            glassEffect(glass, in: .capsule)
        } else {
            background(fallback, in: Capsule())
                .overlay {
                    if let strokeColor {
                        Capsule()
                            .strokeBorder(strokeColor, lineWidth: strokeWidth)
                    }
                }
        }
        #else
        background(fallback, in: Capsule())
            .overlay {
                if let strokeColor {
                    Capsule()
                        .strokeBorder(strokeColor, lineWidth: strokeWidth)
                }
            }
        #endif
    }

    @ViewBuilder
    func assistantGlassCircle(
        tint: Color? = nil,
        interactive: Bool = true,
        fallback: Color,
        strokeColor: Color? = Color.primary.opacity(0.10),
        strokeWidth: CGFloat = 0.65
    ) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            let glass: Glass = {
                var value = Glass.regular
                if let tint { value = value.tint(tint) }
                if interactive { value = value.interactive() }
                return value
            }()
            glassEffect(glass, in: .circle)
        } else {
            background(fallback, in: Circle())
                .overlay {
                    if let strokeColor {
                        Circle()
                            .strokeBorder(strokeColor, lineWidth: strokeWidth)
                    }
                }
        }
        #else
        background(fallback, in: Circle())
            .overlay {
                if let strokeColor {
                    Circle()
                        .strokeBorder(strokeColor, lineWidth: strokeWidth)
                }
            }
        #endif
    }

    @ViewBuilder
    func assistantGlassRoundedRect(
        cornerRadius: CGFloat,
        tint: Color? = nil,
        interactive: Bool = true,
        fallback: Color,
        strokeColor: Color? = nil,
        strokeWidth: CGFloat = 0.5
    ) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            let glass: Glass = {
                var value = Glass.regular
                if let tint { value = value.tint(tint) }
                if interactive { value = value.interactive() }
                return value
            }()
            glassEffect(glass, in: .rect(cornerRadius: cornerRadius))
        } else {
            background(
                fallback,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay {
                if let strokeColor {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(strokeColor, lineWidth: strokeWidth)
                }
            }
        }
        #else
        background(
            fallback,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
        .overlay {
            if let strokeColor {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: strokeWidth)
            }
        }
        #endif
    }
}
