//
//  FrameClock.swift
//  Doca
//

import AppKit

/// Calls back once per display frame while something is moving.
final class FrameClock: NSObject {
    private var link: CADisplayLink?
    private let onFrame: () -> Void

    init(onFrame: @escaping () -> Void) {
        self.onFrame = onFrame
    }

    func start(on window: NSWindow?) {
        guard link == nil else { return }
        guard let link = window?.displayLink(target: self, selector: #selector(step))
            ?? NSScreen.main?.displayLink(target: self, selector: #selector(step)) else {
            // No display to draw on. Nobody sees the motion, but it must end.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.onFrame() }
            return
        }
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func step() {
        onFrame()
    }
}
