//
//  DockHeadroom.swift
//  Doca
//

import CoreGraphics

/// The empty part of a dock's window, on the side away from its edge. Icons
/// reach into it for a while. The rest of the time clicks go through it.
nonisolated struct DockHeadroom: Equatable, Sendable {
    /// For the largest magnified icon.
    let magnification: CGFloat
    /// Past that one, for an icon that hops while its app starts. On whole
    /// points, like the window.
    let hop: CGFloat

    var depth: CGFloat { magnification + hop }

    /// - Parameters:
    ///   - tileSize: The size icons are drawn at when nothing is magnified.
    ///   - magnifiedSize: Nil when they do not grow.
    init(tileSize: CGFloat, magnifiedSize: CGFloat?) {
        let largest = max(tileSize, magnifiedSize ?? 0)
        magnification = largest - tileSize
        hop = Self.hopHeight(iconSize: largest).rounded(.up)
    }

    /// How high an icon of this size hops, about as high as in the system Dock.
    static func hopHeight(iconSize: CGFloat) -> CGFloat {
        iconSize * 0.4
    }

    /// The frame `window` would have without room for hops. What sits beside
    /// the dock keeps clear of magnified icons, but not of a hop.
    func withoutHop(_ window: CGRect, edge: DockEdge) -> CGRect {
        var frame = window
        switch edge {
        case .bottom: frame.size.height -= hop
        case .left: frame.size.width -= hop
        case .top:
            frame.origin.y += hop
            frame.size.height -= hop
        case .right:
            frame.origin.x += hop
            frame.size.width -= hop
        }
        return frame
    }
}
