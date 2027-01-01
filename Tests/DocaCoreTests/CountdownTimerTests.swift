import Foundation
import Testing
@testable import DocaCore

@Suite struct CountdownTimerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func countsDownFromTheDateItStarted() {
        var timer = CountdownTimer(duration: 300)
        #expect(timer.status == .ready)
        #expect(timer.remaining(at: start) == 300)

        timer.start(at: start)
        #expect(timer.status == .running)
        #expect(timer.remaining(at: start + 60) == 240)
        #expect(timer.progress(at: start + 75) == 0.25)
        #expect(timer.endDate == start + 300)
    }

    @Test func pausingFreezesTheRemainingTime() {
        var timer = CountdownTimer(duration: 300)
        timer.start(at: start)
        timer.pause(at: start + 100)
        #expect(timer.status == .paused)
        #expect(timer.remaining(at: start + 5_000) == 200)
        #expect(timer.endDate == nil)

        timer.start(at: start + 5_000)
        #expect(timer.remaining(at: start + 5_050) == 150)
    }

    @Test func showsTheTrueRemainingTimeAfterSleep() {
        var timer = CountdownTimer(duration: 3_600)
        timer.start(at: start)
        // No ticks happened in between: the Mac was asleep.
        #expect(timer.remaining(at: start + 3_000) == 600)
        #expect(timer.collectFinish(at: start + 3_000) == nil)
    }

    @Test func reportsAnEndThatHappenedDuringSleepOnce() {
        var timer = CountdownTimer(duration: 300)
        timer.start(at: start)
        #expect(timer.collectFinish(at: start + 9_000) == start + 300)
        #expect(timer.status == .finished)
        #expect(timer.remaining(at: start + 9_000) == 0)
        #expect(timer.collectFinish(at: start + 9_001) == nil)
    }

    @Test func cannotPauseAfterTheEnd() {
        var timer = CountdownTimer(duration: 300)
        timer.start(at: start)
        timer.pause(at: start + 301)
        #expect(timer.status == .running)
        #expect(timer.collectFinish(at: start + 301) == start + 300)
    }

    @Test func startingAgainAfterTheEndRunsTheFullDuration() {
        var timer = CountdownTimer(duration: 300)
        timer.start(at: start)
        _ = timer.collectFinish(at: start + 400)
        timer.start(at: start + 500)
        #expect(timer.remaining(at: start + 500) == 300)
    }

    @Test func startingTwiceKeepsTheFirstEnd() {
        var timer = CountdownTimer(duration: 300)
        timer.start(at: start)
        timer.start(at: start + 100)
        #expect(timer.endDate == start + 300)
    }

    @Test func neverShowsMoreThanItsDurationWhenTheClockMovesBack() {
        var timer = CountdownTimer(duration: 300)
        timer.start(at: start)
        #expect(timer.remaining(at: start - 3_600) == 300)
        #expect(timer.progress(at: start - 3_600) == 0)
    }

    @Test func survivesARelaunch() throws {
        var timer = CountdownTimer(duration: 300)
        timer.start(at: start)
        let restored = try JSONDecoder().decode(CountdownTimer.self, from: JSONEncoder().encode(timer))
        #expect(restored == timer)
        #expect(restored.remaining(at: start + 60) == 240)
    }

    @Test(arguments: [0, -5, .infinity, .nan] as [TimeInterval])
    func aBadDurationBecomesAtLeastOneSecond(duration: TimeInterval) {
        #expect(CountdownTimer(duration: duration).duration == 1)
    }
}
