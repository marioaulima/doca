//
//  MagnificationGrowth.swift
//  Doca
//

import CoreGraphics

/// Which way a dock gets longer while its icons are magnified. A dock in a
/// corner, or a floating one close to the side of the display, has to grow
/// toward the free side or its last icons would leave the display.
nonisolated enum MagnificationGrowth: Equatable, Sendable {
    /// Evenly, to both ends.
    case centered
    /// The leading end (left, or top on a side dock) stays put.
    case fromLeading
    /// The trailing end stays put.
    case fromTrailing
    /// Evenly, until one end has used up its room.
    case bounded(leading: CGFloat, trailing: CGFloat)

    /// Growth for a floating dock with this much free display past each end.
    static func floating(leadingRoom: CGFloat, trailingRoom: CGFloat, maximumGrowth: CGFloat) -> Self {
        min(leadingRoom, trailingRoom) >= maximumGrowth / 2
            ? .centered
            : .bounded(leading: max(0, leadingRoom), trailing: max(0, trailingRoom))
    }

    /// How far the leading end moves once the dock is `growth` longer.
    func leadingShift(growth: CGFloat) -> CGFloat {
        switch self {
        case .centered:
            return -growth / 2
        case .fromLeading:
            return 0
        case .fromTrailing:
            return -growth
        case .bounded(let leading, let trailing):
            return max(min(-growth / 2, trailing - growth), -leading)
        }
    }

    /// The resting position whose magnified drawing ends up under the
    /// pointer. When the dock grows to one side, everything past the fixed
    /// end is drawn away from where it rests. Magnifying around the raw
    /// pointer position would then enlarge a neighbor of the icon that is
    /// actually under the pointer.
    ///
    /// - Parameter drawnPosition: Where a resting position is drawn when the
    ///   dock is magnified around it. Must not decrease.
    static func restPosition(
        pointer: CGFloat,
        restLength: CGFloat,
        drawnPosition: (CGFloat) -> CGFloat
    ) -> CGFloat {
        let start = drawnPosition(0)
        if pointer <= start { return pointer - start }
        let end = drawnPosition(restLength)
        if pointer >= end { return restLength + pointer - end }

        var lower: CGFloat = 0
        var upper = restLength
        while upper - lower > 0.1 {
            let middle = (lower + upper) / 2
            if drawnPosition(middle) < pointer {
                lower = middle
            } else {
                upper = middle
            }
        }
        return (lower + upper) / 2
    }
}
