import Foundation
import Testing
@testable import DocaCore

@Suite struct StopwatchStateTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func measuresAcrossPauses() {
        var watch = StopwatchState()
        #expect(watch.isPristine)
        watch.start(at: start)
        #expect(watch.elapsed(at: start + 10) == 10)
        watch.pause(at: start + 10)
        #expect(!watch.isRunning)
        #expect(watch.elapsed(at: start + 500) == 10)
        watch.start(at: start + 500)
        #expect(watch.elapsed(at: start + 505) == 15)
        #expect(!watch.isPristine)
    }

    @Test func keepsCountingWhileAsleepAndAfterARelaunch() throws {
        var watch = StopwatchState()
        watch.start(at: start)
        let restored = try JSONDecoder().decode(StopwatchState.self, from: JSONEncoder().encode(watch))
        #expect(restored.elapsed(at: start + 7_200) == 7_200)
    }

    @Test func lapsSplitTheElapsedTime() {
        var watch = StopwatchState()
        watch.start(at: start)
        watch.lap(at: start + 30)
        watch.lap(at: start + 50)
        #expect(watch.lapDurations == [30, 20])
        #expect(watch.currentLap(at: start + 55) == 5)
        #expect(watch.currentLapNumber == 3)
    }

    @Test func lapsAreIgnoredWhileStopped() {
        var watch = StopwatchState()
        watch.lap(at: start)
        #expect(watch.lapDurations.isEmpty)
        watch.start(at: start)
        watch.pause(at: start + 5)
        watch.lap(at: start + 9)
        #expect(watch.lapDurations.isEmpty)
    }

    @Test func keepsOnlyTheNewestLaps() {
        var watch = StopwatchState()
        watch.start(at: start)
        for index in 1...(StopwatchState.maximumLaps + 5) {
            watch.lap(at: start + Double(index))
        }
        #expect(watch.lapDurations.count == StopwatchState.maximumLaps)
        #expect(watch.lapDurations.allSatisfy { $0 == 1 })
        #expect(watch.currentLapNumber == StopwatchState.maximumLaps + 6)
    }

    @Test func resetClearsEverything() {
        var watch = StopwatchState()
        watch.start(at: start)
        watch.lap(at: start + 3)
        watch.reset()
        #expect(watch == StopwatchState())
    }

    @Test func aClockMovedBackNeverGivesNegativeTime() {
        var watch = StopwatchState()
        watch.start(at: start)
        #expect(watch.elapsed(at: start - 60) == 0)
        watch.lap(at: start + 20)
        #expect(watch.currentLap(at: start + 10) == 0)
    }
}
