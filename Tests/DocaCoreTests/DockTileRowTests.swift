//
//  DockTileRowTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct DockTileRowTests {
    /// How far the tiles end from the docked side of the window.
    private static let reach: CGFloat = 2
    private static let canvas = CGRect(x: 0, y: 0, width: 600, height: 600)

    /// A rect `depth` from the docked side of the window, `along` the dock.
    private static func rect(
        _ edge: DockEdge, along: ClosedRange<CGFloat>, depth: ClosedRange<CGFloat>
    ) -> CGRect {
        let a = point(edge, depth: depth.lowerBound, along: along.lowerBound)
        let b = point(edge, depth: depth.upperBound, along: along.upperBound)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private static func point(_ edge: DockEdge, depth: CGFloat, along: CGFloat) -> CGPoint {
        switch edge {
        case .top: CGPoint(x: along, y: depth)
        case .bottom: CGPoint(x: along, y: canvas.maxY - depth)
        case .left: CGPoint(x: depth, y: along)
        case .right: CGPoint(x: canvas.maxX - depth, y: along)
        }
    }

    /// Three tiles of 72 points that touch, from 100 to 316.
    private static func row(_ edge: DockEdge, reach: CGFloat = reach, spacing: CGFloat = 0) -> DockTileRow {
        func tile(_ index: CGFloat) -> CGRect {
            let start = 100 + index * (72 + spacing)
            return rect(edge, along: start...start + 72, depth: reach...reach + 72)
        }
        return DockTileRow(edge: edge, tiles: ["a": tile(0), "b": tile(1), "c": tile(2)])
    }

    @Test(arguments: DockEdge.allCases)
    func aTileOwnsTheSpaceBetweenItAndTheEdge(edge: DockEdge) {
        let row = Self.row(edge)
        for depth in [0, 0.004, 0.5, 1, 1.9, 2.1, 40, 73] as [CGFloat] {
            #expect(row.tile(at: Self.point(edge, depth: depth, along: 130)) == "a")
            #expect(row.tile(at: Self.point(edge, depth: depth, along: 200)) == "b")
            #expect(row.tile(at: Self.point(edge, depth: depth, along: 300)) == "c")
        }
        #expect(row.tile(at: Self.point(edge, depth: 75, along: 200)) == nil)
    }

    @Test(arguments: DockEdge.allCases)
    func theSpaceCanBeAsDeepAsTheDistanceToTheEdge(edge: DockEdge) {
        let row = Self.row(edge, reach: 42)
        for depth in [0, 20, 41.9, 60] as [CGFloat] {
            #expect(row.tile(at: Self.point(edge, depth: depth, along: 200)) == "b")
        }
    }

    @Test(arguments: DockEdge.allCases)
    func whereTwoTilesMeetThereIsAlwaysOne(edge: DockEdge) {
        let row = Self.row(edge)
        for along in [171.9, 172, 172.1] as [CGFloat] {
            let onTiles = row.tile(at: Self.point(edge, depth: 30, along: along))
            #expect(onTiles == (along < 172 ? "a" : "b"))
            #expect(row.tile(at: Self.point(edge, depth: 0.5, along: along)) == onTiles)
        }
    }

    @Test(arguments: DockEdge.allCases)
    func besideTheEdgeAGapGoesToTheNearestTile(edge: DockEdge) {
        let row = Self.row(edge, spacing: 10)
        #expect(row.tile(at: Self.point(edge, depth: 0.5, along: 175)) == "a")
        #expect(row.tile(at: Self.point(edge, depth: 0.5, along: 180)) == "b")
        // Between the icons themselves there is still nothing to click.
        #expect(row.tile(at: Self.point(edge, depth: 30, along: 175)) == nil)
    }

    @Test(arguments: DockEdge.allCases)
    func pastTheEndsOfTheRowThereIsNoTile(edge: DockEdge) {
        let row = Self.row(edge)
        for depth in [0.5, 30] as [CGFloat] {
            #expect(row.tile(at: Self.point(edge, depth: depth, along: 97)) == nil)
            #expect(row.tile(at: Self.point(edge, depth: depth, along: 320)) == nil)
        }
    }

    @Test(arguments: DockEdge.allCases)
    func aPointBesideTheEdgeMovesOntoItsTile(edge: DockEdge) {
        let row = Self.row(edge)
        let moved = row.movedOntoTiles(Self.point(edge, depth: 0.5, along: 200))
        #expect(moved == Self.point(edge, depth: 2.5, along: 200))
        // A click sent again from there must not be moved again.
        #expect(row.movedOntoTiles(moved) == moved)
        // A drag goes on past the last tile at the same height.
        #expect(row.movedOntoTiles(Self.point(edge, depth: 0.5, along: 400)) == Self.point(edge, depth: 2.5, along: 400))
    }

    @Test(arguments: DockEdge.allCases)
    func aPointOnOrAboveTheTilesStaysWhereItIs(edge: DockEdge) {
        let row = Self.row(edge)
        for depth in [2.5, 40, 90] as [CGFloat] {
            let point = Self.point(edge, depth: depth, along: 200)
            #expect(row.movedOntoTiles(point) == point)
        }
    }

    /// While tiles move, one can be drawn partly over the next.
    @Test(arguments: DockEdge.allCases)
    func ofTwoThatOverlapTheNearerOneCounts(edge: DockEdge) {
        let row = DockTileRow(edge: edge, tiles: [
            "a": Self.rect(edge, along: 100...172, depth: 2...74),
            "b": Self.rect(edge, along: 150...222, depth: 2...74),
        ])
        for depth in [0.5, 30] as [CGFloat] {
            #expect(row.tile(at: Self.point(edge, depth: depth, along: 155)) == "a")
            #expect(row.tile(at: Self.point(edge, depth: depth, along: 168)) == "b")
        }
    }

    @Test(arguments: DockEdge.allCases)
    func aTileWithoutRoomOwnsNothing(edge: DockEdge) {
        var row = Self.row(edge)
        row.tiles["leaving"] = Self.rect(edge, along: 200...200, depth: 2...74)
        row.tiles["outOfView"] = .null
        #expect(row.tile(at: Self.point(edge, depth: 0.5, along: 200)) == "b")
        #expect(DockTileRow(edge: edge, tiles: [:]).tile(at: .zero) == nil)
        #expect(DockTileRow(edge: edge, tiles: [:]).movedOntoTiles(.zero) == .zero)
    }
}
