//
//  TileListMotion.swift
//  Doca
//

import CoreGraphics
import Foundation

/// How much room each tile takes while tiles come and go.
///
/// Every tile has a presence from 0 to 1 that scales its room in the row, its
/// icon and its spacing. A tile that leaves stays in the row until it has
/// closed. The dock's length follows from the presences, so the tiles and the
/// dock's background cannot drift apart.
nonisolated struct TileListMotion: Sendable {
    static let duration: TimeInterval = 0.25

    struct Item: Equatable, Sendable {
        let id: String
        /// The place held open for a tile that is being dragged.
        let isGap: Bool
        /// In the list, but taking no room: the tile being dragged.
        let isCollapsed: Bool
        /// The app it shows, and how wide. Two tiles with the same value may take
        /// each other's place: an app has one tile while it only runs and another
        /// one while it is kept in the dock.
        var app: String?
    }

    private struct Entry: Sendable {
        let item: Item
        var isLeaving = false
        var from: CGFloat
        var to: CGFloat
        var start: TimeInterval

        func presence(at time: TimeInterval) -> CGFloat {
            let progress = min(max((time - start) / TileListMotion.duration, 0), 1)
            // Symmetric, so one tile closing while another opens adds up to
            // exactly one tile at every moment.
            return from + (to - from) * progress * progress * (3 - 2 * progress)
        }
    }

    private var entries: [Entry] = []

    /// The tiles to draw, including the ones that are leaving.
    var order: [String] { entries.map(\.item.id) }

    func presence(of id: String, at time: TimeInterval) -> CGFloat {
        entries.first { $0.item.id == id }?.presence(at: time) ?? 1
    }

    func isLeaving(_ id: String) -> Bool {
        entries.contains { $0.isLeaving && $0.item.id == id }
    }

    func isMoving(at time: TimeInterval) -> Bool {
        entries.contains { $0.from != $0.to && time < $0.start + Self.duration }
    }

    /// Drops the tiles that have finished leaving.
    mutating func removeDeparted(at time: TimeInterval) -> Bool {
        let count = entries.count
        entries.removeAll { $0.isLeaving && $0.presence(at: time) <= 0 }
        return entries.count != count
    }

    /// - Returns: Whether any tile gained or lost its room. A plain reorder
    ///   does not.
    @discardableResult
    mutating func update(to items: [Item], at time: TimeInterval, animated: Bool) -> Bool {
        let isFirst = entries.isEmpty
        let old = Dictionary(entries.map { ($0.item.id, $0) }, uniquingKeysWith: { first, _ in first })
        var changed = false

        var next = items.map { item in
            let target: CGFloat = item.isCollapsed ? 0 : 1
            guard let previous = old[item.id] else {
                changed = changed || !isFirst
                return Entry(item: item, from: isFirst ? target : 0, to: target, start: time)
            }
            guard previous.to != target else {
                return Entry(item: item, from: previous.from, to: target, start: previous.start)
            }
            changed = true
            return Entry(item: item, from: previous.presence(at: time), to: target, start: time)
        }

        // A tile that leaves stays behind the tile it used to follow.
        let kept = Set(items.map(\.id))
        let replacements = replacements(among: items, old: old)
        var anchor: String?
        for entry in entries {
            let previous = anchor
            anchor = entry.item.id
            guard !kept.contains(entry.item.id) else { continue }
            var leaving = entry
            if !entry.isLeaving {
                changed = true
                leaving = Entry(item: entry.item, isLeaving: true, from: entry.presence(at: time), to: 0, start: time)
            }
            let index = previous.flatMap { id in next.firstIndex { $0.item.id == id } }.map { $0 + 1 } ?? 0
            next.insert(leaving, at: index)
            // What followed a gap now follows the tile that takes its place.
            if let heir = next.dropFirst(index + 1).first, old[heir.item.id]?.to != 1 {
                let replaced = replacements[heir.item.id]
                if replaced == entry.item.id || (entry.item.isGap && replaced == nil) { anchor = heir.item.id }
            }
        }

        entries = next
        restartClosingGaps(at: time)
        handOverRoom(at: time, old: old, replacements: replacements)
        if !animated {
            for index in entries.indices {
                entries[index].from = entries[index].to
            }
        }
        _ = removeDeparted(at: time)
        return changed
    }

    /// While the pointer moves, one gap closes as the next one opens. They have
    /// to share a start, or the row would change length on the way.
    private mutating func restartClosingGaps(at time: TimeInterval) {
        guard entries.contains(where: { $0.item.isGap && $0.start == time }) else { return }
        for index in entries.indices where entries[index].item.isGap && entries[index].isLeaving {
            entries[index].from = entries[index].presence(at: time)
            entries[index].start = time
        }
    }

    /// A tile that is lifted leaves its room to the gap, and a tile that is
    /// dropped takes the gap's. So does a gap that only changes its name, and an
    /// app that is kept in the dock or no longer kept. All of them happen in
    /// place, so nothing should move.
    private mutating func handOverRoom(at time: TimeInterval, old: [String: Entry], replacements: [String: String]) {
        func target(_ entry: Entry) -> CGFloat { old[entry.item.id]?.to ?? 0 }
        let givers = entries.indices.filter { entries[$0].to == 0 && target(entries[$0]) == 1 }
        for giver in givers {
            guard let receiver = entries.indices.first(where: { index in
                entries[index].to == 1
                    && target(entries[index]) == 0
                    && canHandOver(entries[giver].item, to: entries[index].item)
                    && replacements[entries[index].item.id, default: entries[giver].item.id] == entries[giver].item.id
                    && isSamePlace(giver, index, at: time)
            }) else { continue }
            entries[receiver].from = min(1, entries[receiver].from + entries[giver].from)
            entries[giver].from = 0
        }
    }

    /// The new tiles of apps that had another one with room of its own, and the
    /// old ones. A gap beside them closes: it stood for something else, such as
    /// the app that was dropped on this one to make a folder.
    private func replacements(among items: [Item], old: [String: Entry]) -> [String: String] {
        let kept = Set(items.map(\.id))
        let leaving = entries.filter { $0.to == 1 && $0.item.app != nil && !kept.contains($0.item.id) }
        var result: [String: String] = [:]
        for item in items where old[item.id] == nil {
            let same = leaving.filter { $0.item.app == item.app }
            // The place held open for the app is where it lands. Another tile of
            // it, such as the one beside its folder, just goes.
            result[item.id] = (same.first(where: \.item.isGap) ?? same.first)?.item.id
        }
        return result
    }

    private func canHandOver(_ giver: Item, to receiver: Item) -> Bool {
        giver.isGap || receiver.isGap || (giver.app != nil && giver.app == receiver.app)
    }

    /// Whether only tiles without any room are between the two. One may be
    /// about to open there, such as the divider before the first running app.
    private func isSamePlace(_ first: Int, _ second: Int, at time: TimeInterval) -> Bool {
        entries[(min(first, second) + 1)..<max(first, second)].allSatisfy { $0.presence(at: time) <= 0 }
    }
}
