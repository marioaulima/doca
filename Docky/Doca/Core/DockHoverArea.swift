//
//  DockHoverArea.swift
//  Doca
//

import CoreGraphics

/// The area where the pointer counts as being on the dock.
///
/// The dock's window is much larger than the dock: it spans the display and
/// leaves room for magnified icons. Most of it is empty, and a pointer there
/// has left the dock. Plain geometry in the dock view's coordinates (origin at
/// the top left), so it can be tested without a window.
nonisolated struct DockHoverArea: Equatable, Sendable {
    var edge: DockEdge
    /// The dock itself, as long as it is drawn right now.
    var dock: CGRect
    /// Every icon as it is drawn right now. Only a magnified one reaches past
    /// the dock.
    var tiles: [CGRect] = []
    /// Empty space between the dock and the edge of the display. The pointer
    /// crosses it on the way from the edge to the dock.
    var edgeReach: CGFloat = 0
    /// How far something that belongs to the dock extends past it, on the side
    /// away from the edge.
    var awayReach: CGFloat = 0
    /// Forgives a pointer that overshoots by a few points.
    var margin: CGFloat = 6

    func contains(_ point: CGPoint) -> Bool {
        guard !dock.isEmpty else { return false }
        let body = Self.grown(
            dock,
            edge: edge,
            toEdge: max(margin, edgeReach + 1),
            away: max(margin, awayReach),
            sideways: margin
        )
        if body.contains(point) { return true }

        return tiles.contains { tile in
            // A tile scrolled out of view still has a frame, past the end of
            // the dock.
            let visible = edge.isVertical
                ? tile.intersection(CGRect(x: tile.minX, y: dock.minY, width: tile.width, height: dock.height))
                : tile.intersection(CGRect(x: dock.minX, y: tile.minY, width: dock.width, height: tile.height))
            return !visible.isEmpty && visible.insetBy(dx: -margin, dy: -margin).contains(point)
        }
    }

    /// Where the dock is drawn inside its canvas: against its edge, aligned
    /// along it, and longer while icons are magnified.
    ///
    /// - Parameters:
    ///   - growth: How much longer magnification makes it right now.
    ///   - offset: How far magnification moves its center along the axis.
    static func dockFrame(
        canvas: CGRect,
        size: CGSize,
        edge: DockEdge,
        alignment: DockAlignment,
        growth: CGFloat = 0,
        offset: CGFloat = 0
    ) -> CGRect {
        func start(_ length: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
            switch alignment {
            case .start: lower + offset
            case .center: (lower + upper - length) / 2 + offset
            case .end: upper - length + offset
            }
        }

        if edge.isVertical {
            let length = size.height + growth
            return CGRect(
                x: edge == .left ? canvas.minX : canvas.maxX - size.width,
                y: start(length, lower: canvas.minY, upper: canvas.maxY),
                width: size.width,
                height: length
            )
        }
        let length = size.width + growth
        return CGRect(
            x: start(length, lower: canvas.minX, upper: canvas.maxX),
            y: edge == .top ? canvas.minY : canvas.maxY - size.height,
            width: length,
            height: size.height
        )
    }

    /// The `growth` and `offset` that make `dockFrame` cover a dock drawn at
    /// `row` along its axis.
    static func drawn(
        _ row: CGRect,
        canvas: CGRect,
        size: CGSize,
        edge: DockEdge,
        alignment: DockAlignment
    ) -> (growth: CGFloat, offset: CGFloat) {
        let (lower, upper) = edge.isVertical ? (row.minY, row.maxY) : (row.minX, row.maxX)
        let (start, end) = edge.isVertical ? (canvas.minY, canvas.maxY) : (canvas.minX, canvas.maxX)
        let offset = switch alignment {
        case .start: lower - start
        case .center: (lower + upper - start - end) / 2
        case .end: upper - end
        }
        return (upper - lower - (edge.isVertical ? size.height : size.width), offset)
    }

    private static func grown(
        _ rect: CGRect,
        edge: DockEdge,
        toEdge: CGFloat,
        away: CGFloat,
        sideways: CGFloat
    ) -> CGRect {
        let top, left, bottom, right: CGFloat
        switch edge {
        case .top: (top, left, bottom, right) = (toEdge, sideways, away, sideways)
        case .bottom: (top, left, bottom, right) = (away, sideways, toEdge, sideways)
        case .left: (top, left, bottom, right) = (sideways, toEdge, sideways, away)
        case .right: (top, left, bottom, right) = (sideways, away, sideways, toEdge)
        }
        return CGRect(
            x: rect.minX - left,
            y: rect.minY - top,
            width: rect.width + left + right,
            height: rect.height + top + bottom
        )
    }
}
