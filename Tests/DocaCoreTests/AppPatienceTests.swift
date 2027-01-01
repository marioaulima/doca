import Foundation
import Testing
@testable import DocaCore

@Suite struct AppPatienceTests {
    private enum Answer { case fine, incomplete }

    private final class Clock {
        var now: TimeInterval = 100
    }

    private func ask(_ patience: inout AppPatience, _ answer: Answer, after delay: TimeInterval) -> Answer? {
        let clock = Clock()
        return patience.ask(clock: { clock.now }, isIncomplete: { $0 == .incomplete }) {
            clock.now += delay
            return answer
        }
    }

    @Test func aStuckAppIsAskedOnce() {
        var patience = AppPatience(timeout: 0.25)
        #expect(ask(&patience, .incomplete, after: 0.25) == .incomplete)
        #expect(patience.isExhausted)
        #expect(ask(&patience, .fine, after: 0) == nil)
    }

    @Test func aQuickRefusalIsNotATimeout() {
        var patience = AppPatience(timeout: 0.25)
        #expect(ask(&patience, .incomplete, after: 0.01) == .incomplete)
        #expect(!patience.isExhausted)
        #expect(ask(&patience, .fine, after: 0) == .fine)
    }

    @Test func aSlowAnswerIsStillAnAnswer() {
        var patience = AppPatience(timeout: 0.25)
        #expect(ask(&patience, .fine, after: 0.24) == .fine)
        #expect(!patience.isExhausted)
    }
}
