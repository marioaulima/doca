//
//  WidgetText.swift
//  Doca
//

import Foundation

/// A number and its unit, kept apart so the unit can be drawn smaller.
nonisolated struct ScaledAmount: Equatable, Sendable {
    let number: String
    let unit: String
}

nonisolated enum WidgetText {
    /// "1:05", or "1:00:00" from one hour up. Rounds down.
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let (hours, minutes, rest) = (total / 3_600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    /// Rounds up, so a countdown reads 0:00 only when it is over.
    static func countdown(_ seconds: TimeInterval) -> String {
        duration(seconds.rounded(.up))
    }

    static func tenths(_ seconds: TimeInterval) -> String {
        ".\(Int(max(0, seconds) * 10) % 10)"
    }

    static func speed(_ bytesPerSecond: Double) -> ScaledAmount {
        var value = max(0, bytesPerSecond) / 1_000
        var units = ["KB/s", "MB/s", "GB/s"][...]
        // 999.5 would be written as 1000.
        while value >= 999.5, units.count > 1 {
            value /= 1_000
            units.removeFirst()
        }
        return ScaledAmount(number: short(value), unit: units.first ?? "")
    }

    /// Memory in GB as printed on the box, where 16 GB is 2^34 bytes.
    static func gibibytes(_ bytes: UInt64) -> String {
        short(Double(bytes) / 1_073_741_824, wholeFrom: 100)
    }

    /// One decimal for small numbers, none when it is zero or not needed.
    private static func short(_ value: Double, wholeFrom limit: Double = 10) -> String {
        let text = String(format: value >= limit ? "%.0f" : "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}

/// One moment read off a clock, for digits and for hands.
nonisolated struct ClockReading: Equatable, Sendable {
    let hour: Int
    let minute: Int
    let second: Int
    let uses24Hour: Bool

    init(date: Date, calendar: Calendar, uses24Hour: Bool) {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        hour = parts.hour ?? 0
        minute = parts.minute ?? 0
        second = parts.second ?? 0
        self.uses24Hour = uses24Hour
    }

    var isAfternoon: Bool { hour >= 12 }
    var hourText: String {
        uses24Hour ? String(format: "%02d", hour) : String(hour % 12 == 0 ? 12 : hour % 12)
    }
    var minuteText: String { String(format: "%02d", minute) }
    var secondText: String { String(format: "%02d", second) }
    var time: String { "\(hourText):\(minuteText)" }
    /// "AM", "PM", or nil on a 24-hour clock.
    var periodText: String? {
        uses24Hour ? nil : isAfternoon ? String(localized: "PM") : String(localized: "AM")
    }

    /// Degrees clockwise from 12.
    var secondAngle: Double { Double(second) * 6 }
    var minuteAngle: Double { Double(minute) * 6 + secondAngle / 60 }
    var hourAngle: Double { Double(hour % 12) * 30 + minuteAngle / 12 }

    /// Whether the person's region writes time without AM and PM.
    static func prefers24Hour(_ locale: Locale) -> Bool {
        switch locale.hourCycle {
        case .zeroToTwentyThree, .oneToTwentyFour: true
        default: false
        }
    }
}
