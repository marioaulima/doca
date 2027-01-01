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

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isRaised = false
    @State private var isBouncing = false

    func body(content: Content) -> some View {
        content
            .offset(offset)
            .onChange(of: status?.isLaunching == true, initial: true) { _, isLaunching in
                guard isLaunching, !isBouncing, !reducesMotion else { return }
                isBouncing = true
                Task { await bounce() }
            }
    }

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
        } while status?.isLaunching == true
        isBouncing = false
    }
}
