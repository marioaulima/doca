//
//  AppPatience.swift
//  Doca
//

import Foundation

/// Asks an app one thing after another and stops at the first call that times
/// out, so a stuck app costs one timeout and not one per question.
nonisolated struct AppPatience: Sendable {
    /// How long the app gets to answer each call.
    let timeout: TimeInterval
    private(set) var isExhausted = false

    init(timeout: TimeInterval) {
        self.timeout = timeout
    }

    /// Returns nil without asking once a call has timed out. Some apps say that
    /// they can't complete a call right away, so `isIncomplete` only counts
    /// when it took as long as the timeout.
    mutating func ask<Answer>(
        clock: () -> TimeInterval = { Double(DispatchTime.now().uptimeNanoseconds) / Double(NSEC_PER_SEC) },
        isIncomplete: (Answer) -> Bool,
        _ question: () -> Answer
    ) -> Answer? {
        guard !isExhausted else { return nil }
        let start = clock()
        let answer = question()
        if isIncomplete(answer), clock() - start >= timeout * 0.8 { isExhausted = true }
        return answer
    }
}
