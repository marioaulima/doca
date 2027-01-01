import Foundation
import Testing
@testable import DocaCore

@Suite struct WidgetTextTests {
    @Test(arguments: [(0, "0:00"), (9, "0:09"), (65, "1:05"), (3_599, "59:59"), (3_600, "1:00:00"), (36_065, "10:01:05")])
    func writesDurations(seconds: TimeInterval, text: String) {
        #expect(WidgetText.duration(seconds) == text)
    }

    @Test func aCountdownShowsZeroOnlyWhenItIsOver() {
        #expect(WidgetText.countdown(300) == "5:00")
        #expect(WidgetText.countdown(299.2) == "5:00")
        #expect(WidgetText.countdown(0.4) == "0:01")
        #expect(WidgetText.countdown(0) == "0:00")
    }

    @Test func writesTenths() {
        #expect(WidgetText.tenths(65.29) == ".2")
        #expect(WidgetText.tenths(0) == ".0")
    }

    @Test func writesSpeeds() {
        #expect(WidgetText.speed(0) == ScaledAmount(number: "0", unit: "KB/s"))
        #expect(WidgetText.speed(300) == ScaledAmount(number: "0.3", unit: "KB/s"))
        #expect(WidgetText.speed(5_000) == ScaledAmount(number: "5", unit: "KB/s"))
        #expect(WidgetText.speed(999_999) == ScaledAmount(number: "1", unit: "MB/s"))
        #expect(WidgetText.speed(2_440_000) == ScaledAmount(number: "2.4", unit: "MB/s"))
        #expect(WidgetText.speed(48_000_000) == ScaledAmount(number: "48", unit: "MB/s"))
        #expect(WidgetText.speed(1_200_000_000) == ScaledAmount(number: "1.2", unit: "GB/s"))
    }

    @Test func writesMemoryTheWayMacsAreSold() {
        #expect(WidgetText.gibibytes(17_179_869_184) == "16")
        #expect(WidgetText.gibibytes(13_314_398_618) == "12.4")
    }
}

@Suite struct ClockReadingTests {
    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func reading(_ hour: Int, _ minute: Int, twentyFour: Bool) -> ClockReading {
        let date = utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: hour, minute: minute, second: 7))!
        return ClockReading(date: date, calendar: utc, uses24Hour: twentyFour)
    }

    @Test func writesTwelveHourTime() {
        #expect(reading(0, 5, twentyFour: false).time == "12:05")
        #expect(reading(0, 5, twentyFour: false).isAfternoon == false)
        #expect(reading(12, 0, twentyFour: false).time == "12:00")
        #expect(reading(12, 0, twentyFour: false).isAfternoon)
        #expect(reading(15, 41, twentyFour: false).time == "3:41")
    }

    @Test func writesTwentyFourHourTime() {
        #expect(reading(0, 5, twentyFour: true).time == "00:05")
        #expect(reading(15, 41, twentyFour: true).time == "15:41")
        #expect(reading(15, 41, twentyFour: true).secondText == "07")
    }

    @Test func pointsTheHands() {
        let reading = reading(3, 30, twentyFour: true)
        #expect(abs(reading.hourAngle - 105.0583) < 0.001)
        #expect(abs(reading.minuteAngle - 180.7) < 0.001)
        #expect(reading.secondAngle == 42)
    }
}

@Suite struct WorldCityTests {
    private let local = TimeZone(identifier: "America/Sao_Paulo")!

    @Test(arguments: WorldCity.all)
    func everyCityHasARealTimeZone(city: WorldCity) {
        #expect(TimeZone(identifier: city.timeZoneIdentifier) != nil)
        #expect(!city.name.isEmpty)
        #expect(city.shortName.count <= 3)
    }

    @Test func citiesAreUnique() {
        #expect(Set(WorldCity.all.map(\.id)).count == WorldCity.all.count)
        #expect(Set(WorldCity.all.map(\.name)).count == WorldCity.all.count)
    }

    @Test func defaultsAreInTheList() {
        #expect(WorldCity.defaults.count == 3)
    }

    @Test func comparesWithTheLocalTime() throws {
        // 22:00 on January 1 in São Paulo is already January 2 in Tokyo.
        let date = Date(timeIntervalSince1970: 1_798_851_600)
        let tokyo = try #require(WorldCity.city(id: "Asia/Tokyo"))
        #expect(tokyo.hoursAhead(of: local, at: date) == 12)
        #expect(tokyo.dayOffset(from: local, at: date) == 1)
        #expect(tokyo.offsetText(from: local, at: date) == "+12h")

        let kolkata = try #require(WorldCity.city(id: "Asia/Kolkata"))
        #expect(kolkata.offsetText(from: local, at: date) == "+8:30h")

        let home = try #require(WorldCity.city(id: "America/Sao_Paulo"))
        #expect(home.hoursAhead(of: local, at: date) == 0)
        #expect(home.dayOffset(from: local, at: date) == 0)
    }

    @Test func followsDaylightSaving() throws {
        let newYork = try #require(WorldCity.city(id: "America/New_York"))
        #expect(newYork.hoursAhead(of: local, at: Date(timeIntervalSince1970: 1_798_851_600)) == -2)
        #expect(newYork.hoursAhead(of: local, at: Date(timeIntervalSince1970: 1_814_400_000)) == -1)
    }
}
