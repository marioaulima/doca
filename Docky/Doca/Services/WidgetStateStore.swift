//
//  WidgetStateStore.swift
//  Doca
//

import AppKit
import Foundation

/// Keeps the state of Doca's widgets in the app's defaults, as JSON.
enum WidgetStateStore {
    enum Key: String {
        case timer = "doca.timer"
        case stopwatch = "doca.stopwatch"
        case pomodoro = "doca.pomodoro"
        case water = "doca.water"
    }

    static func load<State: Decodable>(_ key: Key) -> State? {
        UserDefaults.standard.data(forKey: key.rawValue)
            .flatMap { try? JSONDecoder().decode(State.self, from: $0) }
    }

    static func save<State: Encodable>(_ state: State?, _ key: Key) {
        UserDefaults.standard.set(state.flatMap { try? JSONEncoder().encode($0) }, forKey: key.rawValue)
    }
}

/// Calls back at a date, and again when the Mac wakes or its clock changes,
/// because a run loop timer does not count the time spent asleep.
final class WidgetAlarm {
    private let handler: () -> Void
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init(handler: @escaping () -> Void) {
        self.handler = handler
        for (center, name) in [
            (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
            (NotificationCenter.default, .NSSystemClockDidChange),
        ] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler() }
            })
        }
    }

    func schedule(for date: Date?) {
        timer?.invalidate()
        timer = nil
        guard let date else { return }
        let timer = Timer(fire: date, interval: 0, repeats: false) { [handler] _ in
            MainActor.assumeIsolated { handler() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

/// Plays one of the system's alert sounds. Needs no permission.
enum WidgetSound {
    private static var current: NSSound?

    static func play(_ name: NSSound.Name, repeatingFor duration: TimeInterval = 0) {
        stop()
        guard let sound = NSSound(named: name) else { return }
        current = sound
        sound.loops = duration > 0
        sound.play()
        guard duration > 0 else { return }
        Task {
            try? await Task.sleep(for: .seconds(duration))
            // Lets the last round ring out.
            sound.loops = false
        }
    }

    static func stop() {
        current?.stop()
        current = nil
    }
}
