//
//  FolderForming.swift
//  Doca
//

import SwiftUI

/// The sizes of an app's icon and of a folder that takes its tile.
struct FolderTileMetrics {
    let folderSize: CGFloat
    let grid: FolderGrid
    private let iconArea: CGFloat
    private let chromeInset: CGFloat
    private let clipShape: DockClipShape

    init(tileSize: CGFloat, iconPadding: CGFloat, clipShape: DockClipShape) {
        iconArea = max(0, tileSize - 2 * iconPadding)
        chromeInset = floor(tileSize * 3 / 32)
        folderSize = max(0, iconArea - 2 * chromeInset)
        grid = FolderGrid(size: folderSize, isCircular: clipShape == .circle)
        self.clipShape = clipShape
    }

    func iconExtent(of bundleIdentifier: String) -> CGFloat {
        max(1, AppTileView.iconExtent(
            of: bundleIdentifier,
            in: iconArea,
            clipShape: clipShape,
            transparencyCompensationInset: chromeInset
        ))
    }
}

/// Turns an app's icon into the first app of a folder while another app is held
/// over it, and back when that one moves on. What it ends in is the folder's
/// own view, so nothing changes when the drop makes the folder.
struct FolderForming: ViewModifier {
    let app: AppTile
    let join: FolderJoin?
    let metrics: FolderTileMetrics
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// An app shown as a widget has no icon to put in the folder. The widget
    /// makes way, and the folder draws the icon.
    private var isWidget: Bool { app.displayedWidget != nil }

    private var iconScale: CGFloat {
        switch join?.phase {
        case nil: 1
        case .waiting: 0.82
        case .ready, .receiving: isWidget ? 0.5 : metrics.grid.iconExtent / metrics.iconExtent(of: app.bundleIdentifier)
        }
    }

    func body(content: Content) -> some View {
        let isOpen = join.map { $0.phase != .waiting } ?? false
        content
            .scaleEffect(iconScale)
            .offset(isOpen && !isWidget ? metrics.grid.offset(of: 0) ?? .zero : .zero)
            .opacity(isOpen && isWidget ? 0 : 1)
            .background {
                if let join {
                    AppFolderTileView(
                        tile: AppFolderTile(identifier: "", displayName: "", apps: [app], displayMode: .grid, contentViewMode: .grid),
                        cornerRadius: cornerRadius,
                        suppressesGroupedOpenedBackdrop: true,
                        join: join,
                        hiddenApp: isWidget ? nil : app.bundleIdentifier
                    )
                    .frame(width: metrics.folderSize, height: metrics.folderSize)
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
