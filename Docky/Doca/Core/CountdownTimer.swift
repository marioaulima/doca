//
//  CountdownTimer.swift
//  Doca
//

import Foundation

/// A countdown stored as the date it ends, so it stays right after the Mac
/// sleeps or Doca restarts. Nothing ticks here: callers ask with the time.
nonisolated struct CountdownTimer: Codable, Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case ready
        case running
        case paused
        /// Reached zero and already reported.
        case finished
    }

    private enum State: Codable, Equatable, Sendable {
        case ready
        case running(end: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    let duration: TimeInterval
    private var state: State = .ready

    init(duration: TimeInterval) {
        self.duration = duration.isFinite ? max(1, duration) : 1
    }

    var status: Status {
        switch state {
        case .ready: .ready
        case .running: .running
        case .paused: .paused
        case .finished: .finished
        }
    }

    /// When a running countdown reaches zero.
    var endDate: Date? {
        if case .running(let end) = state { return end }
        return nil
    }

    func remaining(at now: Date) -> TimeInterval {
        switch state {
        case .ready: duration
        // Clamped at the top too, in case the system clock moved back.
        case .running(let end): min(duration, max(0, end.timeIntervalSince(now)))
        case .paused(let remaining): remaining
        case .finished: 0
        }
    }

    /// 0 at the start, 1 at the end.
    func progress(at now: Date) -> Double {
        1 - remaining(at: now) / duration
    }

    /// Starts, resumes, or runs again from the top after the end.
    mutating func start(at now: Date) {
        switch state {
        case .running: break
        case .ready, .finished: state = .running(end: now + duration)
        case .paused(let remaining): state = .running(end: now + remaining)
        }
    }

    /// Does nothing once time is up, so that the end still gets reported.
    mutating func pause(at now: Date) {
        guard case .running(let end) = state, end > now else { return }
        state = .paused(remaining: remaining(at: now))
    }

    /// Returns the end date the first time it is called after the countdown
    /// reached zero, and nil every other time.
    mutating func collectFinish(at now: Date) -> Date? {
        guard case .running(let end) = state, now >= end else { return nil }
        state = .finished
        return end
    }
}
