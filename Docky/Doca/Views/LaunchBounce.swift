//
//  LaunchBounce.swift
//  Doca
//

import SwiftUI

/// Hops the icon away from the screen edge while its app starts. The last hop
/// always lands, so the icon never snaps back.
struct LaunchBounce: ViewModifier {
    let status: AppTileStatus?
    let height: CGFloat
    let edge: DockEdge

    @Environment(\.dockLayout) private var layout
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isRaised = false
    @State private var isBouncing = false

    func body(content: Content) -> some View {
        // The dock is asked last, so it redraws only an icon that hops.
        content
            .offset(offset)
            .onChange(of: isLaunching && isDockShown, initial: true) { _, hops in
                guard hops, !isBouncing, !reducesMotion else { return }
                isBouncing = true
                Task { await bounce() }
            }
            .onChange(of: isBouncing && !isDockShown) { _, isLeaving in
                // An icon in the air would still stick out past the edge when
                // the dock is gone.
                guard isLeaving else { return }
                withAnimation(.easeIn(duration: 0.12)) { isRaised = false }
            }
    }

    private var isLaunching: Bool { status?.isLaunching == true }

    private var isDockShown: Bool { layout.window?.visibility.isShown != false }

    private var offset: CGSize {
        guard isRaised else { return .zero }
        return switch edge {
        case .bottom: CGSize(width: 0, height: -height)
        case .top: CGSize(width: 0, height: height)
        case .left: CGSize(width: height, height: 0)
        case .right: CGSize(width: -height, height: 0)
        }
    }

    private func bounce() async {
        repeat {
            withAnimation(.easeOut(duration: 0.28)) { isRaised = true }
            try? await Task.sleep(for: .milliseconds(280))
            withAnimation(.easeIn(duration: 0.28)) { isRaised = false }
            try? await Task.sleep(for: .milliseconds(300))
        } while isLaunching && isDockShown
        isBouncing = false
    }
}
