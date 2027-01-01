//
//  TimerWidgetService.swift
//  Doca
//

import Foundation
import Observation

/// The one countdown that every timer widget shows.
@Observable
final class TimerWidgetService {
    static let shared = TimerWidgetService()
    static let presetMinutes = [1, 5, 10, 15, 25, 60]

    /// Nil until someone starts it, when widgets show their default length.
    private(set) var timer: CountdownTimer? {
        didSet {
            if timer != oldValue { WidgetStateStore.save(timer, .timer) }
            alarm?.schedule(for: timer?.endDate)
        }
    }

    @ObservationIgnored private var alarm: WidgetAlarm?

    private init() {
        timer = WidgetStateStore.load(.timer)
        // Ended while Doca was closed: show it, but do not ring out of the blue.
        _ = timer?.collectFinish(at: .now)
        alarm = WidgetAlarm { [weak self] in self?.settle() }
        alarm?.schedule(for: timer?.endDate)
    }

    func toggle(defaultDuration: TimeInterval) {
        switch timer?.status {
        case .running: timer?.pause(at: .now)
        case .paused: timer?.start(at: .now)
        case .finished: reset()
        case .ready, nil: start(duration: defaultDuration)
        }
    }

    func start(duration: TimeInterval) {
        WidgetSound.stop()
        var timer = CountdownTimer(duration: duration)
        timer.start(at: .now)
        self.timer = timer
    }

    func reset() {
        WidgetSound.stop()
        timer = nil
    }

    private func settle() {
        var updated = timer
        if updated?.collectFinish(at: .now) != nil {
            timer = updated
            WidgetSound.play("Glass", repeatingFor: 4)
        } else {
            alarm?.schedule(for: timer?.endDate)
        }
    }
}
