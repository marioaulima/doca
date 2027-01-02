//
//  TileDropSlotTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct TileDropSlotTests {
    /// Finder 0–50, three pinned tiles, the running divider 200–220, one
    /// running tile, the trailing divider 270–290, the Trash.
    private static let row = TileDropSlot.Row(
        pinned: [50...100, 100...150, 150...200],
        trailing: [290...340],
        pinnedLimit: 280,
        trailingStart: 280,
        reach: -50...390
    )

    private static func landing(
        _ position: CGFloat,
        in row: TileDropSlot.Row = row,
        pinned: Bool = true,
        trailing: Bool = false
    ) -> TileDropSlot? {
        TileDropSlot.landing(at: position, in: row, acceptsPinned: pinned, acceptsTrailing: trailing)
    }

    @Test(arguments: [
        (60, 0), (74, 0), (76, 1), (124, 1), (126, 2), (174, 2), (176, 3),
    ] as [(CGFloat, Int)])
    func landsBeforeTheTileWhoseMiddleIsAhead(position: CGFloat, index: Int) {
        #expect(Self.landing(position) == TileDropSlot(section: .pinned, index: index))
    }

    @Test func bothEndsTakeTheTile() {
        // Over Finder, and a little past the dock's first icon.
        #expect(Self.landing(10) == TileDropSlot(section: .pinned, index: 0))
        #expect(Self.landing(-40) == TileDropSlot(section: .pinned, index: 0))
        // Over the divider and the running apps, which come after the pinned ones.
        #expect(Self.landing(210) == TileDropSlot(section: .pinned, index: 3))
        #expect(Self.landing(260) == TileDropSlot(section: .pinned, index: 3))
    }

    @Test func farPastTheRowIsNowhere() {
        #expect(Self.landing(-60) == nil)
        #expect(Self.landing(400, trailing: true) == nil)
    }

    @Test func anAppDoesNotGoBesideTheTrash() {
        #expect(Self.landing(300) == nil)
    }

    /// A running app is pinned only once it crosses the divider, or moving it
    /// a little inside its own section would pin it.
    @Test func aRunningAppHasToReachThePinnedOnes() {
        var row = Self.row
        row.pinnedLimit = 220
        #expect(Self.landing(230, in: row) == nil)
        #expect(Self.landing(215, in: row) == TileDropSlot(section: .pinned, index: 3))
    }

    @Test func anEmptyPinnedSectionStillTakesATile() {
        let row = TileDropSlot.Row(
            pinned: [], trailing: [120...170], pinnedLimit: 110, trailingStart: 110, reach: -50...220
        )
        for position in [-10, 25, 60, 100] as [CGFloat] {
            #expect(Self.landing(position, in: row) == TileDropSlot(section: .pinned, index: 0))
        }
    }

    @Test func aWidgetGoesToTheSideOfTheDividerItIsOn() {
        #expect(Self.landing(275, trailing: true) == TileDropSlot(section: .pinned, index: 3))
        #expect(Self.landing(285, trailing: true) == TileDropSlot(section: .trailing, index: 0))
        #expect(Self.landing(330, trailing: true) == TileDropSlot(section: .trailing, index: 1))
    }

    @Test func anEmptyTrailingSectionStillTakesAWidget() {
        var row = Self.row
        row.trailing = []
        #expect(Self.landing(300, in: row, trailing: true) == TileDropSlot(section: .trailing, index: 0))
    }

    /// The gap moves the tiles after it, and the pointer must not fall out of
    /// the slot it just opened.
    @Test(arguments: [60, 76, 100, 126, 150, 176, 199] as [CGFloat])
    func openingTheGapDoesNotChangeTheAnswer(position: CGFloat) throws {
        let slot = try #require(Self.landing(position))
        var opened = Self.row
        opened.pinned = Self.row.pinned.enumerated().map { index, span in
            guard let span else { return nil }
            // A centered dock grows by half a tile to each side.
            let shift: CGFloat = index < slot.index ? -25 : 25
            return span.lowerBound + shift...span.upperBound + shift
        }
        #expect(Self.landing(position, in: opened) == slot)
    }

    /// The pointer can skip several places between two events, and then stop on
    /// a tile. That one must not move away.
    @Test(arguments: [
        (0, 2), (2, 2), (3, 3), (5, 3), (nil, 3),
    ] as [(Int?, Int)])
    func theGapCatchesUpWithoutMovingTheTileUnderThePointer(gap: Int?, expected: Int) {
        #expect(TileDropSlot.index(beside: 2, from: gap) == expected)
    }

    @Test func aTileWithoutAFrameIsSkipped() {
        var row = Self.row
        row.pinned[0] = nil
        #expect(Self.landing(60, in: row) == TileDropSlot(section: .pinned, index: 1))
    }

    @Test(arguments: [
        (0, 0), (1, 1), (2, 3), (3, 4), (9, 4),
    ])
    func theGapCountsOnlyTilesThatAreShown(index: Int, offset: Int) {
        // The third tile is the one being dragged.
        let isShown = [true, true, false, true]
        #expect(TileDropSlot.offset(ofIndex: index, isShown: isShown) == offset)
    }
}
