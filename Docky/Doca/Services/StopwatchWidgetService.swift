//
//  StopwatchWidgetService.swift
//  Doca
//

import Foundation
import Observation

/// The one stopwatch that every stopwatch widget shows.
@Observable
final class StopwatchWidgetService {
    static let shared = StopwatchWidgetService()

    private(set) var watch: StopwatchState {
        didSet { WidgetStateStore.save(watch, .stopwatch) }
    }

    private init() {
        watch = WidgetStateStore.load(.stopwatch) ?? StopwatchState()
    }

    func toggle() {
        if watch.isRunning { watch.pause(at: .now) } else { watch.start(at: .now) }
    }

    func lap() { watch.lap(at: .now) }

    func reset() { watch.reset() }
}
