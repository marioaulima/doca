//
//  DockStyleBackground.swift
//  Doca
//

import AppKit
import SwiftUI

/// The dock's own background for the styles that are not glass.
struct DockStyleBackground<S: InsettableShape>: View {
    let style: DockStyle
    let shape: S

    var body: some View {
        switch style {
        case .solid:
            shape
                .fill(Color(nsColor: .windowBackgroundColor))
                .overlay { shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1) }
        case .transparent, .glass:
            // Nearly invisible on purpose: a fully clear area would let
            // clicks between the tiles fall through to the window below.
            shape.fill(Color.black.opacity(0.001))
        }
    }
}

extension DockTone {
    /// Color laid over the glass to make it lighter or darker.
    var glassWash: Color {
        switch self {
        case .automatic, .clear: .clear
        case .light: .white.opacity(0.38)
        case .dark: .black.opacity(0.38)
        }
    }

    /// Nil follows the system appearance.
    var appearanceName: NSAppearance.Name? {
        switch self {
        case .automatic, .clear: nil
        case .light: .aqua
        case .dark: .darkAqua
        }
    }
}

extension View {
    /// Applies the chosen dock tone to this view and to the window it is in,
    /// so text, glass and popovers agree on light or dark.
    func docaTone() -> some View {
        modifier(DocaToneModifier())
    }
}

private struct DocaToneModifier: ViewModifier {
    func body(content: Content) -> some View {
        let name = DocaPreferences.shared.dockTone.appearanceName
        content
            .transformEnvironment(\.colorScheme) { scheme in
                guard let name else { return }
                scheme = name == .darkAqua ? .dark : .light
            }
            .background { WindowAppearanceSetter(name: name) }
    }
}

private struct WindowAppearanceSetter: NSViewRepresentable {
    let name: NSAppearance.Name?

    func makeNSView(context: Context) -> SetterView { SetterView(name: name) }

    func updateNSView(_ view: SetterView, context: Context) {
        view.name = name
        view.apply()
    }

    final class SetterView: NSView {
        var name: NSAppearance.Name?

        init(name: NSAppearance.Name?) {
            self.name = name
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not available") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            window?.appearance = name.flatMap(NSAppearance.init(named:))
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
