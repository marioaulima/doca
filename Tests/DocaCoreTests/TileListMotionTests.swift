//
//  TileListMotionTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct TileListMotionTests {
    private typealias Item = TileListMotion.Item
    private static let end = TileListMotion.duration
    private static let half = TileListMotion.duration / 2

    private static func items(_ ids: String...) -> [Item] {
        ids.map { Item(id: $0, isGap: $0.hasPrefix("gap"), isCollapsed: false) }
    }

    private static func collapsed(_ id: String) -> Item {
        Item(id: id, isGap: false, isCollapsed: true)
    }

    /// An app that is open, or kept in the dock.
    private static func app(_ id: String) -> Item {
        Item(id: id, isGap: false, isCollapsed: false, app: String(id.drop { $0 != ":" }))
    }

    private static func started(_ items: [Item]) -> TileListMotion {
        var motion = TileListMotion()
        motion.update(to: items, at: -10, animated: true)
        return motion
    }

    /// How many tiles' worth of room the row takes.
    private static func length(_ motion: TileListMotion, at time: Double) -> CGFloat {
        motion.order.reduce(0) { $0 + motion.presence(of: $1, at: time) }
    }

    @Test func theFirstListAppearsAtOnce() {
        let motion = Self.started(Self.items("a", "b"))
        #expect(motion.presence(of: "a", at: -10) == 1)
        #expect(!motion.isMoving(at: -10))
    }

    @Test func aRemovedTileClosesWhereItWas() {
        var motion = Self.started(Self.items("a", "b", "c"))
        let movedRoom = motion.update(to: Self.items("a", "c"), at: 0, animated: true)
        #expect(movedRoom)
        #expect(motion.order == ["a", "b", "c"])
        #expect(motion.isLeaving("b"))
        #expect(motion.presence(of: "b", at: 0) == 1)
        #expect(motion.presence(of: "b", at: Self.half) == 0.5)
        #expect(motion.presence(of: "b", at: Self.end) == 0)
        #expect(motion.presence(of: "c", at: Self.half) == 1)

        let isGoneHalfway = motion.removeDeparted(at: Self.half)
        let isGone = motion.removeDeparted(at: Self.end)
        #expect(!isGoneHalfway)
        #expect(isGone)
        #expect(motion.order == ["a", "c"])
        #expect(!motion.isMoving(at: Self.end))
    }

    @Test func aNewTileOpensInReverse() {
        var motion = Self.started(Self.items("a", "c"))
        motion.update(to: Self.items("a", "b", "c"), at: 0, animated: true)
        #expect(motion.order == ["a", "b", "c"])
        #expect(motion.presence(of: "b", at: 0) == 0)
        #expect(motion.presence(of: "b", at: Self.half) == 0.5)
        #expect(motion.presence(of: "b", at: Self.end) == 1)
    }

    @Test func aTileThatComesBackTurnsAroundFromWhereItWas() {
        var motion = Self.started(Self.items("a", "b"))
        motion.update(to: Self.items("a"), at: 0, animated: true)
        motion.update(to: Self.items("a", "b"), at: Self.half, animated: true)
        #expect(!motion.isLeaving("b"))
        #expect(motion.presence(of: "b", at: Self.half) == 0.5)
        #expect(motion.presence(of: "b", at: Self.half + Self.end) == 1)
    }

    @Test func anotherChangeDoesNotDisturbOneUnderWay() {
        var motion = Self.started(Self.items("a", "b", "c"))
        motion.update(to: Self.items("b", "c"), at: 0, animated: true)
        motion.update(to: Self.items("b"), at: Self.half, animated: true)
        #expect(motion.order == ["a", "b", "c"])
        #expect(motion.presence(of: "a", at: Self.end) == 0)
        #expect(motion.presence(of: "c", at: Self.end) == 0.5)
    }

    @Test func aPlainReorderMovesNoRoom() {
        var motion = Self.started(Self.items("a", "b", "c"))
        let movedRoom = motion.update(to: Self.items("c", "a", "b"), at: 0, animated: true)
        #expect(!movedRoom)
        #expect(motion.order == ["c", "a", "b"])
        #expect(!motion.isMoving(at: 0))
    }

    @Test func reduceMotionSkipsToTheEnd() {
        var motion = Self.started(Self.items("a", "b"))
        motion.update(to: Self.items("a", "c"), at: 0, animated: false)
        #expect(motion.order == ["a", "c"])
        #expect(motion.presence(of: "c", at: 0) == 1)
        #expect(!motion.isMoving(at: 0))
    }

    // MARK: Running and pinned

    /// "Keep in Dock", which only gives the app another tile.
    @Test func anAppThatIsKeptStaysPut() {
        var motion = Self.started(Self.items("a") + [Self.app("running:x")] + Self.items("b"))
        motion.update(to: Self.items("a") + [Self.app("pinned:x")] + Self.items("b"), at: 0, animated: true)
        #expect(motion.order == ["a", "pinned:x", "b"])
        #expect(motion.presence(of: "pinned:x", at: 0) == 1)
        #expect(!motion.isMoving(at: 0))
    }

    @Test func anAppThatIsNoLongerKeptStaysPut() {
        var motion = Self.started(Self.items("a") + [Self.app("pinned:x")] + Self.items("b"))
        motion.update(to: Self.items("a") + [Self.app("running:x")] + Self.items("b"), at: 0, animated: true)
        #expect(motion.order == ["a", "running:x", "b"])
        #expect(motion.presence(of: "running:x", at: 0) == 1)
        #expect(!motion.isMoving(at: 0))
    }

    /// The divider before the running apps goes with the last of them.
    @Test func onlyTheDividerClosesWhenTheLastRunningAppIsKept() {
        var motion = Self.started(Self.items("a", "divider") + [Self.app("running:x")] + Self.items("b"))
        motion.update(to: Self.items("a") + [Self.app("pinned:x")] + Self.items("b"), at: 0, animated: true)
        #expect(motion.order == ["a", "divider", "pinned:x", "b"])
        #expect(motion.presence(of: "pinned:x", at: 0) == 1)
        #expect(motion.presence(of: "divider", at: Self.half) == 0.5)
    }

    @Test func onlyTheDividerOpensWhenTheFirstRunningAppComesBack() {
        var motion = Self.started(Self.items("a") + [Self.app("pinned:x")] + Self.items("b"))
        motion.update(to: Self.items("a", "divider") + [Self.app("running:x")] + Self.items("b"), at: 0, animated: true)
        #expect(motion.order == ["a", "divider", "running:x", "b"])
        #expect(motion.presence(of: "running:x", at: 0) == 1)
        #expect(motion.presence(of: "divider", at: 0) == 0)
        #expect(motion.presence(of: "divider", at: Self.half) == 0.5)
    }

    @Test func anAppThatMovesClosesThereAndOpensHere() {
        var motion = Self.started(Self.items("a", "b") + [Self.app("running:x")])
        motion.update(to: Self.items("a") + [Self.app("pinned:x")] + Self.items("b"), at: 0, animated: true)
        #expect(motion.order == ["a", "pinned:x", "b", "running:x"])
        #expect(motion.presence(of: "pinned:x", at: Self.half) == 0.5)
        #expect(motion.presence(of: "running:x", at: Self.half) == 0.5)
    }

    @Test func anotherAppInTheSamePlaceOpensAsUsual() {
        var motion = Self.started(Self.items("a") + [Self.app("running:x")])
        motion.update(to: Self.items("a") + [Self.app("pinned:y")], at: 0, animated: true)
        #expect(motion.presence(of: "pinned:y", at: 0) == 0)
        #expect(motion.presence(of: "running:x", at: 0) == 1)
    }

    // MARK: Gaps

    @Test func liftingATileLeavesAGapOfTheSameSize() {
        var motion = Self.started(Self.items("a", "b", "c"))
        motion.update(
            to: Self.items("a") + [Self.collapsed("b")] + Self.items("gap:1", "c"), at: 0, animated: true
        )
        #expect(motion.presence(of: "b", at: 0) == 0)
        #expect(motion.presence(of: "gap:1", at: 0) == 1)
        #expect(!motion.isMoving(at: 0))
    }

    /// A running app held over the end of the pinned ones, next to its own place.
    @Test func aGapThatOnlyChangesItsNameStaysPut() {
        var motion = Self.started(Self.items("a") + [Self.collapsed("x")] + Self.items("gap:home", "b"))
        motion.update(to: Self.items("a", "gap:1") + [Self.collapsed("x")] + Self.items("b"), at: 0, animated: true)
        #expect(motion.presence(of: "gap:1", at: 0) == 1)
        #expect(motion.order == ["a", "gap:1", "x", "b"])
        #expect(!motion.isMoving(at: 0))
    }

    @Test func movingTheGapKeepsTheLengthOfTheRow() {
        var motion = Self.started(Self.items("a") + [Self.collapsed("x")] + Self.items("gap:1", "b", "c"))
        motion.update(to: Self.items("a") + [Self.collapsed("x")] + Self.items("b", "gap:2", "c"), at: 0, animated: true)
        for step in 0...10 {
            #expect(abs(Self.length(motion, at: Self.end * Double(step) / 10) - 4) < 0.0001)
        }
        // A second move before the first one is over.
        motion.update(to: Self.items("a") + [Self.collapsed("x")] + Self.items("b", "c", "gap:3"), at: 0.1, animated: true)
        for step in 0...10 {
            #expect(abs(Self.length(motion, at: 0.1 + Self.end * Double(step) / 10) - 4) < 0.0001)
        }
    }

    @Test func aDroppedTileTakesTheGapWithoutMotion() {
        var motion = Self.started(Self.items("a") + [Self.collapsed("x")] + Self.items("b", "gap:2", "c"))
        motion.update(to: Self.items("a", "b", "x", "c"), at: 0, animated: true)
        #expect(motion.presence(of: "x", at: 0) == 1)
        #expect(motion.order == ["a", "b", "x", "c"])
        #expect(!motion.isMoving(at: 0))
    }

    /// A running app gets another identity once it is pinned.
    @Test func aPinnedAppTakesTheGapAndItsOldTileIsGone() {
        var motion = Self.started(Self.items("a", "gap:1", "b", "divider") + [Self.collapsed("running:x")])
        motion.update(to: Self.items("a", "pinned:x", "b"), at: 0, animated: true)
        #expect(motion.presence(of: "pinned:x", at: 0) == 1)
        // The divider had nothing after it any more, so it closes as usual.
        #expect(motion.order == ["a", "pinned:x", "b", "divider"])
        #expect(motion.presence(of: "divider", at: Self.half) == 0.5)
    }

    /// The only open app, dropped behind the last one that is kept. The divider
    /// before it leaves at the same time.
    @Test func aDropBesideATileThatLeavesTakesTheGap() {
        var motion = Self.started(Self.items("a", "gap:1", "divider") + [Self.collapsed("running:x")] + Self.items("b"))
        motion.update(to: Self.items("a", "pinned:x", "b"), at: 0, animated: true)
        #expect(motion.order == ["a", "pinned:x", "divider", "b"])
        #expect(motion.presence(of: "pinned:x", at: 0) == 1)
        #expect(motion.presence(of: "divider", at: Self.half) == 0.5)
    }

    @Test func aDropBeforeTheGapIsOpenGoesOnOpening() {
        var motion = Self.started(Self.items("a", "b"))
        motion.update(to: Self.items("a", "gap:1", "b"), at: 0, animated: true)
        motion.update(to: Self.items("a", "pinned:x", "b"), at: Self.half, animated: true)
        #expect(motion.order == ["a", "pinned:x", "b"])
        #expect(motion.presence(of: "pinned:x", at: Self.half) == 0.5)
        #expect(motion.presence(of: "pinned:x", at: Self.half + Self.end) == 1)
    }

    /// A cancelled drag: the tile is not where the gap is, so both move.
    @Test func aCancelledDragClosesTheGapAndReopensTheOldPlace() {
        var motion = Self.started([Self.collapsed("x")] + Self.items("a", "b", "gap:2"))
        motion.update(to: Self.items("x", "a", "b"), at: 0, animated: true)
        #expect(motion.presence(of: "x", at: 0) == 0)
        #expect(motion.presence(of: "gap:2", at: 0) == 1)
        #expect(abs(Self.length(motion, at: 0.1) - 3) < 0.0001)
    }

    /// An app dropped on another one makes a folder. It takes the other one's
    /// place, and the place held open beside it closes.
    @Test(arguments: [true, false])
    func aNewFolderTakesThePlaceOfTheAppItWasMadeFrom(isGapBefore: Bool) {
        func app(_ id: String) -> TileListMotion.Item {
            TileListMotion.Item(id: id, isGap: false, isCollapsed: false, app: "app")
        }
        let gap = Self.items("gap:1"), target = [app("pinned:target")]
        var motion = Self.started(
            Self.items("a") + (isGapBefore ? gap + target : target + gap) + Self.items("b") + [Self.collapsed("x")]
        )
        motion.update(to: Self.items("a") + [app("folder")] + Self.items("b"), at: 0, animated: true)
        #expect(motion.presence(of: "folder", at: 0) == 1)
        #expect(motion.order == (isGapBefore ? ["a", "gap:1", "folder", "b"] : ["a", "folder", "gap:1", "b"]))
        #expect(motion.presence(of: "gap:1", at: 0) == 1)
        #expect(motion.presence(of: "gap:1", at: Self.half) == 0.5)
    }

    /// An open app dragged out of its folder. Its tile beside the folder goes,
    /// and the one it gets opens in the place held for it.
    @Test func anAppDraggedOutOfItsFolderLandsInItsGap() {
        func app(_ id: String, isGap: Bool = false) -> TileListMotion.Item {
            TileListMotion.Item(id: id, isGap: isGap, isCollapsed: false, app: "x")
        }
        var motion = Self.started(
            Self.items("folder") + [app("folder-running:x")] + Self.items("a") + [app("gap:1", isGap: true)] + Self.items("b")
        )
        motion.update(to: Self.items("folder", "a") + [app("pinned:x")] + Self.items("b"), at: 0, animated: true)
        #expect(motion.presence(of: "pinned:x", at: 0) == 1)
        #expect(motion.order == ["folder", "folder-running:x", "a", "pinned:x", "b"])
        #expect(motion.presence(of: "folder-running:x", at: Self.half) == 0.5)
    }
}
