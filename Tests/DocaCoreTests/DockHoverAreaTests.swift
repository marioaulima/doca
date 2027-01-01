//
//  DockHoverAreaTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct DockHoverAreaTests {
    /// A window across a 1440 point wide display: a 72 point deep dock and 80
    /// points of room for magnified icons. Side docks get the same, turned.
    private static func canvas(_ edge: DockEdge) -> CGRect {
        edge.isVertical ? CGRect(x: 0, y: 0, width: 152, height: 900) : CGRect(x: 0, y: 0, width: 1440, height: 152)
    }

    private static func area(
        _ edge: DockEdge,
        alignment: DockAlignment = .center,
        growth: CGFloat = 0,
        offset: CGFloat = 0
    ) -> DockHoverArea {
        DockHoverArea(
            edge: edge,
            dock: DockHoverArea.dockFrame(
                canvas: canvas(edge),
                size: edge.isVertical ? CGSize(width: 72, height: 500) : CGSize(width: 500, height: 72),
                edge: edge,
                alignment: alignment,
                growth: growth,
                offset: offset
            )
        )
    }

    /// A point `depth` from the display edge and `along` the dock's axis.
    private static func point(_ edge: DockEdge, depth: CGFloat, along: CGFloat) -> CGPoint {
        let canvas = canvas(edge)
        return switch edge {
        case .top: CGPoint(x: along, y: depth)
        case .bottom: CGPoint(x: along, y: canvas.maxY - depth)
        case .left: CGPoint(x: depth, y: along)
        case .right: CGPoint(x: canvas.maxX - depth, y: along)
        }
    }

    private static func middle(_ edge: DockEdge) -> CGFloat {
        edge.isVertical ? canvas(edge).midY : canvas(edge).midX
    }

    @Test(arguments: DockEdge.allCases)
    func countsOnlyTheVisibleDock(edge: DockEdge) {
        let area = Self.area(edge)
        let middle = Self.middle(edge)
        #expect(area.contains(Self.point(edge, depth: 0, along: middle)))
        #expect(area.contains(Self.point(edge, depth: 36, along: middle)))
        #expect(area.contains(Self.point(edge, depth: 77, along: middle)))
        // Just above an icon at rest, still well inside the window.
        #expect(!area.contains(Self.point(edge, depth: 79, along: middle)))
        #expect(!area.contains(Self.point(edge, depth: 140, along: middle)))
    }

    @Test(arguments: DockEdge.allCases)
    func cornersOfTheDisplayAreOutside(edge: DockEdge) {
        let area = Self.area(edge)
        let middle = Self.middle(edge)
        #expect(!area.contains(Self.point(edge, depth: 10, along: 2)))
        #expect(!area.contains(Self.point(edge, depth: 10, along: middle * 2 - 2)))
        #expect(area.contains(Self.point(edge, depth: 10, along: middle - 255)))
        #expect(!area.contains(Self.point(edge, depth: 10, along: middle - 257)))
        #expect(area.contains(Self.point(edge, depth: 10, along: middle + 255)))
        #expect(!area.contains(Self.point(edge, depth: 10, along: middle + 257)))
    }

    @Test(arguments: DockEdge.allCases)
    func anAlignedDockIsAtItsEndOfTheEdge(edge: DockEdge) {
        let start = Self.area(edge, alignment: .start)
        let end = Self.area(edge, alignment: .end)
        let length = Self.middle(edge) * 2
        #expect(start.contains(Self.point(edge, depth: 10, along: 2)))
        #expect(!start.contains(Self.point(edge, depth: 10, along: length - 2)))
        #expect(end.contains(Self.point(edge, depth: 10, along: length - 2)))
        #expect(!end.contains(Self.point(edge, depth: 10, along: 2)))
    }

    @Test(arguments: DockEdge.allCases)
    func growsWithMagnification(edge: DockEdge) {
        let middle = Self.middle(edge)
        let outside = Self.point(edge, depth: 10, along: middle - 290)
        #expect(!Self.area(edge).contains(outside))
        #expect(Self.area(edge, growth: 80).contains(outside))
        #expect(!Self.area(edge, growth: 80, offset: 40).contains(outside))
    }

    @Test(arguments: DockEdge.allCases)
    func onlyAMagnifiedIconReachesPastTheDock(edge: DockEdge) {
        let middle = Self.middle(edge)
        func tile(depth: CGFloat, along: CGFloat) -> CGRect {
            let a = Self.point(edge, depth: 0, along: along - depth / 2)
            let b = Self.point(edge, depth: depth, along: along + depth / 2)
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        }
        var area = Self.area(edge)
        area.tiles = [tile(depth: 72, along: middle - 150), tile(depth: 130, along: middle)]

        #expect(area.contains(Self.point(edge, depth: 120, along: middle)))
        #expect(area.contains(Self.point(edge, depth: 135, along: middle)))
        #expect(!area.contains(Self.point(edge, depth: 137, along: middle)))
        // Same height, over the icon at rest and next to the large one.
        #expect(!area.contains(Self.point(edge, depth: 120, along: middle - 150)))
        #expect(!area.contains(Self.point(edge, depth: 120, along: middle + 75)))
    }

    @Test func aTileScrolledOutOfViewDoesNotCount() {
        var area = Self.area(.bottom)
        let dock = area.dock
        area.tiles = [CGRect(x: dock.maxX + 100, y: dock.minY, width: 72, height: 72)]
        #expect(!area.contains(CGPoint(x: dock.maxX + 130, y: dock.midY)))
    }

    @Test(arguments: DockEdge.allCases)
    func theGapToTheDisplayEdgeCounts(edge: DockEdge) {
        var area = Self.area(edge)
        // The dock hangs 20 points off the edge.
        area.edgeReach = 20
        let middle = Self.middle(edge)
        #expect(area.contains(Self.point(edge, depth: -20, along: middle)))
        #expect(!area.contains(Self.point(edge, depth: -22, along: middle)))
        #expect(!area.contains(Self.point(edge, depth: -10, along: middle - 270)))
        area.edgeReach = 0
        #expect(!area.contains(Self.point(edge, depth: -20, along: middle)))
    }

    @Test(arguments: DockEdge.allCases)
    func whatSitsBesideTheDockCanBeReached(edge: DockEdge) {
        var area = Self.area(edge)
        let middle = Self.middle(edge)
        #expect(!area.contains(Self.point(edge, depth: 110, along: middle)))
        area.awayReach = 60
        #expect(area.contains(Self.point(edge, depth: 110, along: middle)))
        #expect(!area.contains(Self.point(edge, depth: 110, along: middle - 300)))
    }

    /// A floating dock's window hugs it, with room on both ends and on the
    /// side its icons grow to.
    @Test func aFloatingDockCountsOnlyWhereItIsDrawn() {
        let canvas = CGRect(x: 180, y: 0, width: 500, height: 152)
        let area = DockHoverArea(
            edge: .bottom,
            dock: DockHoverArea.dockFrame(
                canvas: canvas,
                size: CGSize(width: 500, height: 72),
                edge: .bottom,
                alignment: .center
            ),
            edgeReach: 300
        )
        #expect(area.dock == CGRect(x: 180, y: 80, width: 500, height: 72))
        #expect(area.contains(CGPoint(x: 430, y: 100)))
        #expect(!area.contains(CGPoint(x: 430, y: 60)))
        #expect(!area.contains(CGPoint(x: 100, y: 100)))
        #expect(!area.contains(CGPoint(x: 760, y: 100)))
        // On the way up from the display edge.
        #expect(area.contains(CGPoint(x: 430, y: 400)))
        #expect(!area.contains(CGPoint(x: 100, y: 400)))
    }

    @Test func aDockThatIsNotLaidOutYetHasNoArea() {
        #expect(!DockHoverArea(edge: .bottom, dock: .zero).contains(.zero))
    }
}

extension DockHoverAreaTests {
    /// The window asks where the dock is drawn by its growth and offset, also
    /// while a tile opens or closes and the row is not at its final length.
    @Test(arguments: DockEdge.allCases, [DockAlignment.start, .center, .end])
    func aMeasuredRowGivesTheDockBack(edge: DockEdge, alignment: DockAlignment) {
        let canvas = CGRect(x: 20, y: 10, width: 900, height: 700)
        let size = edge.isVertical ? CGSize(width: 60, height: 400) : CGSize(width: 400, height: 60)
        for (start, length) in [(200, 453), (230, 347), (20, 400)] as [(CGFloat, CGFloat)] {
            let row = edge.isVertical
                ? CGRect(x: 30, y: start, width: 60, height: length)
                : CGRect(x: start, y: 30, width: length, height: 60)
            let drawn = DockHoverArea.drawn(row, canvas: canvas, size: size, edge: edge, alignment: alignment)
            let dock = DockHoverArea.dockFrame(
                canvas: canvas, size: size, edge: edge, alignment: alignment,
                growth: drawn.growth, offset: drawn.offset
            )
            #expect(abs((edge.isVertical ? dock.minY : dock.minX) - start) < 0.001)
            #expect(abs((edge.isVertical ? dock.height : dock.width) - length) < 0.001)
        }
    }
}
