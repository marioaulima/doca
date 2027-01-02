//
//  DockSlideMotionTests.swift
//  Doca
//

import CoreGraphics
@testable import DocaCore
import Testing

struct DockSlideMotionTests {
    private let hidden = CGRect(x: 0, y: -120, width: 1440, height: 120)
    private let shown = CGRect(x: 0, y: 0, width: 1440, height: 120)

    private func reveal() -> DockSlideMotion {
        DockSlideMotion(from: hidden, to: shown, duration: 0.2, curve: .reveal)
    }

    @Test(arguments: [DockSlideMotion.Curve.reveal, .hide, .resize])
    func runsFromStartToTargetWithoutGoingBack(curve: DockSlideMotion.Curve) {
        let motion = DockSlideMotion(from: hidden, to: shown, duration: 0.2, curve: curve)
        #expect(motion.frame(at: 0) == hidden)
        #expect(motion.frame(at: -1) == hidden)
        var last = -1.0
        for step in 0...100 {
            let progress = motion.progress(at: 0.2 * Double(step) / 100)
            #expect(progress >= last)
            #expect((0...1).contains(progress))
            last = progress
        }
        #expect(motion.frame(at: 0.2) == shown)
        #expect(motion.frame(at: 5) == shown)
        #expect(motion.isFinished(at: 0.2))
        #expect(!motion.isFinished(at: 0.199))
    }

    @Test func revealIsAnEaseOut() {
        // 1 - (1 - t)^3
        #expect(abs(reveal().progress(at: 0.1) - 0.875) < 1e-9)
        #expect(reveal().progress(at: 0.05) > 0.5)
    }

    @Test func endsOnFractionalTargetsExactly() {
        let target = CGRect(x: 0.1, y: 0.7, width: 1440.3, height: 119.9)
        let motion = DockSlideMotion(from: hidden, to: target, alpha: 0.3, toAlpha: 1, duration: 0.2, curve: .reveal)
        #expect(motion.frame(at: 0.2) == target)
        #expect(motion.alpha(at: 0.2) == 1)
        #expect(motion.alpha(at: 0) == 0.3)
    }

    @Test func zeroDurationIsOverAtOnce() {
        let motion = DockSlideMotion(from: hidden, to: shown, duration: 0, curve: .reveal)
        #expect(motion.isFinished(at: 0))
        #expect(motion.frame(at: 0) == shown)
    }

    @Test(arguments: [0.0, 0.02, 0.05, 0.1, 0.15, 0.19])
    func turnsAroundWithoutAJump(elapsed: Double) {
        let motion = reveal()
        let back = motion.retargeted(at: elapsed, to: hidden, alpha: 1, duration: 0.2, curve: .hide)
        let turningPoint = motion.frame(at: elapsed)
        #expect(back.frame(at: 0) == turningPoint)
        // Heads back at once and never rises above where it turned.
        var last = turningPoint.minY
        for step in 1...40 {
            let y = back.frame(at: Double(step) * 0.005).minY
            #expect(y <= last)
            #expect(y >= hidden.minY)
            last = y
        }
        #expect(back.frame(at: back.duration) == hidden)
        #expect(back.duration >= 0.1 && back.duration <= 0.2)
    }

    @Test func aShorterWayBackTakesLessTime() {
        let motion = DockSlideMotion(from: hidden, to: shown, duration: 0.2, curve: .resize)
        let early = motion.retargeted(at: 0.1, to: hidden, alpha: 1, duration: 0.2, curve: .hide)
        let late = motion.retargeted(at: 0.16, to: hidden, alpha: 1, duration: 0.2, curve: .hide)
        #expect(abs(early.duration - 0.1) < 1e-9)
        #expect(late.duration > early.duration)
    }

    @Test func turningTwiceRemembersTheFullWay() {
        let back = reveal().retargeted(at: 0.05, to: hidden, alpha: 1, duration: 0.2, curve: .hide)
        let again = back.retargeted(at: 0.05, to: shown, alpha: 1, duration: 0.2, curve: .reveal)
        #expect(again.frame(at: 0) == back.frame(at: 0.05))
        #expect(again.duration < 0.2)
        #expect(again.frame(at: again.duration) == shown)
    }

    @Test func keepsItsSpeedWhenTheTargetMovesAhead() {
        let motion = reveal()
        let higher = shown.offsetBy(dx: 0, dy: 20)
        let next = motion.retargeted(at: 0.1, to: higher, alpha: 1, duration: 0.2, curve: .resize)
        let before = motion.frame(at: 0.1).minY - motion.frame(at: 0.1 - 0.001).minY
        let after = next.frame(at: 0.001).minY - next.frame(at: 0).minY
        #expect(abs(before - after) < 0.02)
        #expect(next.frame(at: next.duration) == higher)
    }

    @Test func carriesTheAlphaAcross() {
        let fading = DockSlideMotion(from: shown, to: hidden, alpha: 1, toAlpha: 0, duration: 0.2, curve: .hide)
        let back = fading.retargeted(at: 0.1, to: shown, alpha: 1, duration: 0.2, curve: .reveal)
        #expect(back.alpha(at: 0) == fading.alpha(at: 0.1))
        #expect(back.alpha(at: back.duration) == 1)
    }

    @Test func fadesInPlace() {
        let fading = DockSlideMotion(from: shown, to: shown, alpha: 0, toAlpha: 1, duration: 0.2, curve: .reveal)
        #expect(fading.frame(at: 0.1) == shown)
        #expect(fading.alpha(at: 0.1) > 0 && fading.alpha(at: 0.1) < 1)
        let back = fading.retargeted(at: 0.1, to: shown, alpha: 0, duration: 0.2, curve: .hide)
        #expect(back.duration == 0.2)
        #expect(back.alpha(at: 0) == fading.alpha(at: 0.1))
    }

    @Test func knowsWhereItIsHeaded() {
        #expect(reveal().heads(to: shown, alpha: 1))
        #expect(!reveal().heads(to: shown, alpha: 0))
        #expect(!reveal().heads(to: hidden, alpha: 1))
    }

    /// A label put beside a tile any earlier would be drawn over its icon.
    @Test func countsAsArrivedOnlyAtTheVeryEnd() {
        let motion = reveal()
        #expect(!DockSlideMotion.hasArrived(hidden, at: shown))
        #expect(!DockSlideMotion.hasArrived(motion.frame(at: 0.1), at: shown))
        #expect(DockSlideMotion.hasArrived(shown, at: shown))

        var hasArrived = false
        for step in 0...100 {
            let frame = motion.frame(at: 0.2 * Double(step) / 100)
            let arrived = DockSlideMotion.hasArrived(frame, at: shown)
            #expect(arrived || !hasArrived)
            if arrived { #expect(shown.minY - frame.minY <= 1) }
            hasArrived = arrived
        }
        // The last point takes a while, and nobody sees it.
        #expect(DockSlideMotion.hasArrived(motion.frame(at: 0.17), at: shown))
    }
}
