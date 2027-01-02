//
//  TooltipPlacement.swift
//  Doca
//

import CoreGraphics

/// Where a tile's label goes, in screen coordinates with y growing upward.
nonisolated enum TooltipPlacement {
    /// Apple's Dock cuts long names too. A window title can be a whole sentence.
    static let maximumWidth: CGFloat = 280

    /// Whether a tile of this size is all there. One that opens or closes is
    /// drawn smaller, and a label beside it would slide down over its icon.
    static func isFullSize(_ tile: CGRect, of size: CGSize) -> Bool {
        tile.width >= size.width * 0.9
    }

    static func frame(
        size: CGSize,
        tile: CGRect,
        edge: DockEdge,
        screen: CGRect,
        gap: CGFloat = 8,
        margin: CGFloat = 6
    ) -> CGRect {
        var origin = switch edge {
        case .bottom: CGPoint(x: tile.midX - size.width / 2, y: tile.maxY + gap)
        case .top: CGPoint(x: tile.midX - size.width / 2, y: tile.minY - gap - size.height)
        case .left: CGPoint(x: tile.maxX + gap, y: tile.midY - size.height / 2)
        case .right: CGPoint(x: tile.minX - gap - size.width, y: tile.midY - size.height / 2)
        }
        let limits = screen.insetBy(dx: margin, dy: margin)
        origin.x = max(limits.minX, min(origin.x, limits.maxX - size.width))
        origin.y = max(limits.minY, min(origin.y, limits.maxY - size.height))
        return CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
    }
}
