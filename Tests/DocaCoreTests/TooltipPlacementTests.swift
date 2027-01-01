//
//  TooltipPlacementTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct TooltipPlacementTests {
    private static let screen = CGRect(x: 1000, y: -200, width: 1600, height: 900)
    private static let size = CGSize(width: 100, height: 28)

    @Test(arguments: [
        (DockEdge.bottom, CGPoint(x: 1776, y: -142)),
        (.top, CGPoint(x: 1776, y: -236)),
    ])
    func centersOnTheTile(edge: DockEdge, expected: CGPoint) {
        let tile = CGRect(x: 1800, y: -200, width: 52, height: 50)
        let frame = TooltipPlacement.frame(
            size: Self.size, tile: tile, edge: edge, screen: Self.screen.insetBy(dx: 0, dy: -500)
        )
        #expect(frame.origin == expected)
    }

    @Test func sitsBesideAVerticalDock() {
        let tile = CGRect(x: 1000, y: 100, width: 50, height: 52)
        let left = TooltipPlacement.frame(size: Self.size, tile: tile, edge: .left, screen: Self.screen)
        #expect(left.origin == CGPoint(x: 1058, y: 112))

        let rightTile = CGRect(x: 2550, y: 100, width: 50, height: 52)
        let right = TooltipPlacement.frame(size: Self.size, tile: rightTile, edge: .right, screen: Self.screen)
        #expect(right.maxX == 2542)
    }

    @Test func neverLeavesTheScreen() {
        let wide = CGSize(width: TooltipPlacement.maximumWidth, height: 28)
        let first = CGRect(x: 1000, y: -200, width: 50, height: 50)
        let last = CGRect(x: 2550, y: -200, width: 50, height: 50)
        for tile in [first, last] {
            let frame = TooltipPlacement.frame(size: wide, tile: tile, edge: .bottom, screen: Self.screen)
            #expect(Self.screen.contains(frame))
        }
    }

    /// A tile that opens or closes is drawn smaller than it is.
    @Test func aTileThatIsOpeningOrClosingHasNoLabel() {
        let size = CGSize(width: 64, height: 72)
        #expect(TooltipPlacement.isFullSize(CGRect(x: 1800, y: -200, width: 64, height: 72), of: size))
        #expect(!TooltipPlacement.isFullSize(CGRect(x: 1816, y: -182, width: 32, height: 36), of: size))
        #expect(!TooltipPlacement.isFullSize(CGRect(x: 1831, y: -164, width: 0.6, height: 0.7), of: size))
    }
}
