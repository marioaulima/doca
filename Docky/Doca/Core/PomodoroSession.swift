//
//  PomodoroSession.swift
//  Doca
//

import Foundation

nonisolated enum PomodoroPhase: String, CaseIterable, Codable, Sendable {
    case focus
    case shortBreak
    case longBreak

    var title: String {
        switch self {
        case .focus: String(localized: "Focus")
        case .shortBreak: String(localized: "Short Break")
        case .longBreak: String(localized: "Long Break")
        }
    }
}

/// How long each phase lasts, in seconds.
nonisolated struct PomodoroPlan: Equatable, Sendable {
    var focus: TimeInterval = 25 * 60
    var shortBreak: TimeInterval = 5 * 60
    var longBreak: TimeInterval = 15 * 60

    func duration(of phase: PomodoroPhase) -> TimeInterval {
        switch phase {
        case .focus: focus
        case .shortBreak: shortBreak
        case .longBreak: longBreak
        }
    }
}

/// Alternates focus and breaks. A phase that ends lines up the next one and
/// waits for the person to start it, so nothing runs on its own while the Mac
/// sleeps.
nonisolated struct PomodoroSession: Codable, Equatable, Sendable {
    static let focusesPerCycle = 4
    /// After this long away, the next visit starts a new cycle.
    static let staleInterval: TimeInterval = 4 * 60 * 60

    private(set) var phase: PomodoroPhase = .focus
    /// Finished focus phases in the current cycle, 0 to 4.
    private(set) var completedFocusCount = 0
    /// Nil until the phase is started. Keeps the length it started with, so
    /// changing the settings does not move a running phase.
    private var timer: CountdownTimer?
    private var lastPhaseEnd: Date?

    var isRunning: Bool { timer?.status == .running }
    var isPaused: Bool { timer?.status == .paused }
    var endDate: Date? { timer?.endDate }

    func remaining(at now: Date, plan: PomodoroPlan) -> TimeInterval {
        timer?.remaining(at: now) ?? plan.duration(of: phase)
    }

    func progress(at now: Date) -> Double {
        timer?.progress(at: now) ?? 0
    }

    mutating func start(at now: Date, plan: PomodoroPlan) {
        var timer = timer ?? CountdownTimer(duration: plan.duration(of: phase))
        timer.start(at: now)
        self.timer = timer
    }

    mutating func pause(at now: Date) {
        timer?.pause(at: now)
    }

    /// Returns the phase that just ended, once, and moves on to the next one.
    mutating func collectFinishedPhase(at now: Date) -> PomodoroPhase? {
        guard let end = timer?.collectFinish(at: now) else { return nil }
        let finished = phase
        if finished == .focus { completedFocusCount += 1 }
        advance(at: end)
        return finished
    }

    /// Moves on without counting the phase as done.
    mutating func skip(at now: Date) {
        advance(at: now)
    }

    mutating func reset() {
        self = PomodoroSession()
    }

    /// When a phase that nobody started gives way to a new cycle.
    var staleDate: Date? {
        timer == nil ? lastPhaseEnd.map { $0 + Self.staleInterval } : nil
    }

    mutating func beginNewCycleIfStale(at now: Date) {
        guard let staleDate, now >= staleDate else { return }
        reset()
    }

    private mutating func advance(at end: Date) {
        switch phase {
        case .focus:
            phase = completedFocusCount >= Self.focusesPerCycle ? .longBreak : .shortBreak
        case .shortBreak:
            phase = .focus
        case .longBreak:
            phase = .focus
            completedFocusCount = 0
        }
        timer = nil
        lastPhaseEnd = end
    }
}
