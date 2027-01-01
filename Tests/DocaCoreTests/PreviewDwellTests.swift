//
//  PreviewDwellTests.swift
//  Doca
//

import Foundation
@testable import DocaCore
import Testing

struct PreviewDwellTests {
    @Test func theFirstPreviewWaitsAsLongAsSet() {
        #expect(PreviewDwell.delay(from: nil, to: "a", initial: 0.35) == 0.35)
        #expect(PreviewDwell.delay(from: nil, to: "a", initial: -1) == 0)
    }

    /// The pointer crosses a neighbor on its way from an icon to one of its
    /// windows. The preview stays for 120 ms after the pointer leaves the icon.
    @Test func crossingANeighborDoesNotSwitch() {
        let delay = PreviewDwell.delay(from: "a", to: "b", initial: 0.35)
        #expect(delay >= 0.06)
        #expect(delay < 0.12)
    }

    @Test func comingBackFromThePreviewKeepsIt() {
        #expect(PreviewDwell.delay(from: "a", to: "a", initial: 0.35) == 0)
    }

    @Test func switchingIsNeverSlowerThanOpening() {
        #expect(PreviewDwell.delay(from: "a", to: "b", initial: 0) == 0)
    }
}
