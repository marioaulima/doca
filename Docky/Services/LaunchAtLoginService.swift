//
//  LaunchAtLoginService.swift
//  Docky
//

import Foundation
import ServiceManagement

final class LaunchAtLoginService {
    static let shared = LaunchAtLoginService()

    var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval:
            return true
        case .notFound, .notRegistered:
            return false
        @unknown default:
            return false
        }
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else if isEnabled {
                // An app that never registered reports `.notFound`, and
                // unregistering it throws. That failure used to be saved as
                // "off" before the first launch could turn this on.
                try SMAppService.mainApp.unregister()
            }

            return true
        } catch {
            NSLog("[Docky] Failed to update login item registration: \(error.localizedDescription)")
            return false
        }
    }

    private init() {}
}
