//
//  NativeWidget.swift
//  Doca
//

import Foundation

/// Groups widgets in the gallery sidebar.
nonisolated enum WidgetCategory: String, CaseIterable, Identifiable, Sendable {
    case clocks
    case productivity
    case system
    case media
    case lifestyle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clocks: String(localized: "Clocks")
        case .productivity: String(localized: "Productivity")
        case .system: String(localized: "System")
        case .media: String(localized: "Media")
        case .lifestyle: String(localized: "Lifestyle")
        }
    }

    var symbolName: String {
        switch self {
        case .clocks: "clock"
        case .productivity: "checkmark.circle"
        case .system: "cpu"
        case .media: "play.circle"
        case .lifestyle: "leaf"
        }
    }
}

/// Widgets that ship with Doca. Each one carries its own metadata, so adding
/// a widget means adding a case here and a view, not editing every switch
/// over `WidgetKind`.
nonisolated enum NativeWidget: String, CaseIterable, Identifiable, Hashable, Sendable {
    case digitalClock
    case analogClock
    case worldClock
    case timer
    case stopwatch
    case pomodoro
    case yearProgress
    case clipboard
    case cpu
    case memory
    case network
    case water

    /// Marks a persisted widget kind as one of ours.
    static let persistencePrefix = "doca:"

    var id: String { rawValue }

    var persistedValue: String { Self.persistencePrefix + rawValue }

    init?(persistedValue: String) {
        guard persistedValue.hasPrefix(Self.persistencePrefix) else { return nil }
        self.init(rawValue: String(persistedValue.dropFirst(Self.persistencePrefix.count)))
    }

    var ownerIdentifier: String { "io.github.marioaulima.doca.\(rawValue)" }

    var title: String {
        switch self {
        case .digitalClock: String(localized: "Digital Clock")
        case .analogClock: String(localized: "Analog Clock")
        case .worldClock: String(localized: "World Clock")
        case .timer: String(localized: "Timer")
        case .stopwatch: String(localized: "Stopwatch")
        case .pomodoro: String(localized: "Pomodoro")
        case .yearProgress: String(localized: "Year Progress")
        case .clipboard: String(localized: "Clipboard")
        case .cpu: String(localized: "CPU")
        case .memory: String(localized: "Memory")
        case .network: String(localized: "Network")
        case .water: String(localized: "Water")
        }
    }

    var subtitle: String {
        switch self {
        case .digitalClock: String(localized: "The time and today's date.")
        case .analogClock: String(localized: "A classic clock face with moving hands.")
        case .worldClock: String(localized: "The time in the cities you follow.")
        case .timer: String(localized: "Counts down and tells you when time is up.")
        case .stopwatch: String(localized: "Measures time, with laps.")
        case .pomodoro: String(localized: "Alternates focus sessions and breaks.")
        case .yearProgress: String(localized: "How much of the year, month and day has gone by.")
        case .clipboard: String(localized: "The last things you copied. Kept in memory only.")
        case .cpu: String(localized: "How busy the processor is.")
        case .memory: String(localized: "How much memory is in use.")
        case .network: String(localized: "Download and upload speed right now.")
        case .water: String(localized: "Counts the glasses of water you drink each day.")
        }
    }

    var symbolName: String {
        switch self {
        case .digitalClock: "clock"
        case .analogClock: "clock.fill"
        case .worldClock: "globe"
        case .timer: "timer"
        case .stopwatch: "stopwatch"
        case .pomodoro: "brain.head.profile"
        case .yearProgress: "calendar.badge.clock"
        case .clipboard: "doc.on.clipboard"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "arrow.up.arrow.down"
        case .water: "drop.fill"
        }
    }

    var category: WidgetCategory {
        switch self {
        case .digitalClock, .analogClock, .worldClock: .clocks
        case .timer, .stopwatch, .pomodoro, .yearProgress, .clipboard: .productivity
        case .cpu, .memory, .network: .system
        case .water: .lifestyle
        }
    }

    /// Widths the widget can take, in dock tiles.
    var supportedSpanCounts: [Int] { [1, 2, 3] }

    var defaultSpanCount: Int {
        switch self {
        case .analogClock: 1
        case .worldClock, .clipboard: 3
        default: 2
        }
    }

    /// Whether hovering opens the larger panel. An analog clock has nothing
    /// more to show at a larger size.
    var isExpandable: Bool { self != .analogClock }

    var hasSettings: Bool {
        switch self {
        case .digitalClock, .analogClock, .worldClock, .timer, .pomodoro, .water: true
        case .stopwatch, .yearProgress, .clipboard, .cpu, .memory, .network: false
        }
    }
}
