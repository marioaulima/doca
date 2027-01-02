//
//  DockTileRow.swift
//  Doca
//

import CoreGraphics

/// The tiles of a dock, to find the one that a point belongs to.
///
/// The tiles end a little before the edge of the display, and the pointer
/// stops at that edge, past them. So every tile also owns the space between it
/// and the edge. Hover, clicks and drags all ask here, or the same place could
/// light up one tile and open none. Plain geometry in the dock view's
/// coordinates (origin at the top left), so it can be tested without a window.
nonisolated struct DockTileRow: Equatable, Sendable {
    var edge: DockEdge
    /// Every tile as it is drawn right now.
    var tiles: [String: CGRect]

    func tile(at point: CGPoint) -> String? {
        let point = movedOntoTiles(point)
        return tiles
            .filter { $0.value.contains(point) }
            .min { abs(middle($0.value) - along(point)) < abs(middle($1.value) - along(point)) }?
            .key
    }

    /// The point itself, unless it is between the tiles and the edge. Then it
    /// is the closest one on the tiles.
    func movedOntoTiles(_ point: CGPoint) -> CGPoint {
        let drawn = tiles.values.filter { $0.width >= 1 && $0.height >= 1 }
        guard let nearest = drawn.min(by: { distance(to: $0, from: point) < distance(to: $1, from: point) }) else {
            return point
        }
        let inside = nearest.insetBy(dx: 0.5, dy: 0.5)
        var moved = point
        switch edge {
        case .top where point.y < nearest.minY: moved.y = inside.minY
        case .bottom where point.y >= nearest.maxY: moved.y = inside.maxY
        case .left where point.x < nearest.minX: moved.x = inside.minX
        case .right where point.x >= nearest.maxX: moved.x = inside.maxX
        default: return point
        }
        // In the space between two tiles, and not past the last one.
        guard distance(to: nearest, from: point) > 0,
              drawn.contains(where: { middle($0) < along(point) }),
              drawn.contains(where: { middle($0) > along(point) }) else { return moved }
        if edge.isVertical {
            moved.y = min(max(point.y, inside.minY), inside.maxY)
        } else {
            moved.x = min(max(point.x, inside.minX), inside.maxX)
        }
        return moved
    }

    private func along(_ point: CGPoint) -> CGFloat {
        edge.isVertical ? point.y : point.x
    }

    private func middle(_ tile: CGRect) -> CGFloat {
        edge.isVertical ? tile.midY : tile.midX
    }

    /// Along the dock. Zero anywhere beside the tile.
    private func distance(to tile: CGRect, from point: CGPoint) -> CGFloat {
        let (start, end) = edge.isVertical ? (tile.minY, tile.maxY) : (tile.minX, tile.maxX)
        return max(start - along(point), along(point) - end, 0)
    }
}
