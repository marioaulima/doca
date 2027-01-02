//
//  PendingLaunchesTests.swift
//  Doca
//

@testable import DocaCore
import Testing

struct PendingLaunchesTests {
    @Test func anAppOnItsWayIsNotOpenedAgain() {
        var launches = PendingLaunches()
        let first = launches.begin("a")
        let second = launches.begin("a")
        let other = launches.begin("b")
        #expect(first != nil)
        #expect(second == nil)
        #expect(other != nil)
        #expect(launches.apps == ["a", "b"])
    }

    @Test func anAnswerEndsTheLaunch() throws {
        var launches = PendingLaunches()
        let begun = launches.begin("a")
        launches.end(try #require(begun), of: "a")
        #expect(launches.apps.isEmpty)
        let again = launches.begin("a")
        #expect(again != nil)
    }

    /// Opened, closed and opened again within the time limit of the first
    /// launch: the limit used to end the second one.
    @Test func anEarlierLaunchDoesNotEndALaterOne() throws {
        var launches = PendingLaunches()
        let begun = launches.begin("a")
        let first = try #require(begun)
        launches.end(first, of: "a")
        let begunAgain = launches.begin("a")
        let second = try #require(begunAgain)

        launches.end(first, of: "a")
        #expect(launches.apps == ["a"])
        launches.end(second, of: "a")
        #expect(launches.apps.isEmpty)
    }
}
