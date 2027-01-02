//
//  SavedTileOrder.swift
//  Doca
//

/// Changes the saved tiles from what the dock shows. The saved list holds more:
/// hidden apps, apps that cannot be found right now, folders made only of
/// those, and the Trash in Shelve mode. A drag does not know about them, so
/// they have to come through it untouched.
nonisolated enum SavedTileOrder {
    /// - Parameter shown: The tiles the dock shows, in their new order. They
    ///   share out the places they held before.
    /// - Returns: The same items, always all of them.
    static func reordered<Item>(_ saved: [Item], shown: [String], id: (Item) -> String) -> [Item] {
        let places = Dictionary(shown.enumerated().map { ($1, $0) }) { first, _ in first }
        var moved = saved
            .compactMap { item in places[id(item)].map { (place: $0, item: item) } }
            .sorted { $0.place < $1.place }
            .makeIterator()
        return saved.map { item in
            places[id(item)] == nil ? item : moved.next()?.item ?? item
        }
    }

    /// Where a new item goes in the saved list.
    /// - Parameter index: Its place among the tiles the dock shows.
    static func insertionIndex(_ index: Int, in saved: [String], shown: [String]) -> Int {
        let index = max(index, 0)
        if index < shown.count, let next = saved.firstIndex(of: shown[index]) { return next }
        return shown.compactMap(saved.firstIndex(of:)).max().map { $0 + 1 } ?? 0
    }
}
