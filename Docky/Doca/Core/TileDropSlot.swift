//
//  TileDropSlot.swift
//  Doca
//

import CoreGraphics

/// The place a dragged tile would land in, which is also where the dock opens
/// a gap for it. Positions run along the dock, from its left or top end.
nonisolated struct TileDropSlot: Equatable, Sendable {
    enum Section: String, Sendable {
        case pinned
        case trailing
    }

    let section: Section
    /// Counted without the dragged tile.
    let index: Int

    struct Row: Sendable {
        /// Where each tile is now. Nil when that is not known, which is the
        /// case for one scrolled out of sight.
        var pinned: [ClosedRange<CGFloat>?]
        var trailing: [ClosedRange<CGFloat>?]
        /// The pinned tiles take everything before this. Running apps come
        /// after them, so a tile held over those lands behind the last one.
        var pinnedLimit: CGFloat
        var trailingStart: CGFloat
        /// The dock, and a little more at both ends.
        var reach: ClosedRange<CGFloat>
    }

    static func landing(
        at position: CGFloat,
        in row: Row,
        acceptsPinned: Bool,
        acceptsTrailing: Bool
    ) -> TileDropSlot? {
        guard row.reach.contains(position) else { return nil }
        if acceptsPinned, position < row.pinnedLimit {
            return TileDropSlot(section: .pinned, index: index(at: position, among: row.pinned))
        }
        if acceptsTrailing, position >= row.trailingStart {
            return TileDropSlot(section: .trailing, index: index(at: position, among: row.trailing))
        }
        return nil
    }

    private static func index(at position: CGFloat, among tiles: [ClosedRange<CGFloat>?]) -> Int {
        tiles.firstIndex { span in
            guard let span else { return false }
            return position < (span.lowerBound + span.upperBound) / 2
        } ?? tiles.count
    }

    /// The place beside a pinned tile that the gap reaches without passing it,
    /// so the tile stays under the pointer.
    /// - Parameter gap: Nil for one that is not among the pinned tiles. What
    ///   comes from there comes from behind them.
    static func index(beside tile: Int, from gap: Int?) -> Int {
        guard let gap, gap <= tile else { return tile + 1 }
        return tile
    }

    /// Where to put the gap in a list that still holds tiles taking no room.
    static func offset(ofIndex index: Int, isShown: [Bool]) -> Int {
        var remaining = index
        for (offset, isShown) in isShown.enumerated() where isShown {
            if remaining == 0 { return offset }
            remaining -= 1
        }
        return isShown.count
    }
}
