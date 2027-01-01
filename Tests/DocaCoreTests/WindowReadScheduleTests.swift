import Foundation
import Testing
@testable import DocaCore

@Suite struct WindowReadScheduleTests {
    /// Starts a read and returns its ticket.
    private func startRead(_ schedule: inout WindowReadSchedule) throws -> Int {
        guard case .read(let ticket) = schedule.request(.now) else {
            Issue.record("expected a read to start")
            throw CancellationError()
        }
        return ticket
    }

    @Test func urgentRequestReadsAtOnce() {
        var schedule = WindowReadSchedule()
        #expect(schedule.request(.now) == .read(ticket: 1))
    }

    @Test func burstBecomesOneDelayedRead() {
        var schedule = WindowReadSchedule()
        #expect(schedule.request(.soon) == .wait(WindowReadSchedule.burstDelay, ticket: 1))
        #expect(schedule.request(.soon) == .none)
        #expect(schedule.request(.soon) == .none)
        #expect(schedule.waitEnded(ticket: 1) == .read(ticket: 2))
    }

    @Test func urgentRequestReplacesTheWait() {
        var schedule = WindowReadSchedule()
        _ = schedule.request(.soon)
        #expect(schedule.request(.now) == .read(ticket: 2))
        #expect(schedule.waitEnded(ticket: 1) == .none)
    }

    @Test func eventsDuringAReadAreReadAfterwards() throws {
        var schedule = WindowReadSchedule()
        let ticket = try startRead(&schedule)
        #expect(schedule.request(.soon) == .none)
        #expect(schedule.finish(ticket: ticket, failed: false)
            == .apply(next: .wait(WindowReadSchedule.burstDelay, ticket: 2)))
    }

    @Test func urgentEventDuringAReadWinsOverABurst() throws {
        var schedule = WindowReadSchedule()
        let ticket = try startRead(&schedule)
        _ = schedule.request(.now)
        _ = schedule.request(.soon)
        #expect(schedule.finish(ticket: ticket, failed: false) == .apply(next: .read(ticket: 2)))
    }

    @Test func quietReadLeavesNothingScheduled() throws {
        var schedule = WindowReadSchedule()
        let ticket = try startRead(&schedule)
        #expect(schedule.finish(ticket: ticket, failed: false) == .apply(next: .none))
        #expect(schedule.request(.now) == .read(ticket: 2))
    }

    @Test func resultOlderThanADirectChangeIsReadAgain() throws {
        var schedule = WindowReadSchedule()
        let ticket = try startRead(&schedule)
        schedule.listChanged()
        #expect(schedule.finish(ticket: ticket, failed: false) == .discard(next: .read(ticket: 2)))
        #expect(schedule.finish(ticket: 2, failed: false) == .apply(next: .none))
    }

    @Test func directChangeWithoutAReadChangesNothing() throws {
        var schedule = WindowReadSchedule()
        schedule.listChanged()
        let ticket = try startRead(&schedule)
        #expect(schedule.finish(ticket: ticket, failed: false) == .apply(next: .none))
    }

    @Test func failedReadsAreRetriedLessAndLessOften() throws {
        var schedule = WindowReadSchedule()
        var ticket = try startRead(&schedule)
        for delay in WindowReadSchedule.retryDelays {
            guard case .discard(.wait(let wait, let waitTicket)) = schedule.finish(ticket: ticket, failed: true),
                  case .read(let next) = schedule.waitEnded(ticket: waitTicket) else {
                Issue.record("expected a retry")
                return
            }
            #expect(wait == delay)
            ticket = next
        }
        #expect(schedule.finish(ticket: ticket, failed: true) == .discard(next: .none))
    }

    @Test func eventsDuringTheLastFailedReadAreNotForgotten() throws {
        var schedule = WindowReadSchedule()
        var ticket = try startRead(&schedule)
        for _ in WindowReadSchedule.retryDelays {
            guard case .discard(.wait(_, let waitTicket)) = schedule.finish(ticket: ticket, failed: true),
                  case .read(let next) = schedule.waitEnded(ticket: waitTicket) else {
                Issue.record("expected a retry")
                return
            }
            ticket = next
        }
        _ = schedule.request(.now)
        let last = try #require(WindowReadSchedule.retryDelays.last)
        guard case .discard(.wait(let wait, _)) = schedule.finish(ticket: ticket, failed: true) else {
            Issue.record("expected one more retry")
            return
        }
        #expect(wait == last)
    }

    @Test func anEventCutsALongRetryShort() throws {
        var schedule = WindowReadSchedule()
        let ticket = try startRead(&schedule)
        _ = schedule.finish(ticket: ticket, failed: true)
        guard case .wait(let wait, _) = schedule.request(.soon) else {
            Issue.record("expected a short wait")
            return
        }
        #expect(wait == WindowReadSchedule.burstDelay)
    }

    @Test func successStartsTheRetriesOver() throws {
        var schedule = WindowReadSchedule()
        var ticket = try startRead(&schedule)
        _ = schedule.finish(ticket: ticket, failed: true)
        ticket = try startRead(&schedule)
        #expect(schedule.finish(ticket: ticket, failed: false) == .apply(next: .none))
        ticket = try startRead(&schedule)
        guard case .discard(.wait(let wait, _)) = schedule.finish(ticket: ticket, failed: true) else {
            Issue.record("expected a retry")
            return
        }
        #expect(wait == WindowReadSchedule.retryDelays[0])
    }

    @Test func cancelledReadIsIgnoredEvenAfterANewOneStarts() throws {
        var schedule = WindowReadSchedule()
        let old = try startRead(&schedule)
        schedule.cancel()
        #expect(schedule.finish(ticket: old, failed: false) == .ignore)
        let new = try startRead(&schedule)
        #expect(schedule.finish(ticket: old, failed: false) == .ignore)
        #expect(schedule.finish(ticket: new, failed: false) == .apply(next: .none))
    }

    @Test func anAppIsStuckUntilItAnswersARead() throws {
        var schedule = WindowReadSchedule()
        let ticket = try startRead(&schedule)
        #expect(!schedule.isStuck)
        _ = schedule.finish(ticket: ticket, failed: true)
        #expect(schedule.isStuck)
        let next = try startRead(&schedule)
        #expect(schedule.isStuck)
        #expect(schedule.finish(ticket: next, failed: false) == .apply(next: .none))
        #expect(!schedule.isStuck)
    }

    @Test func aReadFromBeforeTheAppGotStuckDoesNotClearIt() throws {
        var schedule = WindowReadSchedule()
        let ticket = try startRead(&schedule)
        schedule.callTimedOut()
        #expect(schedule.finish(ticket: ticket, failed: false) == .discard(next: .read(ticket: 2)))
        #expect(schedule.isStuck)
        _ = schedule.finish(ticket: 2, failed: false)
        #expect(!schedule.isStuck)
    }

    @Test func hidingAStuckAppDoesNotMakeItAnswer() {
        var schedule = WindowReadSchedule()
        schedule.callTimedOut()
        schedule.cancel()
        #expect(schedule.isStuck)
    }
}
