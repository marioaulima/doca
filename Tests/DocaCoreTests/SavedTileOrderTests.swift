//
//  SavedTileOrderTests.swift
//  DocaCoreTests
//

import Testing
@testable import DocaCore

struct SavedTileOrderTests {
    private func reordered(_ saved: [String], shown: [String]) -> [String] {
        SavedTileOrder.reordered(saved, shown: shown) { $0 }
    }

    @Test func movesATile() {
        #expect(reordered(["a", "b", "c", "d"], shown: ["d", "a", "b", "c"]) == ["d", "a", "b", "c"])
    }

    @Test func keepsWhatTheDockDoesNotShowInItsPlace() {
        #expect(
            reordered(["a", "hidden", "b", "missing", "folder", "c"], shown: ["c", "a", "b"])
                == ["c", "hidden", "a", "missing", "folder", "b"]
        )
    }

    /// Shelve mode hides it, and it is the last one.
    @Test func keepsAHiddenTrashLast() {
        #expect(reordered(["a", "b", "trash"], shown: ["b", "a"]) == ["b", "a", "trash"])
    }

    /// The store adds a Trash that was never saved before it asks.
    @Test func movesATileInFrontOfAndBehindTheTrash() {
        #expect(reordered(["a", "trash"], shown: ["trash", "a"]) == ["trash", "a"])
        #expect(SavedTileOrder.insertionIndex(1, in: ["trash"], shown: ["trash"]) == 1)
        #expect(SavedTileOrder.insertionIndex(0, in: ["trash"], shown: ["trash"]) == 0)
    }

    @Test func ignoresATileThatIsNotSaved() {
        #expect(reordered(["a", "b"], shown: ["b", "a", "trash"]) == ["b", "a"])
    }

    @Test func neverDropsOrAddsAnItem() {
        #expect(reordered(["a", "b", "c"], shown: ["b"]) == ["a", "b", "c"])
        #expect(reordered(["a", "b", "c"], shown: []) == ["a", "b", "c"])
        #expect(reordered(["a", "a", "b"], shown: ["b", "a"]) == ["b", "a", "a"])
        #expect(reordered(["a", "b"], shown: ["b", "a", "b"]) == ["b", "a"])
    }

    /// The store reorders its own tiles by the same rule, without the items it
    /// found no app for.
    @Test func keepsAListWithoutTheMissingOnesInStep() {
        let saved = ["a", "missing", "b", "finder", "c", "folder", "d"]
        let tiles = ["a", "b", "finder", "c", "d"]
        let shown = ["d", "b", "a", "c"]
        #expect(
            reordered(tiles, shown: shown)
                == reordered(saved, shown: shown).filter(tiles.contains)
        )
    }

    @Test func insertsWhereTheGapIsShown() {
        let saved = ["a", "hidden", "b", "c"]
        let shown = ["a", "b", "c"]
        #expect(SavedTileOrder.insertionIndex(0, in: saved, shown: shown) == 0)
        #expect(SavedTileOrder.insertionIndex(1, in: saved, shown: shown) == 2)
        #expect(SavedTileOrder.insertionIndex(2, in: saved, shown: shown) == 3)
        #expect(SavedTileOrder.insertionIndex(3, in: saved, shown: shown) == 4)
    }

    /// Or it would show up on the far side of the Trash later.
    @Test func insertsAtTheEndBeforeAHiddenTrash() {
        #expect(SavedTileOrder.insertionIndex(1, in: ["a", "trash"], shown: ["a"]) == 1)
        #expect(SavedTileOrder.insertionIndex(0, in: ["trash"], shown: []) == 0)
    }

    @Test func insertsAtTheEndForAnyLargerIndex() {
        #expect(SavedTileOrder.insertionIndex(.max, in: ["a", "b"], shown: ["a", "b"]) == 2)
        #expect(SavedTileOrder.insertionIndex(.max, in: [], shown: []) == 0)
        #expect(SavedTileOrder.insertionIndex(-1, in: ["a", "b"], shown: ["a", "b"]) == 0)
    }

    @Test func insertsBeforeATrashThatIsNotSaved() {
        #expect(SavedTileOrder.insertionIndex(1, in: ["a"], shown: ["a", "trash"]) == 1)
    }
}
