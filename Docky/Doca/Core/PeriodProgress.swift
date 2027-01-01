//
//  PeriodProgress.swift
//  Doca
//

import Foundation

/// How much of a year, month or day has gone by.
nonisolated struct PeriodProgress: Equatable, Sendable {
    enum Period: Sendable {
        case year
        case month
        case day

        fileprivate var component: Calendar.Component {
            switch self {
            case .year: .year
            case .month: .month
            case .day: .day
            }
        }
    }

    /// 0 at the start of the period and always below 1 inside it.
    let fraction: Double
    let totalDays: Int
    /// Today's position in the period, starting at 1.
    let dayNumber: Int

    /// Full days after today.
    var daysLeft: Int { totalDays - dayNumber }
    /// Rounded down, so it says 100% only when the period is over.
    var percent: Int { Int(fraction * 100) }

    init(_ period: Period, at now: Date, calendar: Calendar) {
        guard let interval = calendar.dateInterval(of: period.component, for: now), interval.duration > 0 else {
            fraction = 0
            totalDays = 1
            dayNumber = 1
            return
        }
        fraction = now.timeIntervalSince(interval.start) / interval.duration
        totalDays = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 1
        dayNumber = (calendar.dateComponents([.day], from: interval.start, to: now).day ?? 0) + 1
    }
}
