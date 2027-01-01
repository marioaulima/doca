import Foundation
import Testing
@testable import DocaCore

@Suite struct PeriodProgressTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test(arguments: [(2027, 365), (2028, 366), (2100, 365), (2000, 366)])
    func knowsLeapYears(year: Int, days: Int) {
        let progress = PeriodProgress(.year, at: date(year, 1, 1), calendar: calendar)
        #expect(progress.totalDays == days)
        #expect(progress.fraction == 0)
        #expect(progress.dayNumber == 1)
        #expect(progress.daysLeft == days - 1)
    }

    @Test func leapDayMovesTheRestOfTheYear() {
        #expect(PeriodProgress(.year, at: date(2028, 3, 1), calendar: calendar).dayNumber == 61)
        #expect(PeriodProgress(.year, at: date(2027, 3, 1), calendar: calendar).dayNumber == 60)
    }

    @Test func theLastDayHasNoDaysLeftButIsNotOver() {
        let progress = PeriodProgress(.year, at: date(2027, 12, 31, 12), calendar: calendar)
        #expect(progress.daysLeft == 0)
        #expect(progress.fraction < 1)
        #expect(progress.percent == 99)
    }

    @Test func halfAMonthAndHalfADay() {
        let month = PeriodProgress(.month, at: date(2028, 2, 15, 12), calendar: calendar)
        #expect(month.totalDays == 29)
        #expect(month.fraction == 0.5)
        let day = PeriodProgress(.day, at: date(2027, 6, 1, 12), calendar: calendar)
        #expect(day.fraction == 0.5)
        #expect(day.totalDays == 1)
    }

    @Test func aShortDaylightSavingDayIsStillWhole() {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        // Clocks jump from 2:00 to 3:00 on this day, so it lasts 23 hours.
        let noon = newYork.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 12))!
        let day = PeriodProgress(.day, at: noon, calendar: newYork)
        #expect(abs(day.fraction - 11.0 / 23.0) < 0.0001)
    }
}
