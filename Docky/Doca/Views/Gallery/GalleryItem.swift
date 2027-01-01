//
//  GalleryItem.swift
//  Doca
//

import Foundation

/// One thing the gallery can add to the dock.
struct GalleryItem: Identifiable {
    let entry: GalleryEntry
    let paletteItem: DockEditPaletteItem
    /// Widths to choose from. Empty for things that are not widgets.
    let spans: [TileSpan]
    let defaultSpan: TileSpan?

    var id: String { entry.id }

    /// Read again each time the gallery opens, because community widgets load
    /// after launch.
    static func available() -> [GalleryItem] {
        WidgetCatalog.paletteRegistrations.map { GalleryItem(registration: $0) } + dockItems
    }

    private init(registration: WidgetRegistration) {
        let kind = registration.kind
        paletteItem = .widget(ownerBundleIdentifier: registration.ownerBundleIdentifier, kind: kind)
        // Four tiles is a width only themes use.
        let spans = kind.supportedSpans.filter { $0 != .four }
        self.spans = spans
        defaultSpan = spans.contains(registration.defaultSpan) ? registration.defaultSpan : spans.last
        entry = GalleryEntry(
            id: paletteItem.id,
            title: kind.title,
            detail: kind.galleryDetail,
            section: GallerySection(widgetKind: kind.rawValue)
        )
    }

    private init(dockItem: DockEditPaletteItem, span: TileSpan? = nil, title: String, detail: String) {
        paletteItem = dockItem
        spans = []
        defaultSpan = span
        entry = GalleryEntry(id: dockItem.id, title: title, detail: detail, section: .dockItems)
    }

    private static var dockItems: [GalleryItem] {
        [
            GalleryItem(
                dockItem: .smartStack,
                span: .three,
                title: String(localized: "Smart Stack"),
                detail: String(localized: "Several widgets in one spot. Scroll to switch between them.")
            ),
            GalleryItem(
                dockItem: .launchpad,
                title: String(localized: "Launchpad"),
                detail: String(localized: "Shows all your apps, full screen.")
            ),
            GalleryItem(
                dockItem: .startMenu,
                title: String(localized: "Start Menu"),
                detail: String(localized: "Recent files, all apps and power options in a small menu.")
            ),
            GalleryItem(
                dockItem: .spacer,
                title: String(localized: "Spacer"),
                detail: String(localized: "An empty tile that separates its neighbors.")
            ),
            GalleryItem(
                dockItem: .flexibleSpacer,
                title: String(localized: "Flexible Spacer"),
                detail: String(localized: "Takes up the free space when the dock fills the screen edge.")
            ),
            GalleryItem(
                dockItem: .divider,
                title: String(localized: "Divider"),
                detail: String(localized: "A thin line between two groups of tiles.")
            ),
        ]
    }
}

private extension WidgetKind {
    var galleryDetail: String {
        switch self {
        case .calendar: String(localized: "Today's date and your next event.")
        case .calendarDate: String(localized: "The weekday and the day of the month.")
        case .reminders: String(localized: "Your open reminders and what is due next.")
        case .batteries: String(localized: "Battery levels of this Mac and its accessories.")
        case .systemStatus: String(localized: "Processor, memory and network in one place.")
        case .nowPlaying: String(localized: "What is playing, with playback controls.")
        case .weather: String(localized: "The weather where you are.")
        case .search: String(localized: "Searches the web in your default browser.")
        case .photoFrame: String(localized: "A slideshow of photos you choose.")
        case .external(let identifier):
            if let author = ExternalWidgetRegistry.shared.metadata(for: identifier)?.author, !author.isEmpty {
                String(localized: "Community widget by \(author).")
            } else {
                String(localized: "Community widget.")
            }
        case .native(let widget): widget.subtitle
        }
    }
}
