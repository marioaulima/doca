//
//  DockPlacement.swift
//  Doca
//

import CoreGraphics

/// The display edge a dock hangs from. Magnified icons, popovers and tooltips
/// go the other way.
nonisolated enum DockEdge: String, CaseIterable, Sendable {
    case top
    case left
    case right
    case bottom

    var isVertical: Bool {
        switch self {
        case .left, .right: true
        case .top, .bottom: false
        }
    }
}

/// Where a dock goes on a display. Plain geometry in AppKit's coordinates
/// (origin at the bottom left), so it can be tested without a window.
nonisolated enum DockPlacement {
    /// - Parameters:
    ///   - screen: The whole display. A horizontal dock spans its width, and
    ///     a bottom dock sits on its lower edge.
    ///   - visible: The part of the display a dock may use, from
    ///     `usableFrame`. Keeps a top dock under the menu bar.
    ///   - edgeDistance: Gap to the edge. A dock aligned to a corner keeps
    ///     the same gap to both edges.
    static func origin(
        size: CGSize,
        screen: CGRect,
        visible: CGRect,
        edge: DockEdge,
        alignment: DockAlignment,
        edgeDistance: CGFloat
    ) -> CGPoint {
        let crossAxis: CGFloat = switch edge {
        case .top: visible.maxY - size.height - edgeDistance
        case .bottom: screen.minY + edgeDistance
        case .left: visible.minX + edgeDistance
        case .right: visible.maxX - size.width - edgeDistance
        }

        if edge.isVertical {
            // The y axis points up, so the start (top) of a side dock is at
            // the far end of the range.
            let y: CGFloat = switch alignment {
            case .start: visible.maxY - size.height - edgeDistance
            case .center: visible.minY + (visible.height - size.height) / 2
            case .end: visible.minY + edgeDistance
            }
            return CGPoint(x: crossAxis, y: y)
        }

        let x: CGFloat = switch alignment {
        case .start: screen.minX + edgeDistance
        case .center: screen.minX + (screen.width - size.width) / 2
        case .end: screen.maxX - size.width - edgeDistance
        }
        return CGPoint(x: x, y: crossAxis)
    }

    /// The dock's frame made deeper by the space between it and its edge, or
    /// shallower if `distance` is negative. The side away from the edge stays.
    static func reachingEdge(_ frame: CGRect, edge: DockEdge, distance: CGFloat) -> CGRect {
        switch edge {
        case .top: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height + distance)
        case .bottom: CGRect(x: frame.minX, y: frame.minY - distance, width: frame.width, height: frame.height + distance)
        case .left: CGRect(x: frame.minX - distance, y: frame.minY, width: frame.width + distance, height: frame.height)
        case .right: CGRect(x: frame.minX, y: frame.minY, width: frame.width + distance, height: frame.height)
        }
    }

    /// `visible` without the strip the menu bar can cover. macOS reports no
    /// reserved strip while the menu bar hides itself, but the bar still
    /// slides down over whatever is there.
    ///
    /// - Parameter menuBarHeight: Zero on a display that has no menu bar.
    static func usableFrame(
        screen: CGRect,
        visible: CGRect,
        safeAreaTop: CGFloat,
        menuBarHeight: CGFloat
    ) -> CGRect {
        let top = min(visible.maxY, screen.maxY - max(safeAreaTop, menuBarHeight))
        return CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: max(0, top - visible.minY))
    }

    /// The closest origin that shows the whole dock. A dock longer than
    /// `bounds` is centered on it, so both ends lose the same amount.
    static func clamp(_ origin: CGPoint, size: CGSize, to bounds: CGRect) -> CGPoint {
        func clamp(_ value: CGFloat, length: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
            guard length <= upper - lower else { return (lower + upper - length) / 2 }
            return min(max(value, lower), upper - length)
        }
        return CGPoint(
            x: clamp(origin.x, length: size.width, lower: bounds.minX, upper: bounds.maxX),
            y: clamp(origin.y, length: size.height, lower: bounds.minY, upper: bounds.maxY)
        )
    }

    /// The frame a window really gets when it is asked to take this one. AppKit
    /// keeps windows on whole points: it rounds the origin down and the size up.
    static func windowFrame(_ frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX.rounded(.down),
            y: frame.minY.rounded(.down),
            width: frame.width.rounded(.up),
            height: frame.height.rounded(.up)
        )
    }

    /// The frame of a window that opened beside the dock, such as a preview,
    /// and the space between it and the dock's edge. Such a window can reach
    /// past the end of the dock, and a pointer on its way there from a tile
    /// leaves the dock first.
    ///
    /// - Parameter dock: The dock's window, which goes up to the edge.
    static func way(to window: CGRect, pastDock dock: CGRect, edge: DockEdge) -> CGRect {
        window.union(edge.isVertical
            ? CGRect(x: dock.minX, y: window.minY, width: dock.width, height: window.height)
            : CGRect(x: window.minX, y: dock.minY, width: window.width, height: dock.height))
    }

    // MARK: Autohide

    /// Where a dock waits while hidden: just past its edge of the display.
    static func hiddenOrigin(shown: CGPoint, size: CGSize, screen: CGRect, edge: DockEdge) -> CGPoint {
        switch edge {
        case .top: CGPoint(x: shown.x, y: screen.maxY)
        case .bottom: CGPoint(x: shown.x, y: screen.minY - size.height)
        case .left: CGPoint(x: screen.minX - size.width, y: shown.y)
        case .right: CGPoint(x: screen.maxX, y: shown.y)
        }
    }

    /// Where a dock at its hidden origin stops being seen on the way out, and
    /// starts being seen on the way in.
    ///
    /// - Parameter emptyDepth: How deep the part of the window is that is kept
    ///   free for magnified icons, on the side away from the edge. Sliding it
    ///   past the edge would take time without anything moving on screen.
    static func outOfSightOrigin(hidden: CGPoint, edge: DockEdge, emptyDepth: CGFloat) -> CGPoint {
        switch edge {
        case .top: CGPoint(x: hidden.x, y: hidden.y - emptyDepth)
        case .bottom: CGPoint(x: hidden.x, y: hidden.y + emptyDepth)
        case .left: CGPoint(x: hidden.x + emptyDepth, y: hidden.y)
        case .right: CGPoint(x: hidden.x - emptyDepth, y: hidden.y)
        }
    }

    /// The strip along the display edge that brings a hidden dock back.
    static func revealZone(edge: DockEdge, screen: CGRect, dock: CGRect, thickness: CGFloat) -> CGRect {
        switch edge {
        case .top:
            // One point past the edge: the pointer's highest position is
            // `maxY` itself, which a rect does not contain.
            CGRect(x: dock.minX, y: screen.maxY - thickness, width: dock.width, height: thickness + 1)
        case .bottom:
            CGRect(x: dock.minX, y: screen.minY, width: dock.width, height: thickness)
        case .left:
            CGRect(x: screen.minX, y: dock.minY, width: thickness, height: dock.height)
        case .right:
            CGRect(x: screen.maxX - thickness, y: dock.minY, width: thickness, height: dock.height)
        }
    }

    // MARK: Floating

    /// The edge a floating dock acts as if it hung from: the nearest one
    /// across its length, so icons and popovers open toward the larger side.
    static func growthEdge(center: CGPoint, isVertical: Bool, in bounds: CGRect) -> DockEdge {
        if isVertical {
            return center.x <= bounds.midX ? .left : .right
        }
        return center.y <= bounds.midY ? .bottom : .top
    }

    static func relative(_ point: CGPoint, to screen: CGRect) -> CGPoint {
        CGPoint(x: point.x - screen.minX, y: point.y - screen.minY)
    }

    static func absolute(_ point: CGPoint, in screen: CGRect) -> CGPoint {
        CGPoint(x: point.x + screen.minX, y: point.y + screen.minY)
    }
}
