import CoreGraphics
import Testing
@testable import DocaCore

struct FolderJoinTests {
    @Test func aFolderAnnouncesTheAppOnlyOnceADropWouldPutItIn() {
        let waiting = FolderJoin(phase: .waiting, apps: ["c"])
        #expect(waiting.shown(after: ["a", "b"]) == ["a", "b"])
        #expect(!waiting.isAnnounced("c"))

        let ready = FolderJoin(phase: .ready, apps: ["c"])
        #expect(ready.shown(after: ["a", "b"]) == ["a", "b", "c"])
        #expect(ready.isAnnounced("c"))
        #expect(!ready.isAnnounced("a"))
    }

    /// The folder already holds the app when the icon flies in, and must not
    /// change under it.
    @Test func theDropChangesNothingInTheFolder() {
        let ready = FolderJoin(phase: .ready, apps: ["c"]).shown(after: ["a", "b"])
        let receiving = FolderJoin(phase: .receiving, apps: ["c"])
        #expect(receiving.shown(after: ready) == ready)
        #expect(receiving.isAnnounced("c"))
    }

    @Test func theDraggedIconMakesRoomForTheFolder() {
        let scales = [nil, FolderJoin.Phase.waiting, .ready].map(FolderJoin.draggedScale)
        #expect(scales == scales.sorted(by: >))
        #expect(scales.first == 1)
    }

    @Test func appsFillTheGridRowByRow() throws {
        let grid = FolderGrid(size: 100, isCircular: false)
        #expect(grid.offset(of: 0) == CGSize(width: -21, height: -21))
        #expect(grid.offset(of: 1) == CGSize(width: 21, height: -21))
        #expect(grid.offset(of: 2) == CGSize(width: -21, height: 21))
        #expect(grid.offset(of: 3) == CGSize(width: 21, height: 21))
        #expect(grid.offset(of: 4) == nil)

        let circles = FolderGrid(size: 100, isCircular: true)
        #expect(circles.offset(of: 3) == CGSize(width: 18, height: 18))
        #expect(circles.iconExtent == 30)
        #expect(grid.iconExtent == grid.side)
    }
}
