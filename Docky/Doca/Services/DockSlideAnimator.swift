//
//  DockSlideAnimator.swift
//  Doca
//

import AppKit
import QuartzCore

/// Slides a dock's window in step with the display, one position per frame.
///
/// Moving a window is cheap: the window server already has its contents. So a
/// step that only moves the window sets its origin and draws nothing.
/// `NSWindow`'s own frame animation redraws on every step instead, and cannot
/// be turned around halfway without starting its curve over.
final class DockSlideAnimator: NSObject {
    private weak var window: NSWindow?
    private var motion: DockSlideMotion?
    private var completion: (() -> Void)?
    private var link: CADisplayLink?
    private weak var linkedScreen: NSScreen?
    /// When the first frame of the slide started. Nil until then, so that
    /// work done while the slide was being set up does not skip its beginning.
    private var startTime: CFTimeInterval?
    /// How far into the slide the frame on screen is.
    private var elapsed: TimeInterval = 0
    private var fallback: DispatchWorkItem?

    init(window: NSWindow) {
        self.window = window
    }

    var isRunning: Bool { motion != nil }

    /// Where the slide under way ends.
    var target: CGRect? { motion?.target }

    /// Slides to `frame`, from wherever the window is now. Takes over from a
    /// slide that is under way, whose completion is then never called.
    /// A slide already on its way to the same place just goes on.
    ///
    /// - Parameters:
    ///   - frame: On whole points, see `DockPlacement.windowFrame`.
    ///   - screen: The display the slide is seen on. The window itself can
    ///     not tell while it is off every display, and a display link of its
    ///     own would not run there.
    ///   - completion: Called once, when the window is exactly at `frame`.
    func slide(
        to frame: CGRect,
        alpha: CGFloat,
        duration: TimeInterval,
        curve: DockSlideMotion.Curve,
        on screen: NSScreen,
        completion: @escaping () -> Void
    ) {
        guard let window else { return }

        if let motion {
            guard !motion.heads(to: frame, alpha: alpha) else { return }
            self.motion = motion.retargeted(
                at: elapsed,
                to: frame,
                alpha: alpha,
                duration: duration,
                curve: curve
            )
        } else {
            motion = DockSlideMotion(
                from: window.frame,
                to: frame,
                alpha: window.alphaValue,
                toAlpha: alpha,
                duration: duration,
                curve: curve
            )
        }
        self.completion = completion
        startTime = nil
        elapsed = 0
        startLink(on: screen)
        scheduleFallback()
    }

    /// Stops where the window is, without calling the completion.
    func cancel() {
        fallback?.cancel()
        fallback = nil
        link?.invalidate()
        link = nil
        motion = nil
        completion = nil
        startTime = nil
        elapsed = 0
    }

    private func startLink(on screen: NSScreen) {
        guard link == nil || linkedScreen != screen else { return }
        link?.invalidate()

        let link = screen.displayLink(target: self, selector: #selector(step(_:)))
        let fastest = Float(max(screen.maximumFramesPerSecond, 60))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, fastest), maximum: fastest, preferred: fastest)
        // Keeps going while a menu is open or the pointer drags something.
        link.add(to: .main, forMode: .common)
        self.link = link
        linkedScreen = screen
    }

    /// A display that sleeps or goes away stops its display link. The dock must
    /// not stay halfway then.
    private func scheduleFallback() {
        fallback?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, let motion = self.motion else { return }
            self.show(motion, at: motion.duration)
        }
        fallback = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + (motion?.duration ?? 0) + 0.5, execute: workItem)
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let motion else {
            cancel()
            return
        }

        let startTime = startTime ?? link.timestamp
        self.startTime = startTime
        // Where the dock has to be when this frame is shown, not when it is
        // being prepared.
        show(motion, at: max(0, link.targetTimestamp - startTime))
    }

    private func show(_ motion: DockSlideMotion, at elapsed: TimeInterval) {
        guard let window else {
            cancel()
            return
        }

        self.elapsed = elapsed
        let isFinished = motion.isFinished(at: elapsed)
        let frame = motion.frame(at: elapsed)
        let alpha = motion.alpha(at: elapsed)
        let completion = completion
        if isFinished { cancel() }

        // A window only sits on whole points, and AppKit would round every
        // position the same way. To the nearest one is closer to the curve.
        window.place(isFinished ? frame : frame.rounded)
        if window.alphaValue != alpha { window.alphaValue = alpha }
        if isFinished { completion?() }
    }
}

extension NSWindow {
    /// Moves the window, and redraws it only if its size changes. Takes a
    /// frame on whole points; a window never has any other.
    func place(_ frame: CGRect) {
        if self.frame.size == frame.size {
            if self.frame.origin != frame.origin { setFrameOrigin(frame.origin) }
        } else {
            setFrame(frame, display: true)
        }
    }
}

private extension CGRect {
    var rounded: CGRect {
        CGRect(x: minX.rounded(), y: minY.rounded(), width: width.rounded(), height: height.rounded())
    }
}
