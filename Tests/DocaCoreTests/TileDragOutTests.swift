//
//  TileDragOutTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct TileDragOutTests {
    private static let tileSize: CGFloat = 50
    /// A second display, so nothing here can rely on an origin at zero.
    private static let screen = CGRect(x: 1000, y: -200, width: 1600, height: 900)

    /// A dock 10 points off its edge.
    private static func dock(_ edge: DockEdge) -> CGRect {
        switch edge {
        case .bottom: CGRect(x: 1500, y: -190, width: 600, height: 60)
        case .top: CGRect(x: 1500, y: 630, width: 600, height: 60)
        case .left: CGRect(x: 1010, y: 0, width: 60, height: 500)
        case .right: CGRect(x: 2530, y: 0, width: 60, height: 500)
        }
    }

    /// The point `distance` away from the dock, toward the middle of the screen.
    private static func inward(_ distance: CGFloat, from edge: DockEdge) -> CGPoint {
        let dock = dock(edge)
        return switch edge {
        case .bottom: CGPoint(x: dock.midX, y: dock.maxY + distance)
        case .top: CGPoint(x: dock.midX, y: dock.minY - distance)
        case .left: CGPoint(x: dock.maxX + distance, y: dock.midY)
        case .right: CGPoint(x: dock.minX - distance, y: dock.midY)
        }
    }

    private static func isOut(
        _ pointer: CGPoint,
        edge: DockEdge,
        screen: CGRect? = screen,
        wasOut: Bool = false
    ) -> Bool {
        TileDragOut.isOut(
            pointer: pointer, dock: dock(edge), lifted: .null, edge: edge, screen: screen,
            tileSize: tileSize, wasOut: wasOut
        )
    }

    @Test(arguments: DockEdge.allCases)
    func leavesAfterOneAndAHalfTiles(edge: DockEdge) {
        #expect(!Self.isOut(Self.inward(-30, from: edge), edge: edge))
        #expect(!Self.isOut(Self.inward(74, from: edge), edge: edge))
        #expect(Self.isOut(Self.inward(76, from: edge), edge: edge))
    }

    @Test(arguments: DockEdge.allCases)
    func comesBackOnlyWhenClearlyCloser(edge: DockEdge) {
        #expect(Self.isOut(Self.inward(70, from: edge), edge: edge, wasOut: true))
        #expect(!Self.isOut(Self.inward(55, from: edge), edge: edge, wasOut: true))
    }

    @Test func leavesPastTheEndsOfTheDockToo() {
        let dock = Self.dock(.bottom)
        #expect(!Self.isOut(CGPoint(x: dock.maxX + 70, y: dock.midY), edge: .bottom))
        #expect(Self.isOut(CGPoint(x: dock.maxX + 80, y: dock.midY), edge: .bottom))
        #expect(Self.isOut(CGPoint(x: dock.minX - 80, y: dock.midY), edge: .bottom))
    }

    /// A wide gap between the dock and its edge is still the dock's side.
    @Test func theGapToTheScreenEdgeIsNotOutside() {
        let raised = CGRect(x: 1500, y: 0, width: 600, height: 60)
        let atTheEdge = CGPoint(x: 1800, y: -200)
        #expect(!TileDragOut.isOut(
            pointer: atTheEdge, dock: raised, lifted: .null, edge: .bottom, screen: Self.screen,
            tileSize: 50, wasOut: false
        ))
        // A floating dock has no side of its own.
        #expect(TileDragOut.isOut(
            pointer: atTheEdge, dock: raised, lifted: .null, edge: .bottom, screen: nil,
            tileSize: 50, wasOut: false
        ))
    }

    /// Tile size 36 and magnified size 128: the top of the icon is 92 points
    /// above the dock, which is more than one and a half tiles.
    @Test func holdingAMagnifiedIconByItsTopIsNotOutside() {
        let dock = CGRect(x: 1500, y: -200, width: 600, height: 36)
        let icon = CGRect(x: 1700, y: -200, width: 128, height: 128)
        func isOut(_ pointer: CGPoint, lifted: CGRect = icon) -> Bool {
            TileDragOut.isOut(
                pointer: pointer, dock: dock, lifted: lifted, edge: .bottom, screen: Self.screen,
                tileSize: 36, wasOut: false
            )
        }
        let top = CGPoint(x: icon.midX, y: dock.maxY + 92)
        #expect(isOut(top, lifted: .null))
        #expect(!isOut(top))
        // Sliding it along the dock at that height reorders it.
        #expect(!isOut(CGPoint(x: dock.maxX, y: top.y)))
        #expect(!isOut(CGPoint(x: top.x, y: top.y + 50)))
        #expect(isOut(CGPoint(x: top.x, y: top.y + 60)))
    }

    @Test func aDisplayBeyondTheEdgeIsOutside() {
        #expect(Self.isOut(CGPoint(x: 1800, y: -400), edge: .bottom))
        #expect(Self.isOut(CGPoint(x: 800, y: 250), edge: .left))
    }

    @Test(arguments: [
        // Saved in the dock: everything but the Trash and app folders.
        (TileDragRemoval.Item.app, true, false, TileDragRemoval.unpin),
        (.app, true, true, .unpin),
        (.other, true, false, .unpin),
        (.trash, true, false, nil),
        (.appFolder, true, false, nil),
        // Not saved: only a closed app that is still shown as recent.
        (.app, false, false, .forgetRecentApp),
        (.app, false, true, nil),
        (.finder, false, false, nil),
        (.finder, false, true, nil),
        (.minimizedWindow, false, true, nil),
        (.other, false, false, nil),
    ] as [(TileDragRemoval.Item, Bool, Bool, TileDragRemoval?)])
    func removesOnlyWhatTheMenuRemoves(
        item: TileDragRemoval.Item, isSaved: Bool, isRunning: Bool, expected: TileDragRemoval?
    ) {
        #expect(TileDragRemoval.removal(of: item, isSaved: isSaved, isRunning: isRunning) == expected)
    }
}
