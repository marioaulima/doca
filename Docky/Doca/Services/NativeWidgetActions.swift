//
//  NativeWidgetActions.swift
//  Doca
//

import Foundation

/// What a click on one of Doca's widgets does, what its context menu adds,
/// and which settings it offers.
enum NativeWidgetActions {
    private static let clockBundleIdentifier = "com.apple.clock"

    static func handleTap(on widget: NativeWidget, settings: WidgetSettings) {
        let options = NativeWidgetOptions(settings)
        switch widget {
        case .digitalClock, .analogClock, .worldClock:
            WorkspaceService.shared.activateOrOpen(bundleIdentifier: clockBundleIdentifier)
        case .timer:
            TimerWidgetService.shared.toggle(defaultDuration: options.timerDuration)
        case .stopwatch:
            StopwatchWidgetService.shared.toggle()
        case .pomodoro:
            PomodoroWidgetService.shared.toggle(plan: options.pomodoroPlan)
        case .water:
            WaterWidgetService.shared.addGlass()
        case .clipboard:
            ClipboardWidgetService.shared.copyMostRecent()
        case .cpu, .memory, .network:
            SystemStatusService.shared.openInActivityMonitor()
        case .yearProgress:
            break
        }
    }

    static func contextActions(for widget: NativeWidget, settings: WidgetSettings) -> [ContextAction] {
        switch widget {
        case .timer:
            let service = TimerWidgetService.shared
            var actions = TimerWidgetService.presetMinutes.map { minutes in
                ContextAction.action(String(localized: "Start \(minutes) min")) {
                    service.start(duration: TimeInterval(minutes * 60))
                }
            }
            if service.timer != nil {
                actions += [.divider, .action(String(localized: "Reset")) { service.reset() }]
            }
            return actions
        case .stopwatch:
            let service = StopwatchWidgetService.shared
            var actions: [ContextAction] = []
            if service.watch.isRunning {
                actions.append(.action(String(localized: "Lap")) { service.lap() })
            }
            if !service.watch.isPristine {
                actions.append(.action(String(localized: "Reset")) { service.reset() })
            }
            return actions
        case .pomodoro:
            let service = PomodoroWidgetService.shared
            let skipTitle = service.session.phase == .focus
                ? String(localized: "Skip to Break")
                : String(localized: "Skip to Focus")
            return [
                .action(skipTitle) { service.skip() },
                .action(String(localized: "Reset")) { service.reset() },
            ]
        case .water:
            let service = WaterWidgetService.shared
            guard service.glassesToday > 0 else { return [] }
            return [
                .action(String(localized: "Remove a Glass")) { service.removeGlass() },
                .action(String(localized: "Reset Today")) { service.resetToday() },
            ]
        case .clipboard:
            let service = ClipboardWidgetService.shared
            guard !service.history.entries.isEmpty else { return [] }
            return [.action(String(localized: "Clear History"), isDestructive: true) { service.clear() }]
        case .digitalClock, .analogClock, .worldClock, .yearProgress, .cpu, .memory, .network:
            return []
        }
    }

    static func settingsSchema(for widget: NativeWidget) -> [WidgetSettingsField] {
        NativeWidgetOptions.schema(for: widget)
    }
}
