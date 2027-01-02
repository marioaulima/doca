//
//  TileRemoveBadge.swift
//  Doca
//

import AppKit
import SwiftUI

/// The red minus shown on a tile while the dock is being edited.
struct TileRemoveBadge: View {
    let tileName: String
    let tileSize: CGFloat
    let remove: () -> Void

    private var diameter: CGFloat { min(max(tileSize * 0.34, 14), 20) }

    var body: some View {
        // Not a Button: releasing the mouse after dragging the tile back to
        // where it was would count as a click. A tap fails once the mouse
        // moves, and the drag goes on to reorder the tile.
        Image(systemName: "minus")
            .font(.system(size: diameter * 0.55, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
            .background(.red, in: .circle)
            .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
            .contentShape(.circle)
            .onTapGesture(perform: remove)
            .accessibilityElement()
            .accessibilityLabel("Remove \(tileName) from Dock")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, remove)
    }
}

/// Which tiles can be taken out of the dock, and how.
enum TileRemoval {
    static func canRemove(_ tile: Tile) -> Bool {
        switch tile.content {
        // The Trash is put back whenever it goes missing.
        case .trash, .minimizedWindow:
            false
        // Finder, running apps and tiles that come from a theme are in
        // neither list.
        default:
            TileStore.shared.isPinnedReorderable(tileID: tile.id)
                || TileStore.shared.isTrailingReorderable(tileID: tile.id)
        }
    }

    static func remove(_ tile: Tile) {
        if case .appFolder(let folder) = tile.content, !confirmsRemoval(of: folder) { return }
        if TileStore.shared.isPinnedReorderable(tileID: tile.id) {
            TileStore.shared.removePinnedItem(tileID: tile.id)
        } else {
            TileStore.shared.removeTrailingItem(tileID: tile.id)
        }
    }

    static func name(of tile: Tile) -> String {
        switch tile.content {
        case .app(let app): app.displayName
        case .appFolder(let folder): folder.displayName
        case .folder(let folder): folder.displayName
        case .launchpad(let launchpad): launchpad.title
        case .startMenu: String(localized: "Start Menu")
        case .widget(let widget): widget.title
        case .smartStack: String(localized: "Smart Stack")
        case .spacer: String(localized: "Spacer")
        case .flexibleSpacer: String(localized: "Flexible Spacer")
        case .divider: String(localized: "Divider")
        case .trash: String(localized: "Trash")
        case .minimizedWindow: String(localized: "Window")
        }
    }

    /// A folder holds several apps the person grouped by hand, and removing
    /// it cannot be undone.
    private static func confirmsRemoval(of folder: AppFolderTile) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Remove “\(folder.displayName)” from the dock?")
        alert.informativeText = String(localized: "The folder and its grouping are removed. The apps stay on your Mac.")
        alert.addButton(withTitle: String(localized: "Remove")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }
}
