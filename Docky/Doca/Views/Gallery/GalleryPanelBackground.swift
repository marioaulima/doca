//
//  GalleryPanelBackground.swift
//  Doca
//

import AppKit
import SwiftUI

/// The glass behind the gallery.
struct GalleryPanelBackground: View {
    enum Style {
        case glass
        /// Plain color that stands in for glass where there is no screen
        /// behind the view, as in the snapshot renderer.
        case flat
    }

    let style: Style

    static let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)

    var body: some View {
        material
            .overlay {
                // Keeps text readable over any window or wallpaper.
                Self.shape.fill(Color(nsColor: .windowBackgroundColor).opacity(tint))
            }
            .overlay { Self.shape.strokeBorder(.primary.opacity(0.12), lineWidth: 1) }
            .compositingGroup()
            .shadow(color: .black.opacity(0.28), radius: 24, y: 10)
    }

    private var isGlass: Bool {
        style == .glass && !DockyPreferences.shared.effectiveDisablesGlassLook
    }

    private var tint: Double {
        if isGlass { return 0.4 }
        return style == .flat ? 0.82 : 1
    }

    @ViewBuilder
    private var material: some View {
        if !isGlass {
            Color.clear
        } else if FeatureGate.shared.isAvailable(.liquidGlass), #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: Self.shape)
        } else {
            BehindWindowBlur().clipShape(Self.shape)
        }
    }
}

/// Blurs what is behind the window, for systems without Liquid Glass.
private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
