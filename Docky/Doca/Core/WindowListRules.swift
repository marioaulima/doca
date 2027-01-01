//
//  WindowListRules.swift
//  Doca
//

import Foundation

/// How a fresh read of one app's windows changes the list of all windows.
nonisolated enum WindowListRules {
    /// Known windows keep their place, missing ones go away and new ones are
    /// added at the end.
    static func merge<Window: Identifiable>(
        _ current: [Window],
        read: [Window],
        belongsToApp: (Window) -> Bool
    ) -> [Window] {
        var unplaced = Dictionary(read.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = current.compactMap { window in
            belongsToApp(window) ? unplaced.removeValue(forKey: window.id) : window
        }
        for window in read {
            if let new = unplaced.removeValue(forKey: window.id) { result.append(new) }
        }
        return result
    }

    /// Updates windows that are still in the list and ignores the others.
    static func patch<Window: Identifiable>(_ current: [Window], with details: [Window]) -> [Window] {
        let updates = Dictionary(details.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        return current.map { updates[$0.id] ?? $0 }
    }
}

/// Keeps windows ordered by last use when answers arrive out of order.
///
/// Asking an app which window has focus takes a while, so the answer about the
/// previous app can arrive after the next app already came forward.
nonisolated struct FocusOrder<ID: Hashable> {
    private var lastMoment = 0
    private var moments: [ID: Int] = [:]

    /// Call when the focus changes, before asking for details.
    mutating func nextMoment() -> Int {
        lastMoment += 1
        return lastMoment
    }

    /// Moves `id` ahead of every window used before `moment`.
    mutating func focus(_ id: ID, at moment: Int, in ids: [ID]) -> [ID] {
        guard let current = ids.firstIndex(of: id), moments[id, default: 0] <= moment else { return ids }
        moments[id] = moment
        var result = ids
        result.remove(at: current)
        let index = result.firstIndex { moments[$0, default: 0] < moment } ?? result.endIndex
        result.insert(id, at: index)
        return result
    }

    mutating func forget(except ids: Set<ID>) {
        moments = moments.filter { ids.contains($0.key) }
    }
}

/// Remembers the order in which windows were minimized.
nonisolated struct MinimizeOrder<ID: Hashable> {
    /// Oldest first.
    private var ids: [ID] = []

    /// `minimized` is every minimized window, the most recently used first.
    mutating func update(minimized: [ID]) {
        let current = Set(minimized)
        ids.removeAll { !current.contains($0) }
        let known = Set(ids)
        ids.append(contentsOf: minimized.reversed().filter { !known.contains($0) })
    }

    func mostRecent(among candidates: [ID]) -> ID? {
        let candidates = Set(candidates)
        return ids.last { candidates.contains($0) }
    }
}
