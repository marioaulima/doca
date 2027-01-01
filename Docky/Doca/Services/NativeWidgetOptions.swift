//
//  NativeWidgetOptions.swift
//  Doca
//

import Foundation

/// A widget's saved settings, with defaults filled in and numbers kept within
/// reason. Also describes the form that edits them.
struct NativeWidgetOptions {
    private enum Key {
        static let hourCycle = "hourCycle"
        static let showsSeconds = "showsSeconds"
        static let showsSecondsHand = "showsSecondsHand"
        static let cities = ["city1", "city2", "city3"]
        static let timerMinutes = "timerMinutes"
        static let focusMinutes = "focusMinutes"
        static let shortBreakMinutes = "shortBreakMinutes"
        static let longBreakMinutes = "longBreakMinutes"
        static let dailyGoal = "dailyGoal"
        static let glassSize = "glassSize"
    }

    private static let noCity = "none"

    private let settings: WidgetSettings

    init(_ settings: WidgetSettings) {
        self.settings = settings
    }

    // MARK: Values

    var uses24Hour: Bool {
        switch settings.string(Key.hourCycle) {
        case "12": false
        case "24": true
        default: ClockReading.prefers24Hour(.autoupdatingCurrent)
        }
    }

    var showsSeconds: Bool { settings.bool(Key.showsSeconds) ?? false }
    var showsSecondsHand: Bool { settings.bool(Key.showsSecondsHand) ?? true }

    var cities: [WorldCity] {
        zip(Key.cities, WorldCity.defaults).reduce(into: []) { cities, pair in
            let id = settings.string(pair.0) ?? pair.1.id
            guard id != Self.noCity else { return }
            let city = WorldCity.city(id: id) ?? pair.1
            // The same city picked twice shows once.
            if !cities.contains(city) { cities.append(city) }
        }
    }

    var timerDuration: TimeInterval { minutes(Key.timerMinutes, 5, 1...1_440) }

    var pomodoroPlan: PomodoroPlan {
        PomodoroPlan(
            focus: minutes(Key.focusMinutes, 25, 1...180),
            shortBreak: minutes(Key.shortBreakMinutes, 5, 1...180),
            longBreak: minutes(Key.longBreakMinutes, 15, 1...180)
        )
    }

    /// In glasses.
    var dailyGoal: Int { Int(number(Key.dailyGoal, 8, 1...30).rounded()) }
    /// In milliliters.
    var glassSize: Int { Int(number(Key.glassSize, 250, 50...2_000).rounded()) }

    private func minutes(_ key: String, _ fallback: Double, _ range: ClosedRange<Double>) -> TimeInterval {
        number(key, fallback, range) * 60
    }

    private func number(_ key: String, _ fallback: Double, _ range: ClosedRange<Double>) -> Double {
        guard let value = settings.double(key), value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    // MARK: Form

    /// `NativeWidget.hasSettings` must be true exactly when this is not empty.
    static func schema(for widget: NativeWidget) -> [WidgetSettingsField] {
        switch widget {
        case .digitalClock:
            [hourCycleField, toggle(Key.showsSeconds, String(localized: "Show seconds"), false)]
        case .analogClock:
            [toggle(Key.showsSecondsHand, String(localized: "Show the seconds hand"), true)]
        case .worldClock:
            cityFields + [hourCycleField]
        case .timer:
            [number(Key.timerMinutes, String(localized: "Default length (minutes)"), 5)]
        case .pomodoro:
            [
                number(Key.focusMinutes, String(localized: "Focus (minutes)"), 25),
                number(Key.shortBreakMinutes, String(localized: "Short break (minutes)"), 5),
                number(Key.longBreakMinutes, String(localized: "Long break (minutes)"), 15),
            ]
        case .water:
            [
                number(Key.dailyGoal, String(localized: "Daily goal (glasses)"), 8),
                number(Key.glassSize, String(localized: "Glass size (ml)"), 250),
            ]
        case .stopwatch, .yearProgress, .clipboard, .cpu, .memory, .network:
            []
        }
    }

    private static var hourCycleField: WidgetSettingsField {
        WidgetSettingsField(
            id: Key.hourCycle,
            label: String(localized: "Time format"),
            type: .select,
            defaultValue: .string("automatic"),
            options: [
                .init(value: "automatic", label: String(localized: "Automatic")),
                .init(value: "12", label: String(localized: "12-hour")),
                .init(value: "24", label: String(localized: "24-hour")),
            ]
        )
    }

    private static var cityFields: [WidgetSettingsField] {
        let cities = WorldCity.all
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { WidgetSettingsField.Option(value: $0.id, label: $0.name) }
        let none = WidgetSettingsField.Option(value: noCity, label: String(localized: "None"))
        return zip(Key.cities, WorldCity.defaults).enumerated().map { index, pair in
            WidgetSettingsField(
                id: pair.0,
                label: String(localized: "City \(index + 1)"),
                type: .select,
                defaultValue: .string(pair.1.id),
                // The clock always shows at least one city.
                options: index == 0 ? cities : [none] + cities
            )
        }
    }

    private static func toggle(_ id: String, _ label: String, _ value: Bool) -> WidgetSettingsField {
        WidgetSettingsField(id: id, label: label, type: .toggle, defaultValue: .bool(value))
    }

    private static func number(_ id: String, _ label: String, _ value: Double) -> WidgetSettingsField {
        WidgetSettingsField(id: id, label: label, type: .number, defaultValue: .number(value))
    }
}
