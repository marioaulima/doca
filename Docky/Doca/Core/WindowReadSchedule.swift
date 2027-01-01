//
//  WindowReadSchedule.swift
//  Doca
//

import Foundation

/// Decides when one app's windows are read.
///
/// Reading can block for as long as the app takes to answer, so it happens in
/// the background, one read at a time per app. Events that arrive meanwhile are
/// gathered into the next read instead of starting their own.
nonisolated struct WindowReadSchedule: Sendable {
    enum Urgency: Int, Sendable {
        /// Part of a burst, such as a window being dragged.
        case soon
        /// Something the user expects to see at once, such as a new window.
        case now
    }

    enum Step: Equatable, Sendable {
        case none
        case read(ticket: Int)
        /// Call `waitEnded` with the ticket after this many seconds.
        case wait(TimeInterval, ticket: Int)
    }

    enum Outcome: Equatable, Sendable {
        case apply(next: Step)
        /// The read failed or is out of date: keep the windows already known.
        case discard(next: Step)
        /// The read was cancelled.
        case ignore
    }

    static let burstDelay: TimeInterval = 0.1
    /// An app that just launched or is busy gets a few more chances. One that
    /// stays stuck is left alone until its next event.
    static let retryDelays: [TimeInterval] = [0.5, 1, 2, 4]

    private enum Phase {
        case idle
        case waiting(ticket: Int, isRetry: Bool)
        case reading(ticket: Int)
    }

    private var phase = Phase.idle
    private var lastTicket = 0
    private var failures = 0
    /// Most urgent request received during the current read.
    private var queued: Urgency?
    private var isOutdated = false
    /// The app let a call time out and hasn't answered a read since. Nothing
    /// may wait for it on the main thread.
    private(set) var isStuck = false

    mutating func request(_ urgency: Urgency) -> Step {
        switch phase {
        case .reading:
            if urgency.rawValue > (queued?.rawValue ?? -1) { queued = urgency }
            return .none
        case .waiting(_, isRetry: false) where urgency == .soon:
            return .none
        case .idle, .waiting:
            return step(for: urgency)
        }
    }

    mutating func waitEnded(ticket: Int) -> Step {
        guard case .waiting(ticket, _) = phase else { return .none }
        return step(for: .now)
    }

    /// The window list was changed without a read, for example because a window
    /// closed. A read already on its way may still include that window.
    mutating func listChanged() {
        if case .reading = phase { isOutdated = true }
    }

    /// A call outside of a read timed out. The app may have answered the read
    /// already on its way before it got stuck, so only a new one clears this.
    mutating func callTimedOut() {
        isStuck = true
        listChanged()
    }

    mutating func finish(ticket: Int, failed: Bool) -> Outcome {
        guard case .reading(ticket) = phase else { return .ignore }
        let wasOutdated = isOutdated
        let request = queued
        phase = .idle
        queued = nil
        isOutdated = false

        if failed {
            isStuck = true
            failures += 1
            if failures <= Self.retryDelays.count {
                return .discard(next: wait(Self.retryDelays[failures - 1], isRetry: true))
            }
            guard request != nil, let delay = Self.retryDelays.last else { return .discard(next: .none) }
            return .discard(next: wait(delay, isRetry: true))
        }

        failures = 0
        if wasOutdated { return .discard(next: step(for: .now)) }
        isStuck = false
        return .apply(next: request.map { step(for: $0) } ?? .none)
    }

    /// Forgets everything asked so far, including the read in progress.
    mutating func cancel() {
        phase = .idle
        queued = nil
        isOutdated = false
        failures = 0
    }

    private mutating func step(for urgency: Urgency) -> Step {
        guard urgency == .now else { return wait(Self.burstDelay, isRetry: false) }
        lastTicket += 1
        phase = .reading(ticket: lastTicket)
        return .read(ticket: lastTicket)
    }

    private mutating func wait(_ delay: TimeInterval, isRetry: Bool) -> Step {
        lastTicket += 1
        phase = .waiting(ticket: lastTicket, isRetry: isRetry)
        return .wait(delay, ticket: lastTicket)
    }
}
