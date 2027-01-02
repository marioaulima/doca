//
//  GalleryModel.swift
//  Doca
//

import Accessibility
import Foundation
import Observation

/// State of the gallery: what it offers, what is being shown, and adding
/// things to the dock.
@Observable
final class GalleryModel {
    private(set) var index = GalleryIndex(entries: [])
    private(set) var items: [String: GalleryItem] = [:]

    var searchText = ""
    /// `nil` shows everything.
    private(set) var section: GallerySection?
    /// The item under the pointer or with keyboard focus. Its description is
    /// shown at the bottom of the panel.
    var highlightedItemID: String?
    /// The item that was just added and shows a checkmark.
    private(set) var confirmedItemID: String?
    /// Changes each time the gallery opens, so the view can reset focus.
    private(set) var openCount = 0

    /// Position inside the overlay window, with the origin at the top left.
    var panelFrame: CGRect = .zero
    var dockFrame: CGRect = .zero

    private var chosenSpans: [String: TileSpan] = [:]
    @ObservationIgnored private var confirmationTask: Task<Void, Never>?

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var visibleGroups: [GalleryIndex.Group] {
        index.groups(in: section, matching: searchText)
    }

    func open(with available: [GalleryItem] = GalleryItem.available()) {
        items = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        index = GalleryIndex(entries: available.map(\.entry))
        searchText = ""
        highlightedItemID = nil
        confirmedItemID = nil
        if let section, !index.groups.contains(where: { $0.section == section }) {
            self.section = nil
        }
        openCount += 1
    }

    func show(_ section: GallerySection?) {
        self.section = section
        searchText = ""
    }

    // MARK: Size

    /// Widgets are always one tile wide on a dock at the side of the screen,
    /// so there is no size to choose there.
    func offersSizes(for item: GalleryItem) -> Bool {
        item.spans.count > 1 && !isDockVertical
    }

    func span(for item: GalleryItem) -> TileSpan? {
        chosenSpans[item.id] ?? item.defaultSpan
    }

    /// The width the item has in the dock as it is now.
    func displayedSpan(for item: GalleryItem) -> TileSpan {
        isDockVertical ? .one : span(for: item) ?? .one
    }

    func choose(_ span: TileSpan, for item: GalleryItem) {
        guard offersSizes(for: item), item.spans.contains(span) else { return }
        chosenSpans[item.id] = span
    }

    private var isDockVertical: Bool {
        DockyPreferences.shared.windowPosition
            .resolved(systemOrientation: DockSettingsService.shared.orientation)
            .isVertical
    }

    // MARK: Adding

    /// Adds the item after the last pinned tile.
    func add(_ item: GalleryItem) {
        guard let pinnedItem = TileContainerView.makePinnedItem(from: item.paletteItem, widgetSpan: span(for: item)) else {
            return
        }
        TileStore.shared.insertPinnedItem(pinnedItem, at: .max)
        confirm(item)
    }

    func beginDrag(_ item: GalleryItem) -> NSItemProvider {
        DockEditModeService.shared.beginPaletteDrag(item: item.paletteItem, widgetSpan: span(for: item))
        return NSItemProvider(object: item.id as NSString)
    }

    /// Shows a checkmark on the item for a moment.
    func confirm(_ item: GalleryItem) {
        confirmedItemID = item.id
        AccessibilityNotification.Announcement(String(localized: "\(item.entry.title) added to the dock")).post()
        confirmationTask?.cancel()
        confirmationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled else { return }
            self?.confirmedItemID = nil
        }
    }
}
