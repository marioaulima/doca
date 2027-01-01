//
//  PreviewDwell.swift
//  Doca
//

import Foundation

/// How long the pointer rests on an icon before the app's windows show.
nonisolated enum PreviewDwell {
    /// Enough to cross an icon on the way to a preview that is open, and less
    /// than that preview stays after the pointer has left its own icon.
    private static let switching: TimeInterval = 0.08

    /// - Parameters:
    ///   - presented: The tile whose preview is open.
    ///   - initial: The wait while none is open.
    static func delay(from presented: String?, to tile: String, initial: TimeInterval) -> TimeInterval {
        let initial = max(0, initial)
        guard let presented else { return initial }
        return presented == tile ? 0 : min(switching, initial)
    }
}
