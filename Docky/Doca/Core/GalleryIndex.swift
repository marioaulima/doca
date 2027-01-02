//
//  GalleryIndex.swift
//  Doca
//

import Foundation

/// A group in the gallery sidebar: one per widget category, plus the things
/// that are not widgets and the widgets other people made.
nonisolated enum GallerySection: Hashable, Identifiable, Sendable {
    case widgets(WidgetCategory)
    case dockItems
    case community

    /// Sidebar order.
    static let ordered: [GallerySection] = WidgetCategory.allCases.map(GallerySection.widgets) + [.dockItems, .community]

    /// Where a widget belongs, given the string its kind is saved as.
    init(widgetKind rawValue: String) {
        if let widget = NativeWidget(persistedValue: rawValue) {
            self = .widgets(widget.category)
            return
        }
        switch rawValue {
        case "calendar", "calendarDate", "reminders", "search": self = .widgets(.productivity)
        case "batteries", "systemStatus": self = .widgets(.system)
        case "nowPlaying", "photoFrame": self = .widgets(.media)
        case "weather": self = .widgets(.lifestyle)
        default: self = .community
        }
    }

    var id: String {
        switch self {
        case .widgets(let category): "widgets:\(category.rawValue)"
        case .dockItems: "dock-items"
        case .community: "community"
        }
    }

    var title: String {
        switch self {
        case .widgets(let category): category.title
        case .dockItems: String(localized: "Dock Items")
        case .community: String(localized: "Community")
        }
    }

    var symbolName: String {
        switch self {
        case .widgets(let category): category.symbolName
        case .dockItems: "dock.rectangle"
        case .community: "puzzlepiece.extension"
        }
    }
}

/// The text and category of one thing the gallery offers.
nonisolated struct GalleryEntry: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let detail: String
    let section: GallerySection
}

/// Groups, counts and searches what the gallery offers.
nonisolated struct GalleryIndex: Sendable {
    struct Group: Equatable, Identifiable, Sendable {
        let section: GallerySection
        let entries: [GalleryEntry]

        var id: String { section.id }
    }

    /// Every section that has something in it, in sidebar order.
    let groups: [Group]
    private let searchTexts: [String: String]

    init(entries: [GalleryEntry]) {
        let bySection = Dictionary(grouping: entries, by: \.section)
        groups = GallerySection.ordered.compactMap { section in
            bySection[section].map { Group(section: section, entries: $0) }
        }
        searchTexts = Dictionary(
            entries.map { ($0.id, Self.fold("\($0.title) \($0.detail) \($0.section.title)")) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    var totalCount: Int {
        groups.reduce(0) { $0 + $1.entries.count }
    }

    /// What to show for the current sidebar choice and search text. A search
    /// looks everywhere, whatever the sidebar says. `nil` means "All".
    func groups(in section: GallerySection?, matching searchText: String) -> [Group] {
        let words = Self.fold(searchText).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else {
            guard let section else { return groups }
            return groups.filter { $0.section == section }
        }
        return groups.compactMap { group in
            let matches = group.entries.filter { entry in
                let text = searchTexts[entry.id] ?? ""
                return words.allSatisfy { text.contains($0) }
            }
            return matches.isEmpty ? nil : Group(section: group.section, entries: matches)
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }
}
