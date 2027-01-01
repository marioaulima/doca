import Foundation
import Testing
@testable import DocaCore

@Suite struct RegistrationScheduleTests {
    /// Fails every attempt and returns how long each wait was.
    private func failUntilItGivesUp(_ schedule: inout RegistrationSchedule, from first: RegistrationSchedule.Step) -> [TimeInterval] {
        var waits: [TimeInterval] = []
        var step = first
        while case .register(let ticket) = step, waits.count < 20 {
            guard case .wait(let delay, let wait) = schedule.finish(ticket: ticket, succeeded: false).next else { break }
            waits.append(delay)
            step = schedule.waitEnded(ticket: wait)
        }
        return waits
    }

    @Test func anAppThatNeverAnswersIsLeftAlone() {
        var schedule = RegistrationSchedule()
        let first = schedule.request()
        #expect(first == .register(ticket: 1))
        #expect(failUntilItGivesUp(&schedule, from: first) == RegistrationSchedule.retryDelays)
    }

    @Test func itIsAskedAgainOnceSomethingHappensToIt() {
        var schedule = RegistrationSchedule()
        _ = failUntilItGivesUp(&schedule, from: schedule.request())

        let again = schedule.request()
        guard case .register = again else {
            Issue.record("the app is never followed")
            return
        }
        #expect(failUntilItGivesUp(&schedule, from: again) == RegistrationSchedule.retryDelays)
    }

    @Test func aFollowedAppIsNotAskedAgain() {
        var schedule = RegistrationSchedule()
        _ = schedule.request()
        #expect(schedule.finish(ticket: 1, succeeded: true) == .init(readsWindows: true, next: .none))
        #expect(schedule.request() == .none)
    }

    @Test func somethingHappeningCutsTheWaitShort() {
        var schedule = RegistrationSchedule()
        _ = schedule.request()
        #expect(schedule.finish(ticket: 1, succeeded: false).next == .wait(RegistrationSchedule.retryDelays[0], ticket: 2))
        #expect(schedule.request() == .register(ticket: 3))
        #expect(schedule.waitEnded(ticket: 2) == .none)
    }

    @Test func somethingHappeningDuringAnAttemptStartsTheRetriesOver() {
        var schedule = RegistrationSchedule()
        _ = schedule.request()
        _ = schedule.finish(ticket: 1, succeeded: false)
        _ = schedule.waitEnded(ticket: 2)
        #expect(schedule.request() == .none)
        #expect(schedule.finish(ticket: 3, succeeded: false).next == .wait(RegistrationSchedule.retryDelays[0], ticket: 4))
    }

    @Test func windowsAreReadOnceForAnAppThatCannotBeFollowed() {
        var schedule = RegistrationSchedule()
        _ = schedule.request()
        #expect(schedule.finish(ticket: 1, succeeded: false).readsWindows)
        _ = schedule.waitEnded(ticket: 2)
        #expect(!schedule.finish(ticket: 3, succeeded: false).readsWindows)
    }

    @Test func anAnswerFromBeforeItWasDroppedChangesNothing() {
        var schedule = RegistrationSchedule()
        _ = schedule.request()
        schedule.cancel()
        #expect(schedule.finish(ticket: 1, succeeded: true) == .init(readsWindows: false, next: .none))
        #expect(schedule.request() == .register(ticket: 2))
        #expect(schedule.finish(ticket: 1, succeeded: true) == .init(readsWindows: false, next: .none))
    }
}
