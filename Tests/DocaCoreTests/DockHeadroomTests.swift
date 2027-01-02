//
//  DockHeadroomTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct DockHeadroomTests {
    private static let screen = CGRect(x: 1000, y: -200, width: 1600, height: 900)
    /// The dock itself, across its edge.
    private static let depth: CGFloat = 72

    private func windowSize(_ edge: DockEdge, headroom: CGFloat) -> CGSize {
        edge.isVertical
            ? CGSize(width: Self.depth + headroom, height: 400)
            : CGSize(width: 400, height: Self.depth + headroom)
    }

    private func origins(_ edge: DockEdge, headroom: CGFloat) -> (shown: CGPoint, outOfSight: CGPoint) {
        let size = windowSize(edge, headroom: headroom)
        let shown = DockPlacement.origin(
            size: size, screen: Self.screen, visible: Self.screen, edge: edge, alignment: .center, edgeDistance: 12
        )
        let hidden = DockPlacement.hiddenOrigin(shown: shown, size: size, screen: Self.screen, edge: edge)
        return (shown, DockPlacement.outOfSightOrigin(hidden: hidden, edge: edge, emptyDepth: headroom))
    }

    /// This is how it went wrong: a magnified size equal to the tile size left
    /// no room at all, and the hop was 4 points high.
    @Test func thereIsRoomToHopWhenIconsDoNotGrow() {
        for magnifiedSize: CGFloat? in [nil, 56, 40] {
            let headroom = DockHeadroom(tileSize: 56, magnifiedSize: magnifiedSize)
            #expect(headroom.magnification == 0)
            #expect(headroom.depth >= 56 / 3)
            #expect(headroom.depth >= DockHeadroom.hopHeight(iconSize: 56))
        }
    }

    @Test func aMagnifiedIconHopsWithoutBeingCutOff() {
        let headroom = DockHeadroom(tileSize: 48, magnifiedSize: 96)
        #expect(headroom.magnification == 48)
        for iconSize in stride(from: CGFloat(48), through: 96, by: 4) {
            #expect(iconSize - 48 + DockHeadroom.hopHeight(iconSize: iconSize) <= headroom.depth)
        }
    }

    /// The dock's frame is rounded to whole points once, with or without it.
    @Test func hopRoomIsOnWholePoints() {
        for tileSize in [33.3, 47.9, 56, 61.2] as [CGFloat] {
            let hop = DockHeadroom(tileSize: tileSize, magnifiedSize: nil).hop
            #expect(hop == hop.rounded())
        }
    }

    @Test func hopRoomChangesNeitherTheRestingPlaceNorTheSlide() {
        let headroom = DockHeadroom(tileSize: 56, magnifiedSize: 80)
        for edge in DockEdge.allCases {
            let with = origins(edge, headroom: headroom.depth)
            let without = origins(edge, headroom: headroom.magnification)
            let window = CGRect(origin: with.shown, size: windowSize(edge, headroom: headroom.depth))
            #expect(headroom.withoutHop(window, edge: edge)
                == CGRect(origin: without.shown, size: windowSize(edge, headroom: headroom.magnification)))
            #expect(with.shown.x - with.outOfSight.x == without.shown.x - without.outOfSight.x)
            #expect(with.shown.y - with.outOfSight.y == without.shown.y - without.outOfSight.y)
        }
    }
}
