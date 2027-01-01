import Testing
@testable import DocaCore

@Suite struct AppRequestsTests {
    private func tries(_ outcomes: AppRequests.Outcome...) -> Int {
        var count = 0
        AppRequests.keepTrying(4) {
            defer { count += 1 }
            return outcomes[min(count, outcomes.count - 1)]
        }
        return count
    }

    /// A "Save changes?" question keeps the app from answering the press that
    /// opened it.
    @Test func aPressWithoutAnswerIsNotRepeated() {
        #expect(tries(.unanswered) == 1)
        #expect(tries(.notDone, .notDone, .unanswered) == 3)
    }

    @Test func whatDidNotHappenIsTriedAgainAFewTimes() {
        #expect(tries(.notDone) == 4)
        #expect(tries(.notDone, .done) == 2)
        #expect(tries(.done) == 1)
    }

    @Test(arguments: 0...4)
    func everyStepReachesASlowAppOnceAndInOrder(stallsAt stall: Int) {
        let steps = ["shrink", "move", "resize", "restore"]
        // The app goes on to do everything it was sent, also late.
        var queue: [String] = []
        var isStuck = stall == 0
        let rest = AppRequests.sendInOrder(steps, isStuck: { isStuck }) { step in
            queue.append(step)
            isStuck = queue.count == stall
        }
        #expect(queue == Array(steps.prefix(stall)))
        #expect(queue + rest == steps)
    }

    @Test func anAppThatAnswersGetsEverythingAtOnce() {
        var sent: [Int] = []
        #expect(AppRequests.sendInOrder([1, 2, 3], isStuck: { false }) { sent.append($0) }.isEmpty)
        #expect(sent == [1, 2, 3])
    }
}
