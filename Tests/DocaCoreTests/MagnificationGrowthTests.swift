//
//  MagnificationGrowthTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct MagnificationGrowthTests {
    @Test func growsTowardTheFreeSide() {
        #expect(MagnificationGrowth.centered.leadingShift(growth: 100) == -50)
        #expect(MagnificationGrowth.fromLeading.leadingShift(growth: 100) == 0)
        #expect(MagnificationGrowth.fromTrailing.leadingShift(growth: 100) == -100)
    }

    @Test func boundedGrowthStaysOnTheDisplay() {
        let tightLeading = MagnificationGrowth.bounded(leading: 10, trailing: 500)
        #expect(tightLeading.leadingShift(growth: 100) == -10)
        let tightTrailing = MagnificationGrowth.bounded(leading: 500, trailing: 10)
        #expect(tightTrailing.leadingShift(growth: 100) == -90)
        let roomy = MagnificationGrowth.bounded(leading: 500, trailing: 500)
        #expect(roomy.leadingShift(growth: 100) == -50)
    }

    @Test func growthIsOnlyBoundedWhenRoomIsShort() {
        #expect(MagnificationGrowth.floating(leadingRoom: 200, trailingRoom: 200, maximumGrowth: 300) == .centered)
        #expect(
            MagnificationGrowth.floating(leadingRoom: 5, trailingRoom: 200, maximumGrowth: 300)
                == .bounded(leading: 5, trailing: 200)
        )
    }

    /// The icon that grows must be the one drawn under the pointer.
    @Test func findsTheRestingPositionDrawnUnderThePointer() {
        // Everything is drawn 20% longer, from a fixed leading edge.
        let drawn: (CGFloat) -> CGFloat = { $0 * 1.2 }
        let rest = MagnificationGrowth.restPosition(pointer: 120, restLength: 500, drawnPosition: drawn)
        #expect(abs(rest - 100) < 0.5)
    }

    @Test func pointerPastTheEndsKeepsItsDistance() {
        let drawn: (CGFloat) -> CGFloat = { $0 * 1.2 }
        #expect(MagnificationGrowth.restPosition(pointer: -30, restLength: 500, drawnPosition: drawn) == -30)
        #expect(MagnificationGrowth.restPosition(pointer: 640, restLength: 500, drawnPosition: drawn) == 540)
    }
}
