//
//  AppLaunchService.swift
//  Doca
//

import AppKit
import Combine

/// Knows which apps were asked to open and are still starting.
///
/// macOS reports an app only once it has launched. Until then a click looked
/// like it did nothing, so people clicked again.
final class AppLaunchService {
    static let shared = AppLaunchService()

    @Published private(set) var launching: Set<String> = []

    /// An app that never reports back must not bounce forever.
    private let timeout: Duration = .seconds(20)

    private init() {}

    /// Opens the app, unless it is already on its way.
    func open(_ appURL: URL) {
        let bundleIdentifier = Bundle(url: appURL)?.bundleIdentifier ?? appURL.path
        guard launching.insert(bundleIdentifier).inserted else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { [weak self] _, error in
            Task { @MainActor in
                self?.launching.remove(bundleIdentifier)
                guard let error else { return }
                NSApp.activate(ignoringOtherApps: true)
                NSApp.presentError(error)
            }
        }
        Task { [weak self, timeout] in
            try? await Task.sleep(for: timeout)
            self?.launching.remove(bundleIdentifier)
        }
    }
}
