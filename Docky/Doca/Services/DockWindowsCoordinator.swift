//
//  DockWindowsCoordinator.swift
//  Doca
//

import AppKit
import Combine

/// Keeps one dock per display while "Every Display" is on. The dock loaded
/// from the nib is the primary one and always exists; the mirrors come and go
/// with the setting and with the displays.
final class DockWindowsCoordinator {
    static let shared = DockWindowsCoordinator()

    private struct Mirror {
        let window: MainWindow
        let profileSwitcher: ProfileSwitcherWindowController
    }

    private weak var primary: MainWindow?
    private var mirrors: [String: Mirror] = [:]
    private var cancellables: Set<AnyCancellable> = []

    private init() {}

    func start(primary: MainWindow) {
        self.primary = primary
        guard cancellables.isEmpty else { return }

        observeChanges { [weak self] in
            self?.sync(showsOnAllDisplays: DocaPreferences.shared.showsOnAllDisplays)
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.sync(showsOnAllDisplays: DocaPreferences.shared.showsOnAllDisplays)
            }
            .store(in: &cancellables)
    }

    /// Every dock on screen, primary first.
    var docks: [MainWindow] {
        [primary].compactMap { $0 } + mirrors.values.map(\.window)
    }

    /// The dock the user is working with: the one on the display under the
    /// pointer. Overlays there is only one of open next to it.
    var activeDock: MainWindow? {
        guard !mirrors.isEmpty,
              let key = NSScreen.containing(NSEvent.mouseLocation)?.displayUUID else {
            return primary
        }
        return mirrors[key]?.window ?? primary
    }

    private func sync(showsOnAllDisplays: Bool) {
        // The primary dock takes the first display (see `targetScreen`).
        let displays = showsOnAllDisplays ? Set(NSScreen.screens.dropFirst().map(\.displayUUID)) : []

        for (display, mirror) in mirrors where !displays.contains(display) {
            mirror.profileSwitcher.close()
            mirror.window.tearDown()
            mirrors[display] = nil
        }
        for display in displays where mirrors[display] == nil {
            let window = MainWindow(mirroring: display)
            mirrors[display] = Mirror(
                window: window,
                profileSwitcher: ProfileSwitcherWindowController(mainWindow: window)
            )
            window.orderFrontRegardless()
        }
    }
}
