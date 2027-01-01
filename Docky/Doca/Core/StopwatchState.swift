//
//  StopwatchState.swift
//  Doca
//

import Foundation

/// A stopwatch stored as the date it started plus the time from earlier runs.
nonisolated struct StopwatchState: Codable, Equatable, Sendable {
    static let maximumLaps = 99

    private var accumulated: TimeInterval = 0
    private var startDate: Date?
    /// Elapsed time at the end of the last lap.
    private var lastLapMark: TimeInterval = 0
    private var droppedLaps = 0
    /// Length of each finished lap, oldest first.
    private(set) var lapDurations: [TimeInterval] = []

    var isRunning: Bool { startDate != nil }

    /// True before the first start and after a reset.
    var isPristine: Bool { self == StopwatchState() }

    var currentLapNumber: Int { droppedLaps + lapDurations.count + 1 }

    func elapsed(at now: Date) -> TimeInterval {
        guard let startDate else { return accumulated }
        return accumulated + max(0, now.timeIntervalSince(startDate))
    }

    func currentLap(at now: Date) -> TimeInterval {
        max(0, elapsed(at: now) - lastLapMark)
    }

    mutating func start(at now: Date) {
        guard startDate == nil else { return }
        startDate = now
    }

    mutating func pause(at now: Date) {
        accumulated = elapsed(at: now)
        startDate = nil
    }

    mutating func lap(at now: Date) {
        guard isRunning else { return }
        lapDurations.append(currentLap(at: now))
        lastLapMark = max(lastLapMark, elapsed(at: now))
        if lapDurations.count > Self.maximumLaps {
            lapDurations.removeFirst()
            droppedLaps += 1
        }
    }

    mutating func reset() {
        self = StopwatchState()
    }
}
