//
//  WorldCity.swift
//  Doca
//

import Foundation

/// A city the world clock can show.
nonisolated struct WorldCity: Equatable, Identifiable, Sendable {
    let timeZoneIdentifier: String
    let name: String
    /// Up to three letters, for the narrowest tile.
    let shortName: String

    var id: String { timeZoneIdentifier }
    var timeZone: TimeZone { TimeZone(identifier: timeZoneIdentifier) ?? .gmt }

    private init(_ timeZoneIdentifier: String, _ name: String, _ shortName: String) {
        self.timeZoneIdentifier = timeZoneIdentifier
        self.name = name
        self.shortName = shortName
    }

    static func city(id: String) -> WorldCity? {
        all.first { $0.id == id }
    }

    static let defaults = ["America/Sao_Paulo", "America/New_York", "Europe/London"].compactMap(city(id:))

    /// From west to east.
    static let all: [WorldCity] = [
        WorldCity("Pacific/Honolulu", String(localized: "Honolulu"), "HNL"),
        WorldCity("America/Anchorage", String(localized: "Anchorage"), "ANC"),
        WorldCity("America/Los_Angeles", String(localized: "Los Angeles"), "LA"),
        WorldCity("America/Vancouver", String(localized: "Vancouver"), "VAN"),
        WorldCity("America/Denver", String(localized: "Denver"), "DEN"),
        WorldCity("America/Chicago", String(localized: "Chicago"), "CHI"),
        WorldCity("America/Mexico_City", String(localized: "Mexico City"), "MEX"),
        WorldCity("America/Bogota", String(localized: "Bogotá"), "BOG"),
        WorldCity("America/Lima", String(localized: "Lima"), "LIM"),
        WorldCity("America/New_York", String(localized: "New York"), "NY"),
        WorldCity("America/Toronto", String(localized: "Toronto"), "TOR"),
        WorldCity("America/Santiago", String(localized: "Santiago"), "SCL"),
        WorldCity("America/Argentina/Buenos_Aires", String(localized: "Buenos Aires"), "BUE"),
        WorldCity("America/Sao_Paulo", String(localized: "São Paulo"), "SP"),
        WorldCity("Europe/Lisbon", String(localized: "Lisbon"), "LIS"),
        WorldCity("Europe/London", String(localized: "London"), "LON"),
        WorldCity("Europe/Dublin", String(localized: "Dublin"), "DUB"),
        WorldCity("Africa/Lagos", String(localized: "Lagos"), "LOS"),
        WorldCity("Europe/Madrid", String(localized: "Madrid"), "MAD"),
        WorldCity("Europe/Paris", String(localized: "Paris"), "PAR"),
        WorldCity("Europe/Amsterdam", String(localized: "Amsterdam"), "AMS"),
        WorldCity("Europe/Berlin", String(localized: "Berlin"), "BER"),
        WorldCity("Europe/Rome", String(localized: "Rome"), "ROM"),
        WorldCity("Europe/Stockholm", String(localized: "Stockholm"), "STO"),
        WorldCity("Africa/Cairo", String(localized: "Cairo"), "CAI"),
        WorldCity("Africa/Johannesburg", String(localized: "Johannesburg"), "JNB"),
        WorldCity("Europe/Athens", String(localized: "Athens"), "ATH"),
        WorldCity("Europe/Istanbul", String(localized: "Istanbul"), "IST"),
        WorldCity("Africa/Nairobi", String(localized: "Nairobi"), "NBO"),
        WorldCity("Asia/Dubai", String(localized: "Dubai"), "DXB"),
        WorldCity("Asia/Karachi", String(localized: "Karachi"), "KHI"),
        WorldCity("Asia/Kolkata", String(localized: "Mumbai"), "BOM"),
        WorldCity("Asia/Dhaka", String(localized: "Dhaka"), "DAC"),
        WorldCity("Asia/Bangkok", String(localized: "Bangkok"), "BKK"),
        WorldCity("Asia/Jakarta", String(localized: "Jakarta"), "JKT"),
        WorldCity("Asia/Singapore", String(localized: "Singapore"), "SIN"),
        WorldCity("Asia/Hong_Kong", String(localized: "Hong Kong"), "HK"),
        WorldCity("Asia/Shanghai", String(localized: "Shanghai"), "SHA"),
        WorldCity("Asia/Seoul", String(localized: "Seoul"), "SEL"),
        WorldCity("Asia/Tokyo", String(localized: "Tokyo"), "TYO"),
        WorldCity("Australia/Sydney", String(localized: "Sydney"), "SYD"),
        WorldCity("Pacific/Auckland", String(localized: "Auckland"), "AKL"),
        WorldCity("Etc/GMT", String(localized: "UTC"), "UTC"),
    ]

    func hoursAhead(of other: TimeZone, at date: Date) -> Double {
        Double(timeZone.secondsFromGMT(for: date) - other.secondsFromGMT(for: date)) / 3_600
    }

    /// 1 when it is already tomorrow there, -1 when it is still yesterday.
    func dayOffset(from other: TimeZone, at date: Date) -> Int {
        // Days since 1970 on that wall clock.
        func day(in zone: TimeZone) -> Int {
            Int(((date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))) / 86_400).rounded(.down))
        }
        return day(in: timeZone) - day(in: other)
    }

    /// "+3h", "+5:30h" or "Same time".
    func offsetText(from other: TimeZone, at date: Date) -> String {
        let minutes = Int((hoursAhead(of: other, at: date) * 60).rounded())
        guard minutes != 0 else { return String(localized: "Same time") }
        let sign = minutes > 0 ? "+" : "\u{2212}"
        let (hours, rest) = (abs(minutes) / 60, abs(minutes) % 60)
        return rest == 0 ? "\(sign)\(hours)h" : "\(sign)\(hours):\(String(format: "%02d", rest))h"
    }
}
