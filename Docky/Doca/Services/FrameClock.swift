//
//  FrameClock.swift
//  Doca
//

import AppKit

/// Calls back once per display frame while something is moving.
final class FrameClock: NSObject {
    private var link: CADisplayLink?
    /// A window that is on no display gets no frames. Nobody sees the motion
    /// then, but it must still end.
    private var fallback: Timer?
    private let onFrame: () -> Void

    init(onFrame: @escaping () -> Void) {
        self.onFrame = onFrame
    }

    func start(on window: NSWindow?) {
        guard fallback == nil else { return }
        link = window?.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
        let fallback = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(fallback, forMode: .common)
        self.fallback = fallback
    }

    func stop() {
        link?.invalidate()
        link = nil
        fallback?.invalidate()
        fallback = nil
    }

    @objc private func step() {
        onFrame()
    }
}
