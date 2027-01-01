//
//  GalleryPanelPlacement.swift
//  Doca
//

import CoreGraphics

/// Finds the spot for the gallery panel next to the dock. It looks only at
/// where the dock is and how much screen is free around it, so it works for
/// any edge and for a dock floating in the middle of the screen.
nonisolated enum GalleryPanelPlacement {
    static let idealSize = CGSize(width: 900, height: 540)
    /// Below this the panel would be too cramped to use.
    static let minimumSize = CGSize(width: 520, height: 320)
    /// Distance to the dock and to the screen edges.
    static let gap: CGFloat = 12

    /// All rects use AppKit screen coordinates, with the origin at the bottom
    /// left. The result is always inside `visible`. It covers the dock only
    /// when no side has room for a usable panel.
    ///
    /// `current` is where the panel is now, if it is open. A dock that grows
    /// to one side moves its center, and the panel must not slide away from
    /// the pointer each time something is added.
    static func frame(dock: CGRect, visible: CGRect, current: CGRect? = nil) -> CGRect {
        let best = bestFrame(dock: dock, visible: visible)
        guard let current, current.size == best.size, visible.contains(current), !current.intersects(dock) else {
            return best
        }
        let isAtSameDistance = dock.width >= dock.height ? current.minY == best.minY : current.minX == best.minX
        return isAtSameDistance ? current : best
    }

    private static func bestFrame(dock: CGRect, visible: CGRect) -> CGRect {
        let area = visible.insetBy(dx: gap, dy: gap)
        let dock = dock.intersection(visible)
        guard !dock.isNull, !dock.isEmpty else {
            return panel(in: area, near: CGPoint(x: area.midX, y: area.midY))
        }

        let above = CGRect(x: area.minX, y: dock.maxY + gap, width: area.width, height: area.maxY - dock.maxY - gap)
        let below = CGRect(x: area.minX, y: area.minY, width: area.width, height: dock.minY - gap - area.minY)
        let right = CGRect(x: dock.maxX + gap, y: area.minY, width: area.maxX - dock.maxX - gap, height: area.height)
        let left = CGRect(x: area.minX, y: area.minY, width: dock.minX - gap - area.minX, height: area.height)

        // A long dock blocks the sides it runs along, so its long faces are
        // the natural place to open from.
        let candidates = dock.width >= dock.height ? [[above, below], [right, left]] : [[right, left], [above, below]]
        for pair in candidates {
            if let side = pair.filter(hasRoom).max(by: { usableArea($0) < usableArea($1) }) {
                // The edge of the free side that touches the dock is the one
                // the panel should hug.
                return panel(in: side, near: CGPoint(x: dock.midX, y: dock.midY))
            }
        }
        return panel(in: area, near: CGPoint(x: area.midX, y: area.midY))
    }

    /// The largest panel that fits in `side`, as close to `point` as it goes.
    private static func panel(in side: CGRect, near point: CGPoint) -> CGRect {
        let size = CGSize(
            width: max(0, min(idealSize.width, side.width)).rounded(.down),
            height: max(0, min(idealSize.height, side.height)).rounded(.down)
        )
        return CGRect(
            x: min(max(point.x - size.width / 2, side.minX), side.maxX - size.width).rounded(),
            y: min(max(point.y - size.height / 2, side.minY), side.maxY - size.height).rounded(),
            width: size.width,
            height: size.height
        )
    }

    private static func hasRoom(_ side: CGRect) -> Bool {
        // `width` and `height` of a CGRect are never negative, so a side that
        // does not exist has to be caught through its raw size.
        side.size.width >= minimumSize.width && side.size.height >= minimumSize.height
    }

    private static func usableArea(_ side: CGRect) -> CGFloat {
        min(side.width, idealSize.width) * min(side.height, idealSize.height)
    }
}
