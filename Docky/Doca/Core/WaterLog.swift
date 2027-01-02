//
//  WaterLog.swift
//  Doca
//

import Foundation

/// Glasses of water per calendar day. Today's count is looked up by date, so
/// it starts over at midnight on its own.
nonisolated struct WaterLog: Codable, Equatable, Sendable {
    struct Day: Equatable, Identifiable, Sendable {
        let day: Date
        let glasses: Int
        var id: Date { day }
    }

    static let keptDays = 14

    /// Keyed by local date, such as "2027-03-01", so that a trip to another
    /// time zone does not move water to a different day.
    private var glassesByDay: [String: Int] = [:]

    var storedDayCount: Int { glassesByDay.count }

    func glasses(at now: Date, calendar: Calendar) -> Int {
        glassesByDay[Self.key(now, calendar)] ?? 0
    }

    /// The last days including today, oldest first.
    func recentDays(_ count: Int, endingAt now: Date, calendar: Calendar) -> [Day] {
        (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { return nil }
            return Day(day: day, glasses: glasses(at: day, calendar: calendar))
        }
    }

    mutating func add(at now: Date, calendar: Calendar) {
        glassesByDay[Self.key(now, calendar), default: 0] += 1
        // The keys sort by date.
        for key in glassesByDay.keys.sorted().dropLast(Self.keptDays) {
            glassesByDay[key] = nil
        }
    }

    mutating func remove(at now: Date, calendar: Calendar) {
        let count = glasses(at: now, calendar: calendar)
        glassesByDay[Self.key(now, calendar)] = count > 1 ? count - 1 : nil
    }

    mutating func reset(at now: Date, calendar: Calendar) {
        glassesByDay[Self.key(now, calendar)] = nil
    }

    private static func key(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
