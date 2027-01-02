//
//  TileMotionState.swift
//  Doca
//

import AppKit
import Observation

/// How much of its room one tile takes right now. Observed per tile, so a tile
/// that opens or closes redraws only itself.
@Observable
final class TilePresenceSlot {
    fileprivate(set) var value: CGFloat = 1
}

/// Runs `TileListMotion` for one dock.
///
/// SwiftUI's own transitions are not enough here. They take a removed tile out
/// of the row at once and slide the others over it, on a clock the dock's
/// background and the magnification do not share, and a pointer move in the
/// middle of it makes the tiles jump to the end.
@Observable
final class TileMotionState {
    /// Changes when a tile has finished leaving, so the canvas drops it.
    private(set) var departures = 0

    /// Counts the changes to the list. Passed to every tile, so they all pick
    /// up their new presence in the same pass as the new list.
    @ObservationIgnored private(set) var revision = 0
    /// Whether the last change gave or took room. SwiftUI animates the others,
    /// such as a reorder.
    @ObservationIgnored private(set) var movedRoom = false
    /// Called on every frame of a motion.
    @ObservationIgnored var onFrame: ((TimeInterval) -> Void)?
    @ObservationIgnored weak var window: NSWindow?

    @ObservationIgnored private var motion = TileListMotion()
    @ObservationIgnored private var items: [TileListMotion.Item] = []
    @ObservationIgnored private var tiles: [String: Tile] = [:]
    @ObservationIgnored private var slots: [String: TilePresenceSlot] = [:]
    @ObservationIgnored private var busyUntil: TimeInterval = 0
    @ObservationIgnored private lazy var clock = FrameClock { [weak self] in self?.step() }

    /// A hidden dock is on no display. What changes there is done by the time
    /// it comes back.
    var isAnimated: Bool {
        window?.screen != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Whether any tile is still coming or going.
    var isMoving: Bool {
        motion.isMoving(at: CACurrentMediaTime())
    }

    func slot(for tileID: String) -> TilePresenceSlot {
        if let slot = slots[tileID] { return slot }
        let slot = TilePresenceSlot()
        slots[tileID] = slot
        return slot
    }

    func presence(of tileID: String) -> CGFloat {
        slots[tileID]?.value ?? 1
    }

    /// Whether the tile is on its way out, and only still drawn.
    func isLeaving(_ tileID: String) -> Bool {
        motion.isLeaving(tileID)
    }

    /// The tiles to draw for `target`, with the ones that are still leaving.
    /// Called while the canvas builds its views. Asking again for the same
    /// list changes nothing.
    /// - Parameter onReplace: Gets the old and the new ID of an app's tile when
    ///   the app gets another one.
    func tiles(
        for target: [Tile],
        collapsed: Set<String>,
        onReplace: (String, String) -> Void
    ) -> [Tile] {
        _ = departures
        for tile in target { tiles[tile.id] = tile }

        let items = target.map {
            TileListMotion.Item(
                id: $0.id,
                isGap: $0.isDropGap,
                isCollapsed: collapsed.contains($0.id),
                app: $0.placeHolder
            )
        }
        if items != self.items {
            let oldIDs = Set(self.items.map(\.id)), newIDs = Set(items.map(\.id))
            let departing = self.items.filter { $0.app != nil && !newIDs.contains($0.id) }
            for item in items where !oldIDs.contains(item.id) {
                guard let old = departing.first(where: { $0.app == item.app }) else { continue }
                onReplace(old.id, item.id)
            }
            self.items = items
            revision += 1
            let now = CACurrentMediaTime()
            movedRoom = motion.update(to: items, at: now, animated: isAnimated)
            apply(at: now)
            if motion.isMoving(at: now) { clock.start(on: window) }
        }
        return motion.order.compactMap { tiles[$0] }
    }

    /// Keeps calling `onFrame` for the length of one motion.
    func run() {
        busyUntil = CACurrentMediaTime() + TileListMotion.duration
        clock.start(on: window)
    }

    private func step() {
        let now = CACurrentMediaTime()
        let isOver = motion.removeDeparted(at: now)
        apply(at: now)
        onFrame?(now)
        if isOver {
            let remaining = Set(motion.order)
            tiles = tiles.filter { remaining.contains($0.key) }
            slots = slots.filter { remaining.contains($0.key) }
            departures += 1
        }
        if !motion.isMoving(at: now), now >= busyUntil { clock.stop() }
    }

    private func apply(at time: TimeInterval) {
        for id in motion.order {
            let slot = slot(for: id)
            let value = motion.presence(of: id, at: time)
            if slot.value != value { slot.value = value }
        }
    }
}

extension Tile {
    private static let dropGapPrefix = "drop-gap:"
    private static let ghostPrefix = dropGapPrefix + "ghost:"

    /// The place where a dragged tile would land, drawn with its icon.
    /// - Parameter isGhost: Whether the icon is faint, because the tile itself
    ///   is still under the pointer.
    static func dropGap(at place: String, content: TileContent, isGhost: Bool) -> Tile {
        Tile(id: (isGhost ? ghostPrefix : dropGapPrefix) + place, content: content)
    }

    /// What lets a new tile take the place of this one: the same app at the same
    /// width. A folder made by dropping one app on another takes the place of
    /// the second one, its first app.
    fileprivate var placeHolder: String? {
        switch content {
        case .app(let app): "\(app.bundleIdentifier)#\((app.displayedWidget?.span ?? .one).rawValue)"
        case .appFolder(let folder): folder.bundleIdentifiers.first.map { "\($0)#\(TileSpan.one.rawValue)" }
        default: nil
        }
    }

    var isDropGap: Bool { id.hasPrefix(Self.dropGapPrefix) }
    var isGhost: Bool { id.hasPrefix(Self.ghostPrefix) }
}
