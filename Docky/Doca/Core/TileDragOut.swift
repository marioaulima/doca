//
//  TileDragOut.swift
//  Doca
//

import CoreGraphics

/// When a dragged icon counts as taken out of the dock. Screen coordinates,
/// with y growing upward.
nonisolated enum TileDragOut {
    /// In tiles. Coming back takes a shorter distance, so an icon held right
    /// at the limit does not flip between the two states.
    static let leaveDistance: CGFloat = 1.5
    static let returnDistance: CGFloat = 1.2

    /// - Parameters:
    ///   - lifted: Where the icon was when it was picked up. A magnified one
    ///     reaches far past the dock, and holding it by its top is not out.
    ///   - screen: The dock's display. Nil for a floating dock.
    static func isOut(
        pointer: CGPoint,
        dock: CGRect,
        lifted: CGRect,
        edge: DockEdge,
        screen: CGRect?,
        tileSize: CGFloat,
        wasOut: Bool
    ) -> Bool {
        let limit = (wasOut ? returnDistance : leaveDistance) * tileSize
        return distance(from: pointer, to: reach(of: dock.union(lifted), edge: edge, screen: screen)) > limit
    }

    /// The dock plus the gap to its display edge: a pointer pushed against the
    /// edge is still at the dock.
    private static func reach(of dock: CGRect, edge: DockEdge, screen: CGRect?) -> CGRect {
        guard let screen else { return dock }
        let edgeStrip = switch edge {
        case .bottom: CGRect(x: dock.minX, y: screen.minY, width: dock.width, height: 0)
        case .top: CGRect(x: dock.minX, y: screen.maxY, width: dock.width, height: 0)
        case .left: CGRect(x: screen.minX, y: dock.minY, width: 0, height: dock.height)
        case .right: CGRect(x: screen.maxX, y: dock.minY, width: 0, height: dock.height)
        }
        return dock.union(edgeStrip)
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        hypot(
            max(rect.minX - point.x, 0, point.x - rect.maxX),
            max(rect.minY - point.y, 0, point.y - rect.maxY)
        )
    }
}

/// What letting go of a tile away from the dock does to it. Follows the tile's
/// own menu: a tile with no "Remove from Dock" there goes back to its place.
nonisolated enum TileDragRemoval: Sendable {
    case unpin
    case forgetRecentApp

    enum Item: Sendable {
        /// Also a folder that is drawn as the one app it has left to show. Only
        /// that app goes.
        case app
        case finder
        case appFolder
        case trash
        case minimizedWindow
        /// Widgets, folders, spacers and the rest.
        case other
    }

    /// - Parameter isSaved: Whether the person put the tile in the dock, as
    ///   opposed to an app that shows up only because it is running.
    static func removal(of item: Item, isSaved: Bool, isRunning: Bool) -> TileDragRemoval? {
        switch item {
        case .finder, .trash, .minimizedWindow, .appFolder: nil
        case .app where !isSaved: isRunning ? nil : .forgetRecentApp
        case .app, .other: isSaved ? .unpin : nil
        }
    }
}
