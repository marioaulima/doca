//
//  DockPlacementTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct DockPlacementTests {
    /// A display that does not start at zero, with a 24 pt menu bar and
    /// something 10 pt wide reserved on the left.
    private static let screen = CGRect(x: 1000, y: -200, width: 1600, height: 900)
    private static let visible = CGRect(x: 1010, y: -200, width: 1590, height: 876)

    private func origin(
        _ edge: DockEdge,
        _ alignment: DockAlignment,
        distance: CGFloat = 0,
        size: CGSize? = nil
    ) -> CGPoint {
        DockPlacement.origin(
            size: size ?? (edge.isVertical ? CGSize(width: 80, height: 400) : CGSize(width: 400, height: 80)),
            screen: Self.screen,
            visible: Self.visible,
            edge: edge,
            alignment: alignment,
            edgeDistance: distance
        )
    }

    // MARK: Edges and alignment

    @Test func bottomSitsOnTheScreenEdge() {
        #expect(origin(.bottom, .start) == CGPoint(x: 1000, y: -200))
        #expect(origin(.bottom, .center) == CGPoint(x: 1600, y: -200))
        #expect(origin(.bottom, .end) == CGPoint(x: 2200, y: -200))
    }

    @Test func topSitsUnderTheMenuBar() {
        #expect(origin(.top, .start) == CGPoint(x: 1000, y: 596))
        #expect(origin(.top, .center) == CGPoint(x: 1600, y: 596))
        #expect(origin(.top, .end) == CGPoint(x: 2200, y: 596))
        for alignment in DockAlignment.allCases {
            #expect(origin(.top, alignment).y + 80 == Self.visible.maxY)
        }
    }

    /// On a side dock "start" is the top.
    @Test func sidesStayInsideTheVisibleFrame() {
        #expect(origin(.left, .start) == CGPoint(x: 1010, y: 276))
        #expect(origin(.left, .center) == CGPoint(x: 1010, y: 38))
        #expect(origin(.left, .end) == CGPoint(x: 1010, y: -200))
        #expect(origin(.right, .start) == CGPoint(x: 2520, y: 276))
        #expect(origin(.right, .center) == CGPoint(x: 2520, y: 38))
        #expect(origin(.right, .end) == CGPoint(x: 2520, y: -200))
    }

    /// The distance pushes the dock inward, and keeps a dock that is aligned
    /// to a corner equally far from both edges.
    @Test func distanceMovesTheDockInward() {
        #expect(origin(.bottom, .center, distance: 20) == CGPoint(x: 1600, y: -180))
        #expect(origin(.bottom, .start, distance: 20) == CGPoint(x: 1020, y: -180))
        #expect(origin(.bottom, .end, distance: 20) == CGPoint(x: 2180, y: -180))
        #expect(origin(.top, .center, distance: 20) == CGPoint(x: 1600, y: 576))
        #expect(origin(.left, .start, distance: 20) == CGPoint(x: 1030, y: 256))
        #expect(origin(.right, .end, distance: 20) == CGPoint(x: 2500, y: -180))
    }

    /// The window covers the distance to the edge, so a click there stays with
    /// the dock. What is away from the edge does not move.
    @Test func theWindowReachesTheEdge() {
        let dock = CGRect(x: 100, y: 200, width: 300, height: 80)
        #expect(DockPlacement.reachingEdge(dock, edge: .bottom, distance: 20) == CGRect(x: 100, y: 180, width: 300, height: 100))
        #expect(DockPlacement.reachingEdge(dock, edge: .top, distance: 20) == CGRect(x: 100, y: 200, width: 300, height: 100))
        #expect(DockPlacement.reachingEdge(dock, edge: .left, distance: 20) == CGRect(x: 80, y: 200, width: 320, height: 80))
        #expect(DockPlacement.reachingEdge(dock, edge: .right, distance: 20) == CGRect(x: 100, y: 200, width: 320, height: 80))
        for edge in DockEdge.allCases {
            let reaching = DockPlacement.reachingEdge(dock, edge: edge, distance: 20)
            #expect(DockPlacement.reachingEdge(reaching, edge: edge, distance: -20) == dock)
        }
    }

    // MARK: Windows beside the dock

    /// A preview of three windows over the first icon of a short dock. It
    /// starts 74 pt from the edge and reaches 296 pt past the end of the dock.
    @Test(arguments: DockEdge.allCases)
    func theWayToAPreviewGoesPastTheEndOfTheDock(edge: DockEdge) {
        let display = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        /// A rect this deep from the dock's edge.
        func rect(along: ClosedRange<CGFloat>, depth: ClosedRange<CGFloat>) -> CGRect {
            let (length, size) = (along.upperBound - along.lowerBound, depth.upperBound - depth.lowerBound)
            return switch edge {
            case .bottom: CGRect(x: along.lowerBound, y: depth.lowerBound, width: length, height: size)
            case .top: CGRect(x: along.lowerBound, y: display.maxY - depth.upperBound, width: length, height: size)
            case .left: CGRect(x: depth.lowerBound, y: along.lowerBound, width: size, height: length)
            case .right: CGRect(x: display.maxX - depth.upperBound, y: along.lowerBound, width: size, height: length)
            }
        }
        func point(along: CGFloat, depth: CGFloat) -> CGPoint {
            let point = rect(along: along...along, depth: depth...depth)
            return CGPoint(x: point.minX, y: point.minY)
        }
        let dock = rect(along: 400...700, depth: 0...97)
        let preview = rect(along: 104...768, depth: 74...274)
        let way = DockPlacement.way(to: preview, pastDock: dock, edge: edge)

        #expect(way.contains(preview))
        // Straight from the icon's center to the center of the outer card.
        for step in stride(from: CGFloat(0), through: 1, by: 0.05) {
            #expect(way.contains(point(along: 436 - 222 * step, depth: 38 + 136 * step)))
        }
        // From the very edge of the display.
        #expect(way.contains(point(along: 300, depth: 0.5)))
        // Beside the preview, and on its other side, nothing leads to it.
        #expect(!way.contains(point(along: 90, depth: 30)))
        #expect(!way.contains(point(along: 800, depth: 30)))
        #expect(!way.contains(point(along: 300, depth: 280)))
    }

    // MARK: Usable frame

    @Test func usableFrameKeepsTheVisibleTop() {
        let frame = DockPlacement.usableFrame(
            screen: Self.screen, visible: Self.visible, safeAreaTop: 0, menuBarHeight: 24
        )
        #expect(frame == Self.visible)
    }

    /// An auto-hidden menu bar reserves nothing, yet it slides down over
    /// whatever sits at the top.
    @Test func usableFrameLeavesRoomForAHiddenMenuBar() {
        let frame = DockPlacement.usableFrame(
            screen: Self.screen, visible: Self.screen, safeAreaTop: 0, menuBarHeight: 24
        )
        #expect(frame.maxY == Self.screen.maxY - 24)
        #expect(frame.minY == Self.screen.minY)
    }

    @Test func usableFrameStaysBelowTheNotch() {
        let frame = DockPlacement.usableFrame(
            screen: Self.screen, visible: Self.screen, safeAreaTop: 38, menuBarHeight: 24
        )
        #expect(frame.maxY == Self.screen.maxY - 38)
    }

    @Test func usableFrameUsesTheWholeDisplayWithoutAMenuBar() {
        let frame = DockPlacement.usableFrame(
            screen: Self.screen, visible: Self.screen, safeAreaTop: 0, menuBarHeight: 0
        )
        #expect(frame == Self.screen)
    }

    // MARK: Clamp

    @Test(arguments: [
        CGPoint(x: -5000, y: -5000), CGPoint(x: 9000, y: 9000),
        CGPoint(x: 1300, y: 9000), CGPoint(x: 2500, y: 100),
    ])
    func clampReturnsAFullyVisibleOrigin(saved: CGPoint) {
        let size = CGSize(width: 400, height: 80)
        let origin = DockPlacement.clamp(saved, size: size, to: Self.visible)
        #expect(Self.visible.contains(CGRect(origin: origin, size: size)))
    }

    @Test func clampLeavesAVisibleDockAlone() {
        let saved = CGPoint(x: 1300, y: 100)
        #expect(DockPlacement.clamp(saved, size: CGSize(width: 400, height: 80), to: Self.visible) == saved)
    }

    @Test func clampCentersADockThatDoesNotFit() {
        let size = CGSize(width: 2000, height: 80)
        let origin = DockPlacement.clamp(CGPoint(x: 1300, y: 100), size: size, to: Self.visible)
        #expect(origin == CGPoint(x: Self.visible.midX - 1000, y: 100))
    }

    // MARK: Hidden dock

    @Test func hiddenDockIsOffTheDisplay() {
        for edge in DockEdge.allCases {
            let size = edge.isVertical ? CGSize(width: 80, height: 400) : CGSize(width: 400, height: 80)
            let shown = origin(edge, .center, distance: 12, size: size)
            let hidden = DockPlacement.hiddenOrigin(shown: shown, size: size, screen: Self.screen, edge: edge)
            let overlap = CGRect(origin: hidden, size: size).intersection(Self.screen)
            #expect(overlap.isNull || overlap.width == 0 || overlap.height == 0)
            #expect(edge.isVertical ? hidden.y == shown.y : hidden.x == shown.x)
        }
    }

    @Test func windowFrameIsOnWholePoints() {
        // What NSWindow answered when it was asked for these.
        let asked = CGRect(x: 16.8, y: -3.2, width: 300.4, height: 100)
        let given = CGRect(x: 16, y: -4, width: 301, height: 100)
        #expect(DockPlacement.windowFrame(asked) == given)
        #expect(DockPlacement.windowFrame(given) == given)
    }

    @Test func outOfSightLeavesOnlyTheEmptyPartOnTheDisplay() {
        for edge in DockEdge.allCases {
            let size = edge.isVertical ? CGSize(width: 140, height: 400) : CGSize(width: 400, height: 140)
            let shown = origin(edge, .center, distance: 12, size: size)
            let hidden = DockPlacement.hiddenOrigin(shown: shown, size: size, screen: Self.screen, edge: edge)
            let origin = DockPlacement.outOfSightOrigin(hidden: hidden, edge: edge, emptyDepth: 60)
            let overlap = CGRect(origin: origin, size: size).intersection(Self.screen)
            #expect((edge.isVertical ? overlap.width : overlap.height) == 60)
            #expect(DockPlacement.outOfSightOrigin(hidden: hidden, edge: edge, emptyDepth: 0) == hidden)
        }
    }

    @Test func revealZoneHugsTheDisplayEdge() {
        let dock = CGRect(x: 1600, y: -180, width: 400, height: 80)
        let bottom = DockPlacement.revealZone(edge: .bottom, screen: Self.screen, dock: dock, thickness: 2)
        #expect(bottom == CGRect(x: 1600, y: -200, width: 400, height: 2))

        // The pointer reports the display's top edge as `maxY`, which a
        // plain rect would leave out.
        let top = DockPlacement.revealZone(edge: .top, screen: Self.screen, dock: dock, thickness: 2)
        #expect(top.contains(CGPoint(x: 1700, y: Self.screen.maxY)))
        #expect(!top.contains(CGPoint(x: 1700, y: Self.screen.maxY - 3)))
    }

    // MARK: Floating

    @Test func floatingDockGrowsTowardTheRoomierSide() {
        #expect(DockPlacement.growthEdge(center: CGPoint(x: 1800, y: -100), isVertical: false, in: Self.visible) == .bottom)
        #expect(DockPlacement.growthEdge(center: CGPoint(x: 1800, y: 600), isVertical: false, in: Self.visible) == .top)
        #expect(DockPlacement.growthEdge(center: CGPoint(x: 1100, y: 200), isVertical: true, in: Self.visible) == .left)
        #expect(DockPlacement.growthEdge(center: CGPoint(x: 2500, y: 200), isVertical: true, in: Self.visible) == .right)
    }

    @Test func floatingPositionSurvivesItsDisplayMoving() {
        let center = CGPoint(x: 1800, y: 300)
        let saved = DockPlacement.relative(center, to: Self.screen)
        let moved = Self.screen.offsetBy(dx: -3000, dy: 500)
        #expect(DockPlacement.absolute(saved, in: moved) == CGPoint(x: -1200, y: 800))
    }
}
