import CoreGraphics
import Testing
@testable import DocaCore

@Suite struct GalleryIndexTests {
    private let index = GalleryIndex(entries: [
        GalleryEntry(id: "spacer", title: "Spacer", detail: "Adds room between tiles.", section: .dockItems),
        GalleryEntry(id: "weather", title: "Weather", detail: "Météo for your location.", section: .widgets(.lifestyle)),
        GalleryEntry(id: "digital", title: "Digital Clock", detail: "The time and date.", section: .widgets(.clocks)),
        GalleryEntry(id: "analog", title: "Analog Clock", detail: "A classic face.", section: .widgets(.clocks)),
    ])

    private func ids(_ searchText: String, in section: GallerySection? = nil) -> [String] {
        index.groups(in: section, matching: searchText).flatMap(\.entries).map(\.id)
    }

    @Test(arguments: [
        ("calendar", WidgetCategory.productivity), ("reminders", .productivity),
        ("batteries", .system), ("systemStatus", .system),
        ("nowPlaying", .media), ("photoFrame", .media), ("weather", .lifestyle),
    ])
    func mapsExistingWidgets(kind: String, category: WidgetCategory) {
        #expect(GallerySection(widgetKind: kind) == .widgets(category))
    }

    @Test(arguments: NativeWidget.allCases)
    func mapsOurWidgetsToTheirOwnCategory(widget: NativeWidget) {
        #expect(GallerySection(widgetKind: widget.persistedValue) == .widgets(widget.category))
    }

    @Test func putsExternalWidgetsInCommunity() {
        #expect(GallerySection(widgetKind: "external:com.example.widget") == .community)
    }

    @Test func listsOnlySectionsWithContentInSidebarOrder() {
        #expect(index.groups.map(\.section) == [.widgets(.clocks), .widgets(.lifestyle), .dockItems])
        #expect(index.groups.map(\.entries.count) == [2, 1, 1])
        #expect(index.totalCount == 4)
    }

    @Test func showsOneSectionOrAll() {
        #expect(ids("", in: .widgets(.clocks)) == ["digital", "analog"])
        #expect(ids("") == ["digital", "analog", "weather", "spacer"])
        #expect(ids("  \n") == ids(""))
    }

    @Test(arguments: [
        ("CLOCK", ["digital", "analog"]),      // name, any case
        ("classic", ["analog"]),               // description
        ("dock items", ["spacer"]),            // category
        ("meteo", ["weather"]),                // accent in the text
        ("wéather", ["weather"]),              // accent in the search
        ("clock digital", ["digital"]),        // words in any order
        (" spacer ", ["spacer"]),
        ("hologram", []),
    ])
    func searches(text: String, expected: [String]) {
        #expect(ids(text) == expected)
    }

    @Test func searchIgnoresTheChosenSection() {
        #expect(ids("weather", in: .dockItems) == ["weather"])
    }
}

@Suite struct GalleryPanelPlacementTests {
    /// 1280x800 with a menu bar at the top.
    private let visible = CGRect(x: 0, y: 0, width: 1280, height: 768)

    @Test(arguments: [
        ("bottom", CGRect(x: 240, y: 0, width: 800, height: 90)),
        ("top", CGRect(x: 240, y: 678, width: 800, height: 90)),
        ("left", CGRect(x: 0, y: 100, width: 90, height: 560)),
        ("right", CGRect(x: 1190, y: 100, width: 90, height: 560)),
        ("bottom, full width", CGRect(x: 0, y: 0, width: 1280, height: 90)),
        ("floating low", CGRect(x: 300, y: 150, width: 700, height: 80)),
        ("floating high", CGRect(x: 300, y: 560, width: 700, height: 80)),
        ("floating corner", CGRect(x: 900, y: 40, width: 360, height: 80)),
    ])
    func staysOnScreenAndOffTheDock(name: String, dock: CGRect) {
        let frame = GalleryPanelPlacement.frame(dock: dock, visible: visible)
        #expect(visible.contains(frame), "\(name)")
        #expect(!frame.intersects(dock), "\(name)")
        #expect(frame.width >= GalleryPanelPlacement.minimumSize.width, "\(name)")
        #expect(frame.height >= GalleryPanelPlacement.minimumSize.height, "\(name)")
    }

    @Test func opensNextToTheDock() {
        let gap = GalleryPanelPlacement.gap
        let bottom = CGRect(x: 240, y: 0, width: 800, height: 90)
        #expect(GalleryPanelPlacement.frame(dock: bottom, visible: visible).minY == bottom.maxY + gap)
        let top = CGRect(x: 240, y: 678, width: 800, height: 90)
        #expect(GalleryPanelPlacement.frame(dock: top, visible: visible).maxY == top.minY - gap)
        let left = CGRect(x: 0, y: 100, width: 90, height: 560)
        #expect(GalleryPanelPlacement.frame(dock: left, visible: visible).minX == left.maxX + gap)
        let right = CGRect(x: 1190, y: 100, width: 90, height: 560)
        #expect(GalleryPanelPlacement.frame(dock: right, visible: visible).maxX == right.minX - gap)
    }

    @Test func staysPutWhenTheDockGrowsToOneSide() {
        let before = CGRect(x: 300, y: 0, width: 700, height: 90)
        let open = GalleryPanelPlacement.frame(dock: before, visible: visible)
        let wider = CGRect(x: 300, y: 0, width: 760, height: 90)
        #expect(GalleryPanelPlacement.frame(dock: wider, visible: visible) != open)
        #expect(GalleryPanelPlacement.frame(dock: wider, visible: visible, current: open) == open)
    }

    @Test func followsADockThatMovesCloserOrToAnotherEdge() {
        let bottom = CGRect(x: 240, y: 0, width: 800, height: 90)
        let open = GalleryPanelPlacement.frame(dock: bottom, visible: visible)
        for dock in [
            CGRect(x: 240, y: 0, width: 800, height: 110),
            CGRect(x: 240, y: 678, width: 800, height: 90),
            CGRect(x: 0, y: 100, width: 90, height: 560),
        ] {
            let frame = GalleryPanelPlacement.frame(dock: dock, visible: visible, current: open)
            #expect(frame == GalleryPanelPlacement.frame(dock: dock, visible: visible))
        }
    }

    @Test func worksOnADisplayWithNegativeCoordinates() {
        let second = CGRect(x: -1920, y: -200, width: 1920, height: 1055)
        let dock = CGRect(x: -1400, y: -200, width: 900, height: 90)
        let frame = GalleryPanelPlacement.frame(dock: dock, visible: second)
        #expect(second.contains(frame))
        #expect(!frame.intersects(dock))
        #expect(frame.midX == dock.midX)
    }

    @Test(arguments: [CGRect.zero, CGRect(x: 5000, y: 5000, width: 400, height: 80)])
    func centersWhenTheDockIsNotOnThisScreen(dock: CGRect) {
        let frame = GalleryPanelPlacement.frame(dock: dock, visible: visible)
        #expect(visible.contains(frame))
        #expect(frame.size == GalleryPanelPlacement.idealSize)
    }

    @Test func coversTheDockWhenNoSideHasRoom() {
        let small = CGRect(x: 0, y: 0, width: 640, height: 480)
        let frame = GalleryPanelPlacement.frame(dock: CGRect(x: 20, y: 200, width: 600, height: 80), visible: small)
        #expect(small.contains(frame))
        #expect(frame.height >= GalleryPanelPlacement.minimumSize.height)
    }
}
