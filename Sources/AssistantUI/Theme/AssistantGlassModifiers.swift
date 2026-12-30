//
//  AssistantGlassModifiers.swift
//  AssistantUI
//
//  Shared iOS 26+ Liquid Glass modifiers with clean fallbacks for iOS 17–25 and macOS.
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
        #if os(iOS)
        if #available(iOS 26.0, *) {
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

extension View {
    @ViewBuilder
    func assistantGlassButton() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
        #else
        buttonStyle(.bordered)
        #endif
    }

    @ViewBuilder
    func assistantGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = true,
        fallback: Color,
        strokeColor: Color? = nil,
        strokeWidth: CGFloat = 0.5
    ) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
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
        fallback: Color
    ) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            let glass: Glass = {
                var value = Glass.regular
                if let tint { value = value.tint(tint) }
                if interactive { value = value.interactive() }
                return value
            }()
            glassEffect(glass, in: .circle)
        } else {
            background(fallback, in: Circle())
        }
        #else
        background(fallback, in: Circle())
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
        #if os(iOS)
        if #available(iOS 26.0, *) {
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
