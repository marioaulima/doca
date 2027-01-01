//
//  SystemDockSnapshot.swift
//  Doca
//

import Foundation

/// Decides which system Dock settings to give back when Doca quits.
nonisolated enum SystemDockSnapshot {
    /// Long enough that nobody waits for it, so a Dock with this delay was
    /// hidden by an app like this one and not by the person.
    static let hiddenDelay = 1000.0

    /// - Parameters:
    ///   - current: The Dock's settings right now.
    ///   - docky: What Docky saved before hiding the Dock, if it did.
    ///   - nullMarker: Stands for a setting that was never changed.
    /// - Returns: The settings the person had before any app hid the Dock.
    static func original(current: [String: Any], docky: [String: Any]?, nullMarker: String) -> [String: Any] {
        guard let delay = current["autohide-delay"] as? NSNumber, delay.doubleValue >= hiddenDelay else {
            return current
        }
        if let docky { return docky }
        // Nobody knows what they had, so these go back to the system's own
        // defaults. Hiding never changes the orientation.
        var defaults = current.mapValues { _ in nullMarker as Any }
        defaults["orientation"] = current["orientation"]
        return defaults
    }
}
