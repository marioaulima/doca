//
//  WidgetSurface.swift
//  Doca
//

import SwiftUI

/// The background every widget tile sits on. Drawn in one place so the dock
/// style and the tile background setting apply to all widgets alike.
struct WidgetSurface: View {
    let cornerRadius: CGFloat
    /// Fills the tile with this color when widgets are colorful.
    var tint: Color?
    /// True when the tile floats in its own panel, with no dock behind it.
    var isDetached = false

    @Environment(\.colorScheme) private var colorScheme
    private let preferences = DocaPreferences.shared

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var activeTint: Color? {
        preferences.widgetColorMode == .colorful ? tint : nil
    }

    var body: some View {
        if preferences.showsWidgetTileBackgrounds || isDetached {
            fill
                .overlay { shape.strokeBorder(borderGradient, lineWidth: 1) }
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private var fill: some View {
        if let activeTint {
            shape
                .fill(activeTint.gradient)
                .overlay {
                    shape.fill(
                        LinearGradient(
                            colors: [.white.opacity(0.22), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
        } else if isDetached || preferences.dockStyle == .transparent {
            // No dock behind the tile, so it needs its own glass to stay
            // readable over any wallpaper.
            shape
                .fill(frost)
                .dockyGlass(.regular, in: shape)
        } else {
            shape.fill(frost)
        }
    }

    private var frost: Color {
        colorScheme == .dark ? .white.opacity(0.10) : .white.opacity(0.48)
    }

    private var borderGradient: LinearGradient {
        let isDark = colorScheme == .dark
        return LinearGradient(
            colors: [
                .white.opacity(isDark ? 0.26 : 0.75),
                .white.opacity(isDark ? 0.06 : 0.25),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

extension Color {
    /// The color itself when widgets are colorful, the plain text color when
    /// they are monochrome.
    @MainActor
    var docaAccent: Color {
        DocaPreferences.shared.widgetColorMode == .colorful ? self : .primary
    }
}
