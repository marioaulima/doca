//
//  AppRequests.swift
//  Doca
//

/// Rules for asking a slow app to change something.
///
/// A request that timed out isn't lost. It waits in the app's queue and
/// happens once the app wakes up. That queue only holds about five requests,
/// so sending one twice can push out another.
nonisolated enum AppRequests {
    enum Outcome: Equatable, Sendable {
        case done
        /// Refused, never asked, or harmless to ask again.
        case notDone
        /// Asked, but the app didn't answer. Asking again could make it happen
        /// twice.
        case unanswered
    }

    /// Repeats `action` up to `tries` times, while nothing came of it.
    static func keepTrying(_ tries: Int, _ action: () -> Outcome) {
        for _ in 0..<tries {
            guard action() == .notDone else { return }
        }
    }

    /// Sends steps that belong together, such as resizing a window and then
    /// moving it, for as long as the app answers.
    ///
    /// Returns the steps that weren't sent. They still have to follow, or the
    /// window stays halfway once the app gets to the earlier ones.
    static func sendInOrder<Step>(_ steps: [Step], isStuck: () -> Bool, _ send: (Step) -> Void) -> [Step] {
        for (index, step) in steps.enumerated() {
            if isStuck() { return Array(steps[index...]) }
            send(step)
        }
        return []
    }
}
