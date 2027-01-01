//
//  WindowPicture.swift
//  Doca
//

import Foundation

/// What a window looked like when its thumbnail was taken.
nonisolated struct WindowPicture: Equatable, Sendable {
    /// Hovering back and forth between tiles reuses the same picture.
    static let lifetime: TimeInterval = 1
    /// Some apps animate their title, so a new title alone doesn't always
    /// mean a new picture.
    static let minimumAgeForNewTitle: TimeInterval = 0.5

    let takenAt: Date
    let title: String
    let size: CGSize?

    func isOutdated(title: String, size: CGSize?, now: Date) -> Bool {
        if size != self.size { return true }
        let age = now.timeIntervalSince(takenAt)
        return age > Self.lifetime || (title != self.title && age > Self.minimumAgeForNewTitle)
    }
}
