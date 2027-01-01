//
//  RegistrationSchedule.swift
//  Doca
//

import Foundation

/// Decides when to ask one app to report changes to its windows.
///
/// An app that is starting or busy may not answer, so it is asked a few more
/// times. After that it is left alone until something happens to it, such as
/// coming to the front, which gives it the same number of chances again.
nonisolated struct RegistrationSchedule: Sendable {
    enum Step: Equatable, Sendable {
        case none
        case register(ticket: Int)
        /// Call `waitEnded` with the ticket after this many seconds.
        case wait(TimeInterval, ticket: Int)
    }

    struct Outcome: Equatable, Sendable {
        /// Read the windows now. Also true after the first failure, because
        /// some apps answer that while they can't report changes.
        var readsWindows: Bool
        var next: Step
    }

    static let retryDelays = WindowReadSchedule.retryDelays

    private enum Phase {
        case idle
        case registering(ticket: Int)
        case waiting(ticket: Int)
        case registered
    }

    private var phase = Phase.idle
    private var lastTicket = 0
    private var failures = 0

    /// Call when something happens to the app.
    mutating func request() -> Step {
        failures = 0
        switch phase {
        case .registering, .registered: return .none
        case .idle, .waiting: return register()
        }
    }

    mutating func waitEnded(ticket: Int) -> Step {
        guard case .waiting(ticket) = phase else { return .none }
        return register()
    }

    mutating func finish(ticket: Int, succeeded: Bool) -> Outcome {
        guard case .registering(ticket) = phase else { return Outcome(readsWindows: false, next: .none) }
        if succeeded {
            phase = .registered
            return Outcome(readsWindows: true, next: .none)
        }
        failures += 1
        guard failures <= Self.retryDelays.count else {
            phase = .idle
            return Outcome(readsWindows: false, next: .none)
        }
        lastTicket += 1
        phase = .waiting(ticket: lastTicket)
        return Outcome(readsWindows: failures == 1, next: .wait(Self.retryDelays[failures - 1], ticket: lastTicket))
    }

    /// The app is no longer followed.
    mutating func cancel() {
        phase = .idle
    }

    private mutating func register() -> Step {
        lastTicket += 1
        phase = .registering(ticket: lastTicket)
        return .register(ticket: lastTicket)
    }
}
