//
//  FolderJoin.swift
//  Doca
//

import CoreGraphics

/// How far a dragged app has come to sharing a folder with the tile below it.
nonisolated struct FolderJoin: Equatable, Sendable {
    enum Phase: Sendable {
        /// The app is over the tile. A drop would still go beside it.
        case waiting
        /// A drop puts the app in.
        case ready
        /// It was dropped, and its icon is on the way in.
        case receiving
    }

    var phase: Phase
    /// The bundle identifiers of the apps that would go in, or just went in.
    var apps: [String]

    /// The tile under the pointer grows, or the icon above it would hide all
    /// that happens there.
    static let folderScale: CGFloat = 1.14

    /// The size of the dragged icon while it is over the tile, for the same
    /// reason.
    static func draggedScale(_ phase: Phase?) -> CGFloat {
        switch phase {
        case nil: 1
        case .waiting: 0.85
        case .ready, .receiving: 0.5
        }
    }

    /// The apps a folder of `apps` shows in this phase.
    func shown(after apps: [String]) -> [String] {
        phase == .waiting ? apps : apps + self.apps.filter { !apps.contains($0) }
    }

    /// Whether this app is only announced: its icon is still under the pointer
    /// or on the way.
    func isAnnounced(_ app: String) -> Bool {
        phase != .waiting && apps.contains(app)
    }
}

/// The two by two grid of apps on a folder's tile.
nonisolated struct FolderGrid: Equatable, Sendable {
    static let capacity = 4

    /// The extent of one app.
    let side: CGFloat
    let gap: CGFloat
    /// How much of that extent the icon fills.
    let iconExtent: CGFloat

    /// - Parameters:
    ///   - size: The extent of the folder.
    ///   - isCircular: Whether icons are cut to circles, which leave enough room
    ///     between them as they are.
    init(size: CGFloat, isCircular: Bool) {
        side = size * 0.36
        gap = isCircular ? 0 : size * 0.06
        iconExtent = side - (isCircular ? 2 * floor(side * 3 / 32) : 0)
    }

    /// From the middle of the folder to the middle of an app, y pointing down.
    /// Nil for the apps that do not fit.
    func offset(of index: Int) -> CGSize? {
        guard (0..<Self.capacity).contains(index) else { return nil }
        let step = (side + gap) / 2
        return CGSize(
            width: index.isMultiple(of: 2) ? -step : step,
            height: index < 2 ? -step : step
        )
    }
}
