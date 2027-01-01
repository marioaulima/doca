import Foundation
import Testing
@testable import DocaCore

@Suite struct WaterLogTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
    }

    @Test func countsAndRemovesGlasses() {
        var log = WaterLog()
        log.add(at: date(1, 9), calendar: calendar)
        log.add(at: date(1, 12), calendar: calendar)
        #expect(log.glasses(at: date(1, 13), calendar: calendar) == 2)
        log.remove(at: date(1, 14), calendar: calendar)
        #expect(log.glasses(at: date(1, 14), calendar: calendar) == 1)
    }

    @Test func neverGoesBelowZero() {
        var log = WaterLog()
        log.remove(at: date(1, 9), calendar: calendar)
        #expect(log.glasses(at: date(1, 9), calendar: calendar) == 0)
    }

    @Test func aNewDayStartsAtZeroWithoutAnyoneTouchingIt() {
        var log = WaterLog()
        log.add(at: date(1, 23, 59), calendar: calendar)
        #expect(log.glasses(at: date(1, 23, 59), calendar: calendar) == 1)
        #expect(log.glasses(at: date(2, 0, 0), calendar: calendar) == 0)
        log.add(at: date(2, 8), calendar: calendar)
        #expect(log.glasses(at: date(2, 8), calendar: calendar) == 1)
    }

    @Test func recentDaysIncludeDaysWithoutWater() {
        var log = WaterLog()
        log.add(at: date(3, 8), calendar: calendar)
        log.add(at: date(5, 8), calendar: calendar)
        log.add(at: date(5, 9), calendar: calendar)
        let days = log.recentDays(3, endingAt: date(5, 20), calendar: calendar)
        #expect(days.map(\.glasses) == [1, 0, 2])
        #expect(days.last.map { calendar.isDate($0.day, inSameDayAs: date(5, 20)) } == true)
    }

    @Test func resetClearsOnlyToday() {
        var log = WaterLog()
        log.add(at: date(4, 8), calendar: calendar)
        log.add(at: date(5, 8), calendar: calendar)
        log.reset(at: date(5, 9), calendar: calendar)
        #expect(log.recentDays(2, endingAt: date(5, 9), calendar: calendar).map(\.glasses) == [1, 0])
    }

    @Test func forgetsOldDays() {
        var log = WaterLog()
        for day in 1...28 {
            log.add(at: date(day, 8), calendar: calendar)
        }
        #expect(log.storedDayCount == WaterLog.keptDays)
        #expect(log.glasses(at: date(28, 9), calendar: calendar) == 1)
    }

    @Test func survivesARelaunch() throws {
        var log = WaterLog()
        log.add(at: date(1, 9), calendar: calendar)
        let restored = try JSONDecoder().decode(WaterLog.self, from: JSONEncoder().encode(log))
        #expect(restored.glasses(at: date(1, 10), calendar: calendar) == 1)
    }
}
