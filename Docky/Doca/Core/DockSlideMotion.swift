//
//  DockSlideMotion.swift
//  Doca
//

import CoreGraphics
import Foundation

/// One slide of the dock's window from where it is to where it has to be.
/// Plain maths over elapsed time, so it can be tested without a window or a
/// display.
///
/// The progress curve is a cubic that leaves with a given speed and always
/// arrives at rest. That one family covers a plain ease-out, a plain
/// ease-in-out, and a slide that takes over from another one at the speed the
/// dock already has.
nonisolated struct DockSlideMotion: Equatable, Sendable {
    /// How a slide that starts from rest gets going.
    enum Curve: Sendable {
        /// Fastest at the start: the dock answers the pointer at once.
        case reveal
        /// A soft start that is still visible in the first frames.
        case hide
        /// Ease-in-out, for a dock that changes size in place.
        case resize

        /// Speed at the start, in full distances per duration.
        var initialSpeed: Double {
            switch self {
            case .reveal: 3
            case .hide: 1
            case .resize: 0
            }
        }
    }

    let start: CGRect
    let target: CGRect
    let startAlpha: CGFloat
    let targetAlpha: CGFloat
    let duration: TimeInterval
    /// The distance a full-length slide covers. A slide that turns around
    /// halfway keeps it, to know that it only has part of the way to go.
    private let fullDistance: Double
    private let initialSpeed: Double

    init(
        from start: CGRect,
        to target: CGRect,
        alpha startAlpha: CGFloat = 1,
        toAlpha targetAlpha: CGFloat = 1,
        duration: TimeInterval,
        curve: Curve
    ) {
        self.start = start
        self.target = target
        self.startAlpha = startAlpha
        self.targetAlpha = targetAlpha
        self.duration = max(0, duration)
        fullDistance = Self.length(Self.vector(from: start, to: target))
        initialSpeed = curve.initialSpeed
    }

    private init(
        start: CGRect,
        target: CGRect,
        startAlpha: CGFloat,
        targetAlpha: CGFloat,
        duration: TimeInterval,
        fullDistance: Double,
        initialSpeed: Double
    ) {
        self.start = start
        self.target = target
        self.startAlpha = startAlpha
        self.targetAlpha = targetAlpha
        self.duration = duration
        self.fullDistance = fullDistance
        self.initialSpeed = initialSpeed
    }

    // MARK: Progress

    /// 0 at the start, 1 at the target. Never leaves that range and never
    /// goes back.
    func progress(at elapsed: TimeInterval) -> Double {
        guard duration > 0 else { return 1 }
        let t = min(max(elapsed / duration, 0), 1)
        // Cubic Hermite from 0 to 1 that ends at rest. It only rises while
        // the initial speed is between 0 and 3.
        let value = ((initialSpeed - 2) * t + (3 - 2 * initialSpeed)) * t * t + initialSpeed * t
        return min(max(value, 0), 1)
    }

    /// Progress per second.
    private func speed(at elapsed: TimeInterval) -> Double {
        guard duration > 0, elapsed < duration else { return 0 }
        let t = max(elapsed / duration, 0)
        let slope = (3 * (initialSpeed - 2) * t + 2 * (3 - 2 * initialSpeed)) * t + initialSpeed
        return slope / duration
    }

    func isFinished(at elapsed: TimeInterval) -> Bool {
        elapsed >= duration
    }

    /// Exactly `target` once the slide is over.
    func frame(at elapsed: TimeInterval) -> CGRect {
        guard !isFinished(at: elapsed) else { return target }
        let p = progress(at: elapsed)
        func mix(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * p }
        return CGRect(
            x: mix(start.minX, target.minX),
            y: mix(start.minY, target.minY),
            width: mix(start.width, target.width),
            height: mix(start.height, target.height)
        )
    }

    func alpha(at elapsed: TimeInterval) -> CGFloat {
        guard !isFinished(at: elapsed) else { return targetAlpha }
        return startAlpha + (targetAlpha - startAlpha) * progress(at: elapsed)
    }

    /// Whether a window is where its slide ends, as far as anybody can see:
    /// the last point takes a fifth of the time.
    static func hasArrived(_ frame: CGRect, at target: CGRect) -> Bool {
        abs(frame.minX - target.minX) <= 1 && abs(frame.minY - target.minY) <= 1
    }

    // MARK: Retargeting

    func heads(to frame: CGRect, alpha: CGFloat) -> Bool {
        target == frame && targetAlpha == alpha
    }

    /// The slide that takes over from this one after `elapsed`. It starts
    /// exactly where this one is. Going on in the same direction keeps the
    /// speed; turning around starts over, and takes less time the shorter the
    /// way back is.
    func retargeted(
        at elapsed: TimeInterval,
        to target: CGRect,
        alpha targetAlpha: CGFloat,
        duration: TimeInterval,
        curve: Curve
    ) -> DockSlideMotion {
        let current = frame(at: elapsed)
        let remaining = Self.vector(from: current, to: target)
        let distance = Self.length(remaining)
        let fullDistance = max(self.fullDistance, distance)

        // At least half the time, so a short way back is not a flick.
        let share = fullDistance > 0 ? max(distance / fullDistance, 0.5) : 1
        let duration = max(0, duration) * share

        var initialSpeed = curve.initialSpeed
        if distance > 0 {
            let velocity = Self.vector(from: start, to: self.target) * speed(at: elapsed)
            let along = (velocity * remaining).sum() / (distance * distance) * duration
            if along > 0 {
                initialSpeed = min(along, 3)
            }
        }

        return DockSlideMotion(
            start: current,
            target: target,
            startAlpha: alpha(at: elapsed),
            targetAlpha: targetAlpha,
            duration: duration,
            fullDistance: fullDistance,
            initialSpeed: initialSpeed
        )
    }

    private static func vector(from: CGRect, to: CGRect) -> SIMD4<Double> {
        SIMD4(
            to.minX - from.minX,
            to.minY - from.minY,
            to.width - from.width,
            to.height - from.height
        )
    }

    private static func length(_ vector: SIMD4<Double>) -> Double {
        (vector * vector).sum().squareRoot()
    }
}
