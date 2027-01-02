//
//  FolderForming.swift
//  Doca
//

import SwiftUI

/// Turns an app's icon into the first app of a folder while another app is held
/// over it, and back when that one moves on. What it ends in is the folder's
/// own view, so nothing changes when the drop makes the folder.
struct FolderForming: ViewModifier {
    let app: AppTile
    let join: FolderJoin?
    let iconSize: CGFloat
    let folderSize: CGFloat
    let cornerRadius: CGFloat
    let isCircular: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isOpen = join.map { $0.phase != .waiting } ?? false
        let grid = FolderGrid(size: folderSize, isCircular: isCircular)
        content
            .scaleEffect(isOpen ? grid.side / max(iconSize, 1) : join == nil ? 1 : 0.82)
            .offset(isOpen ? grid.offset(of: 0) ?? .zero : .zero)
            .background {
                if let join {
                    AppFolderTileView(
                        tile: AppFolderTile(identifier: "", displayName: "", apps: [app], displayMode: .grid, contentViewMode: .grid),
                        cornerRadius: cornerRadius,
                        suppressesGroupedOpenedBackdrop: true,
                        join: join,
                        hiddenApp: app.bundleIdentifier
                    )
                    .frame(width: folderSize, height: folderSize)
                    // It comes out from behind the icon. Fading it would show it
                    // dark, since a faded material loses what is behind it.
                    .transition(reduceMotion ? .identity : .scale(scale: 0.5))
                    .allowsHitTesting(false)
                }
            }
    }
}

extension FolderJoin {
    /// The start is slow: on its way along the row an app crosses many icons,
    /// and none of them should flinch.
    static func animation(to phase: Phase?, reduceMotion: Bool) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return switch phase {
        case .waiting: .easeIn(duration: 0.25).delay(0.05)
        case .ready, .receiving: .spring(duration: 0.35, bounce: 0.35)
        case nil: .spring(duration: 0.4, bounce: 0.35)
        }
    }
}
