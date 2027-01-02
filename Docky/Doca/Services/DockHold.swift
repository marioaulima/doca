//
//  DockHold.swift
//  Doca
//

import AppKit

/// Keeps the dock on screen while a tile shows a menu or a popover.
///
/// It remembers the dock window it held. The tile's view cannot tell at the
/// end, because the tile may be gone by then: an app that quits with its menu
/// open takes its tile with it, and the dock would never hide again.
@MainActor
final class DockHold {
    private weak var window: MainWindow?
    private var isHeld = false

    func begin(for view: NSView) {
        guard !isHeld, let window = view.window as? MainWindow else { return }
        self.window = window
        isHeld = true
        window.beginInteraction()
    }

    func end() {
        guard isHeld else { return }
        isHeld = false
        window?.endInteraction()
        window = nil
    }

    deinit {
        // The tile went away with its popover still open.
        guard isHeld, let window else { return }
        DispatchQueue.main.async { window.endInteraction() }
    }
}
