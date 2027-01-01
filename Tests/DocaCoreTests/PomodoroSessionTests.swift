import Foundation
import Testing
@testable import DocaCore

@Suite struct PomodoroSessionTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let plan = PomodoroPlan(focus: 1_500, shortBreak: 300, longBreak: 900)

    @Test func beginsReadyToFocus() {
        let session = PomodoroSession()
        #expect(session.phase == .focus)
        #expect(!session.isRunning)
        #expect(session.remaining(at: start, plan: plan) == 1_500)
        #expect(session.progress(at: start) == 0)
    }

    @Test func aFinishedFocusLeadsToABreakThatWaits() {
        var session = PomodoroSession()
        session.start(at: start, plan: plan)
        #expect(session.remaining(at: start + 600, plan: plan) == 900)
        #expect(session.collectFinishedPhase(at: start + 1_499) == nil)
        #expect(session.collectFinishedPhase(at: start + 1_500) == .focus)
        #expect(session.phase == .shortBreak)
        #expect(!session.isRunning)
        #expect(session.completedFocusCount == 1)
        #expect(session.remaining(at: start + 9_000, plan: plan) == 300)
    }

    @Test func aPhaseThatEndedDuringSleepIsReportedOnce() {
        var session = PomodoroSession()
        session.start(at: start, plan: plan)
        #expect(session.collectFinishedPhase(at: start + 80_000) == .focus)
        #expect(session.collectFinishedPhase(at: start + 80_001) == nil)
        #expect(session.completedFocusCount == 1)
    }

    @Test func theFourthFocusEarnsALongBreak() {
        var session = PomodoroSession()
        var now = start
        for round in 1...4 {
            session.start(at: now, plan: plan)
            now += 1_500
            #expect(session.collectFinishedPhase(at: now) == .focus)
            #expect(session.phase == (round == 4 ? .longBreak : .shortBreak))
            session.start(at: now, plan: plan)
            now += 900
            #expect(session.collectFinishedPhase(at: now) != nil)
            #expect(session.phase == .focus)
        }
        #expect(session.completedFocusCount == 0)
    }

    @Test func pausesAndResumes() {
        var session = PomodoroSession()
        session.start(at: start, plan: plan)
        session.pause(at: start + 500)
        #expect(session.isPaused)
        #expect(session.remaining(at: start + 5_000, plan: plan) == 1_000)
        session.start(at: start + 5_000, plan: plan)
        #expect(session.endDate == start + 6_000)
    }

    @Test func changingThePlanDoesNotMoveARunningPhase() {
        var session = PomodoroSession()
        session.start(at: start, plan: plan)
        let other = PomodoroPlan(focus: 60, shortBreak: 60, longBreak: 60)
        #expect(session.remaining(at: start + 100, plan: other) == 1_400)
    }

    @Test func skippingAFocusDoesNotCountIt() {
        var session = PomodoroSession()
        session.start(at: start, plan: plan)
        session.skip(at: start + 10)
        #expect(session.phase == .shortBreak)
        #expect(session.completedFocusCount == 0)
        session.skip(at: start + 11)
        #expect(session.phase == .focus)
    }

    @Test func aLongAbsenceStartsANewCycle() {
        var session = PomodoroSession()
        session.start(at: start, plan: plan)
        _ = session.collectFinishedPhase(at: start + 1_500)
        session.beginNewCycleIfStale(at: start + 3_000)
        #expect(session.completedFocusCount == 1)
        session.beginNewCycleIfStale(at: start + 1_500 + PomodoroSession.staleInterval)
        #expect(session == PomodoroSession())
    }

    @Test func aRunningPhaseIsNeverStale() {
        var session = PomodoroSession()
        session.start(at: start, plan: plan)
        session.beginNewCycleIfStale(at: start + 1_000_000)
        #expect(session.isRunning)
    }

    @Test func survivesARelaunch() throws {
        var session = PomodoroSession()
        session.start(at: start, plan: plan)
        let restored = try JSONDecoder().decode(PomodoroSession.self, from: JSONEncoder().encode(session))
        #expect(restored == session)
    }
}
