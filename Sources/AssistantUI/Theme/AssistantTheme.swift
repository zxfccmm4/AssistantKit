//
//  AssistantTheme.swift
//  AssistantUI
//
//  Design tokens, environment theming, and cross-platform pasteboard helpers
//  so `AssistantUI` works standalone or matches any host app's design system.
//

import SwiftUI

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - Card Style & Theme Tokens

public nonisolated enum AssistantComposerSurfaceStyle: Equatable, Hashable, Sendable {
    /// Clean translucent/material surface suitable for standalone apps.
    case standard
    /// Frosted material surface matching native desktop floating cards.
    case frosted
}

public struct AssistantTheme: Equatable, Sendable {
    public var accentColor: Color
    public var surfaceColor: Color
    public var secondarySurfaceColor: Color
    public var borderColor: Color
    public var composerCornerRadius: CGFloat
    public var composerSurfaceStyle: AssistantComposerSurfaceStyle

    public init(
        accentColor: Color = .accentColor,
        surfaceColor: Color? = nil,
        secondarySurfaceColor: Color? = nil,
        borderColor: Color? = nil,
        composerCornerRadius: CGFloat = 18,
        composerSurfaceStyle: AssistantComposerSurfaceStyle = .standard
    ) {
        self.accentColor = accentColor
        #if os(macOS)
        self.surfaceColor = surfaceColor ?? Color(nsColor: .controlBackgroundColor)
        self.secondarySurfaceColor = secondarySurfaceColor ?? Color(nsColor: .underPageBackgroundColor)
        #else
        self.surfaceColor = surfaceColor ?? Color(.secondarySystemBackground)
        self.secondarySurfaceColor = secondarySurfaceColor ?? Color(.systemBackground)
        #endif
        self.borderColor = borderColor ?? Color.primary.opacity(0.08)
        self.composerCornerRadius = composerCornerRadius
        self.composerSurfaceStyle = composerSurfaceStyle
    }

    public static let `default` = AssistantTheme()
}

private struct AssistantThemeKey: EnvironmentKey {
    static let defaultValue = AssistantTheme.default
}

public extension EnvironmentValues {
    var assistantTheme: AssistantTheme {
        get { self[AssistantThemeKey.self] }
        set { self[AssistantThemeKey.self] = newValue }
    }
}

public extension View {
    func assistantTheme(_ theme: AssistantTheme) -> some View {
        environment(\.assistantTheme, theme)
    }
}

// MARK: - Shared Card Chrome

public struct AssistantComposerCardBackground: ViewModifier {
    @Environment(\.assistantTheme) private var theme
    let radius: CGFloat?

    public init(radius: CGFloat? = nil) {
        self.radius = radius
    }

    public func body(content: Content) -> some View {
        let effectiveRadius = radius ?? theme.composerCornerRadius
        content
            .background {
                let shape = RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous)
                switch theme.composerSurfaceStyle {
                case .standard:
                    shape
                        .fill(theme.surfaceColor)
                        .overlay(shape.strokeBorder(theme.borderColor, lineWidth: 1))
                case .frosted:
                    shape
                        .fill(.regularMaterial)
                        .overlay(shape.fill(theme.surfaceColor.opacity(0.45)))
                        .overlay(shape.strokeBorder(theme.borderColor, lineWidth: 1))
                        .shadow(color: .black.opacity(0.08), radius: 12, x: 0, y: 4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous))
    }
}

public extension View {
    func assistantComposerCard(radius: CGFloat? = nil) -> some View {
        modifier(AssistantComposerCardBackground(radius: radius))
    }
}

// MARK: - Pasteboard & Platform Helpers

public enum AssistantPasteboard {
    public static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }
}

// MARK: - Apple Intelligence Symbol Compatibility

public enum AssistantSystemSymbols {
    public static var appleIntelligence: String {
        if #available(macOS 15.1, iOS 18.1, *) {
            return "apple.intelligence"
        }
        return "sparkles"
    }
}
