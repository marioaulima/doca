//
//  AppLaunchService.swift
//  Doca
//

import AppKit
import Combine
import OSLog

/// Knows which apps were asked to open and are still starting.
///
/// macOS reports an app only once it has launched. Until then a click looked
/// like it did nothing, so people clicked again.
final class AppLaunchService {
    static let shared = AppLaunchService()
    private static let logger = Logger(subsystem: "gt.quintero.Docky", category: "AppLaunch")

    @Published private(set) var launching: Set<String> = []

    private var pending = PendingLaunches() {
        didSet {
            if launching != pending.apps { launching = pending.apps }
        }
    }
    /// An app that never reports back must not bounce forever.
    private let timeout: Duration = .seconds(20)

    private init() {}

    /// Opens the app, unless it is already on its way.
    func open(_ appURL: URL) {
        let bundleIdentifier = Bundle(url: appURL)?.bundleIdentifier ?? appURL.path
        guard let launch = pending.begin(bundleIdentifier) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { [weak self] _, error in
            Task { @MainActor in
                self?.pending.end(launch, of: bundleIdentifier)
                // macOS has already told the person, and an alert of our own
                // would hold up the dock until it is answered.
                guard let error else { return }
                Self.logger.error("Could not open \(bundleIdentifier, privacy: .public): \(error, privacy: .public)")
            }
        }
        Task { [weak self, timeout] in
            try? await Task.sleep(for: timeout)
            self?.pending.end(launch, of: bundleIdentifier)
        }
    }
}
