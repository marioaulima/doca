//
//  PomodoroWidgetService.swift
//  Doca
//

import Foundation
import Observation

/// The one Pomodoro session that every Pomodoro widget shows.
@Observable
final class PomodoroWidgetService {
    static let shared = PomodoroWidgetService()

    private(set) var session: PomodoroSession {
        didSet {
            if session != oldValue { WidgetStateStore.save(session, .pomodoro) }
            alarm?.schedule(for: session.endDate ?? session.staleDate)
        }
    }
    /// The phase that just ended, until the person reacts to it.
    private(set) var unseenFinishedPhase: PomodoroPhase?

    @ObservationIgnored private var alarm: WidgetAlarm?

    private init() {
        session = WidgetStateStore.load(.pomodoro) ?? PomodoroSession()
        // Ended while Doca was closed: show it, but do not ring out of the blue.
        unseenFinishedPhase = session.collectFinishedPhase(at: .now)
        session.beginNewCycleIfStale(at: .now)
        alarm = WidgetAlarm { [weak self] in self?.settle() }
        alarm?.schedule(for: session.endDate ?? session.staleDate)
    }

    func toggle(plan: PomodoroPlan) {
        unseenFinishedPhase = nil
        if session.isRunning { session.pause(at: .now) } else { session.start(at: .now, plan: plan) }
    }

    func skip() {
        unseenFinishedPhase = nil
        session.skip(at: .now)
    }

    func reset() {
        unseenFinishedPhase = nil
        session.reset()
    }

    private func settle() {
        var updated = session
        let finished = updated.collectFinishedPhase(at: .now)
        updated.beginNewCycleIfStale(at: .now)
        // Also schedules the alarm again when nothing changed.
        session = updated
        guard let finished else { return }
        unseenFinishedPhase = finished
        WidgetSound.play(finished == .focus ? "Hero" : "Glass")
    }
}
