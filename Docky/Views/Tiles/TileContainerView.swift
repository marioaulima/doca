//
//  TileContainerView.swift
//  Docky
//

import SwiftUI
import UniformTypeIdentifiers
import OSLog

struct TileContainerView: View {
    static let edgePadding: CGFloat = 8
    private let reorderAnimation: Animation = .easeInOut(duration: 0.18)
    /// For the icon shown where the dragged one would land, while the dragged
    /// one is under the pointer.
    private static let ghostOpacity = 0.4
    /// How long an app is held over another one before a drop puts both in a
    /// folder. On its way to a place in the row it crosses the middle of every
    /// icon in between.
    private static let folderDwell: TimeInterval = 0.3
    private static let logger = Logger(subsystem: "gt.quintero.Docky", category: "TileDrag")

    @ObservedObject private var store = TileStore.shared
    private let dockSettings = DockSettingsService.shared
    let layout: DockLayoutService
    @Bindable private var preferences = DockyPreferences.shared
    @ObservedObject private var editMode = DockEditModeService.shared
    @ObservedObject private var dockDrag = DockDragService.shared
    private var magnificationState: TileMagnificationState { layout.tileMagnification }

    @State private var draggedTileID: String?
    /// From the pointer to the middle of the dragged icon, on screen.
    @State private var draggedTileGrabOffset: CGVector = .zero
    /// Where the dragged icon was picked up, on screen.
    @State private var liftedTileFrame = CGRect.null
    @State private var isDraggedTileOut = false
    /// Set while the dragged tile is out of the dock and a drop would remove it.
    @State private var draggedTileRemoval: TileDragRemoval?
    /// The tile whose icon is flying to its place, faint until it lands.
    @State private var landingTileID: String?
    @State private var canvasAnchor = TileCanvasAnchor()
    @State private var scrollDecision = ScrollDecision()
    /// Where the dock holds a place open for the dragged tile. Nil while a drop
    /// would remove it.
    @State private var draggedTileGap: DragGap?
    @State private var draggedAppFolderTargetTileID: String?
    /// The tile the dragged app is held over, before and after it is offered as
    /// the target.
    @State private var folderWait: (tileID: String, offer: DispatchWorkItem)?
    /// The folder the dropped apps are flying into.
    @State private var receivingFolder: (tileID: String, join: FolderJoin)?
    @State private var draggedTrashTargetTileID: String?
    @State private var draggedAdditionalTileIDs: [String] = []
    @State private var draggedPickupCandidateTileID: String?
    @State private var tileFrames: [String: CGRect] = [:]

    private enum DragGap: Equatable {
        /// Beside the place the tile came from, where it goes back to.
        case home
        case slot(TileDropSlot)
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        GeometryReader { proxy in
            overflowWrappedContent(in: proxy)
            .onPreferenceChange(TileFramePreferenceKey.self) { frames in
                tileFrames = frames
                layout.tileFrames = frames
                layout.structuralTileIDs = Set(displayTiles.filter(\.isStructural).map(\.id))
            }
            .onAppear { layout.setTileCanvasFrame(proxy.frame(in: .global)) }
            .onChange(of: proxy.frame(in: .global)) { frame in
                layout.setTileCanvasFrame(frame)
            }
            .onChange(of: dockDrag.cursorLocation) { location in
                guard isDragTarget else { return }
                updateExternalDragDestinationIndex(at: location)
                updatePaletteDropDestinationFromCursor(at: location)
            }
            .onChange(of: dockDrag.kind) { kind in
                if kind == nil {
                    dockDrag.destinationIndex = nil
                } else if isDragTarget {
                    updateExternalDragDestinationIndex(at: dockDrag.cursorLocation)
                }
            }
            .onChange(of: editMode.paletteDrag) { paletteDrag in
                if paletteDrag == nil {
                    editMode.paletteDropDestination = nil
                } else if isDragTarget {
                    updatePaletteDropDestinationFromCursor(at: dockDrag.cursorLocation)
                }
            }
            // Tiles that come or go move on the clock of `tileMotion`.
            .animation(layout.tileMotion.movedRoom ? nil : reorderAnimation, value: displayTiles)
            .onChange(of: isDraggedTileMissing) {
                if isDraggedTileMissing { TileDragSession.shared.cancel() }
            }
            .onChange(of: isDragUnderway) {
                layout.magnification.isSuspended = isDragUnderway
            }
            .onDisappear {
                if draggedTileID != nil { TileDragSession.shared.cancel() }
                layout.magnification.isSuspended = false
            }
        }
    }

    /// The dragged app quit, or its tile was removed some other way.
    private var isDraggedTileMissing: Bool {
        draggedTileID != nil && draggedTile == nil
    }

    private var isDragUnderway: Bool {
        draggedTileID != nil || dockDrag.kind != nil || editMode.paletteDrag != nil
    }

    /// Whether the drag's cursor location is in this dock's coordinates.
    private var isDragTarget: Bool {
        dockDrag.targetLayout === layout
    }

    @ViewBuilder
    private func overflowWrappedContent(in proxy: GeometryProxy) -> some View {
        tileCanvas(in: proxy)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tileCanvas(in proxy: GeometryProxy) -> some View {
        let target = displayTiles
        let collapsed = collapsedTileIDs
        let tiles = layout.tileMotion.tiles(for: target, collapsed: collapsed) { old, new in
            magnificationState.copySize(of: old, to: new)
        }
        let components = Self.layoutComponents(for: tiles)
        if draggedTileID == nil {
            scrollDecision.layout = scrollableSectionLayout(
                in: proxy,
                components: Self.layoutComponents(for: target.filter { !collapsed.contains($0.id) })
            )
        }
        let scrollableSectionLayout = scrollDecision.layout

        // Hand the pointer-independent layout inputs to the resolver. This
        // closure must not read the pointer: if it did, every pointer move
        // would rebuild every tile below.
        magnificationState.setContext(scrollableSectionLayout != nil ? nil : magnificationContext(
            for: tiles,
            growth: layout.isShrunkToFit ? nil : layout.magnificationGrowth
        ))
        return contentStack(components, scrollableSectionLayout: scrollableSectionLayout)
            .background(alignment: position.contentAlignment(.center)) {
                if !fillsAxis { chrome(along: nil) }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                layout.setDrawnRow(frame)
            }
            .modifier(MagnificationAnchorOffset(isVertical: position.isVertical, state: magnificationState))
            // A fixed size, because the row can be longer than the canvas while
            // a tile leaves: a floating dock's window is only as long as its
            // tiles. The row then sticks out on the sides its alignment allows.
            .frame(
                width: proxy.size.width,
                height: proxy.size.height,
                alignment: position.contentAlignment(layout.alignment)
            )
            .background(alignment: position.contentAlignment(layout.alignment)) {
                if fillsAxis { chrome(along: projected(size: layout.chromeSize)) }
            }
            .background(TileCanvasAnchorView(anchor: canvasAnchor))
            .background(TileDragKeyMonitor(keyDownHandler: handleDragKeyDown))
    }

    /// Whether the dock spans its whole edge, whatever the tiles take.
    private var fillsAxis: Bool {
        preferences.effectiveWindowAxisSizing == .fullAxis
    }

    /// - Parameter length: Nil for the length of the view it is behind.
    private func chrome(along length: CGFloat?) -> some View {
        let size = layout.chromeSize
        // Zero before the window has measured the dock.
        let depth = position.isVertical ? size.width : size.height
        return DockChromeView(layout: layout)
            .frame(
                width: position.isVertical ? (depth > 0 ? depth : nil) : length,
                height: position.isVertical ? length : (depth > 0 ? depth : nil)
            )
    }

    /// The tiles bring the spacing after them, so it can open and close with
    /// them. The last one brings one too many.
    @ViewBuilder
    private func contentStack(
        _ components: [TileLayoutComponent],
        scrollableSectionLayout: ScrollableSectionLayout?
    ) -> some View {
        if position.isVertical {
            VStack(alignment: stackHorizontalAlignment, spacing: 0) {
                contentComponents(components, scrollableSectionLayout: scrollableSectionLayout)
            }
            .padding(.top, effectiveEdgePadding)
            .padding(.bottom, effectiveEdgePadding - effectiveTileSpacing)
        } else {
            HStack(alignment: stackVerticalAlignment, spacing: 0) {
                contentComponents(components, scrollableSectionLayout: scrollableSectionLayout)
            }
            .padding(.leading, effectiveEdgePadding)
            .padding(.trailing, effectiveEdgePadding - effectiveTileSpacing)
        }
    }

    @ViewBuilder
    private func contentComponents(
        _ components: [TileLayoutComponent],
        scrollableSectionLayout: ScrollableSectionLayout?
    ) -> some View {
        let count = Double(components.count)
        let sections = components.compactMap { component -> TileLayoutSection? in
            if case .section(let section) = component { section } else { nil }
        }
        ForEach(components) { component in
            componentView(
                component,
                scrollableSectionLayout: scrollableSectionLayout,
                isFirst: component.id == sections.first.map { "section:\($0.id)" },
                isLast: component.id == sections.last.map { "section:\($0.id)" }
            )
            .zIndex(count - Double(component.index ?? 0))
        }
    }

    @ViewBuilder
    private func componentView(
        _ component: TileLayoutComponent,
        scrollableSectionLayout: ScrollableSectionLayout?,
        isFirst: Bool,
        isLast: Bool
    ) -> some View {
        switch component {
        case .divider(let tile):
            tileView(for: tile)
                .zIndex(-1)
        case .section(let section):
            if let scrollableSectionLayout, scrollableSectionLayout.id == section.id {
                scrollableSectionView(
                    section,
                    axisLength: scrollableSectionLayout.axisLength,
                    leadingScrollInset: isFirst ? effectiveEdgePadding : 0,
                    trailingScrollInset: scrollContentTrailingInset(for: section, isLast: isLast)
                )
            } else {
                sectionTilesView(section.tiles)
            }
        }
    }

    @ViewBuilder
    private func scrollableSectionView(
        _ section: TileLayoutSection,
        axisLength: CGFloat,
        leadingScrollInset: CGFloat,
        trailingScrollInset: CGFloat
    ) -> some View {
        ScrollViewReader { scrollProxy in
            ScrollView(scrollAxes, showsIndicators: false) {
                Group {
                    if position.isVertical {
                        sectionTilesView(section.tiles)
                            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: stackHorizontalAlignment, vertical: .top))
                            .padding(.top, leadingScrollInset)
                            .padding(.bottom, trailingScrollInset - effectiveTileSpacing)
                    } else {
                        sectionTilesView(section.tiles)
                            .padding(.leading, leadingScrollInset)
                            .padding(.trailing, trailingScrollInset - effectiveTileSpacing)
                    }
                }
                // Follows the length and not the list of tiles, because a new
                // tile has no room yet when it enters the list.
                .onGeometryChange(for: CGFloat.self) { projected(size: $0.size) } action: { _ in
                    scrollSectionToEnd(section, using: scrollProxy)
                }
            }
            .padding(position.isVertical ? .bottom : .trailing, -trailingScrollInset)
            .padding(position.isVertical ? .top : .leading, -leadingScrollInset)
            .frame(
                width: position.isVertical ? nil : axisLength,
                height: position.isVertical ? axisLength : nil
            )
            .padding(position.isVertical ? .bottom : .trailing, effectiveTileSpacing)
            .onAppear {
                scrollSectionToEnd(section, using: scrollProxy)
            }
        }
    }

    @ViewBuilder
    private func sectionTilesView(_ tiles: [Tile]) -> some View {
        if position.isVertical {
            VStack(alignment: stackHorizontalAlignment, spacing: 0) {
                ForEach(tiles) { tile in
                    tileView(for: tile)
                }
            }
        } else {
            HStack(alignment: stackVerticalAlignment, spacing: 0) {
                ForEach(tiles) { tile in
                    tileView(for: tile)
                }
            }
        }
    }

    @ViewBuilder
    private func tileView(for tile: Tile) -> some View {
        let isTrashTile = tile.content == .trash
        let isLeaving = layout.tileMotion.isLeaving(tile.id)
        let opacity = opacity(of: tile, isLeaving: isLeaving)
        MagnifiedTileSlot(
            tile: tile,
            isDocumentDropTarget: !isTrashTile && dockDrag.documentTargetTileID == tile.id,
            folderJoin: folderJoin(of: tile),
            isTrashDropTarget: draggedTrashTargetTileID == tile.id
                || (isTrashTile && dockDrag.documentTargetTileID == tile.id),
            sizing: tileSizing,
            magnification: magnificationState.slot(for: tile.id),
            presence: layout.tileMotion.slot(for: tile.id),
            revision: layout.tileMotion.revision
        )
            .overlay(alignment: .topLeading) {
                if editMode.isActive, !tile.isDropGap, !isLeaving, TileRemoval.canRemove(tile) {
                    TileRemoveBadge(tileName: TileRemoval.name(of: tile), tileSize: effectiveTileSize) {
                        TileRemoval.remove(tile)
                    }
                    .padding(position.isVertical ? .leading : .top, (tileHeight - effectiveTileSize) / 2)
                }
            }
            .opacity(opacity)
            .animation(tile.isGhost ? .easeOut(duration: 0.15).delay(draggedTrashTargetTileID == nil ? 0 : 0.15) : nil, value: opacity)
            .allowsHitTesting(!tile.isDropGap && !isLeaving)
            .background(alignment: .topLeading) {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: TileFramePreferenceKey.self,
                        value: [tile.id: proxy.frame(in: .global)]
                    )
                }
            }
            // simultaneousGesture (not gesture) so the parent reorder drag
            // shares events with TileView's inner onTapGesture instead of
            // competing for them. With `.gesture()`, the parent claims
            // mouse-down and starves the inner tap even when the drag
            // never recognizes. For non-draggable tiles we mask the
            // gesture off so only subview gestures run.
            .simultaneousGesture(reorderGesture(for: tile), including: isTileDraggable(tile) ? .all : .subviews)
            .modifier(TileSpacing(
                spacing: effectiveTileSpacing,
                isVertical: position.isVertical,
                presence: layout.tileMotion.slot(for: tile.id),
                revision: layout.tileMotion.revision
            ))
            .transition(.identity)
    }

    private func folderJoin(of tile: Tile) -> FolderJoin? {
        if let receivingFolder, receivingFolder.tileID == tile.id { return receivingFolder.join }
        guard folderWait?.tileID == tile.id else { return nil }
        return FolderJoin(
            phase: draggedAppFolderTargetTileID == tile.id ? .ready : .waiting,
            apps: draggedSelectionBundleIdentifiers
        )
    }

    private func opacity(of tile: Tile, isLeaving: Bool) -> Double {
        // Its icon is on the way. The faint one keeps showing where it lands.
        if landingTileID == tile.id { return Self.ghostOpacity }
        guard tile.isGhost else { return 1 }
        return isLeaving || hoversDropTarget ? 0 : Self.ghostOpacity
    }

    /// Whether a drop would go into another tile and not into the open place.
    private var hoversDropTarget: Bool {
        draggedAppFolderTargetTileID != nil || draggedTrashTargetTileID != nil
    }

    private func draggedIcon(for tile: Tile, size: CGSize) -> some View {
        ZStack {
            draggedSelectionStackPreview(size: size)

            TileView(tile: tile, isDragging: true)
                .frame(width: size.width, height: size.height)
        }
        .docaTone()
        .environment(\.dockLayout, layout)
    }

    @ViewBuilder
    private func draggedSelectionStackPreview(size: CGSize) -> some View {
        let additionalBundleIdentifiers = draggedPreviewAdditionalBundleIdentifiers
        if !additionalBundleIdentifiers.isEmpty {
            ForEach(Array(additionalBundleIdentifiers.enumerated()), id: \.element) { index, bundleIdentifier in
                let depth = additionalBundleIdentifiers.count - index
                AppTileView(
                    tile: AppTile(bundleIdentifier: bundleIdentifier, displayName: ""),
                    clipShape: preferences.effectiveTileClipShape,
                    transparencyCompensationInset: dragPreviewStackTileChromeInset
                )
                .frame(width: size.width, height: size.height)
                .rotationEffect(.degrees(dragPreviewStackRotationDegrees(for: depth)))
                .offset(
                    x: dragPreviewStackOffset(for: depth),
                    y: dragPreviewStackOffset(for: depth + 1)
                )
            }
        }
    }

    private var displayTiles: [Tile] {
        guard let firstTile = store.tiles.first else {
            return store.tiles
        }

        // Shelve mode drops the leading Finder tile, so the first store
        // tile may be a regular pinned app — which is also surfaced via
        // `previewPinnedTiles`. Only pin the first tile to the front when
        // it actually is Finder; otherwise let the normal pinned-section
        // path render it once.
        let leadsWithFinder = firstTile.id == "pinned:com.apple.finder"
        var result: [Tile] = []
        if leadsWithFinder {
            result.append(firstTile)
        }
        result.append(contentsOf: previewPinnedTiles)
        var appendedTrailingSection = false

        let remainingTiles: ArraySlice<Tile> = leadsWithFinder
            ? store.tiles.dropFirst()
            : store.tiles[...]
        for tile in remainingTiles {
            if appendedTrailingSection {
                continue
            }

            if groupedOpenedAppFolderID(for: tile.id) != nil {
                continue
            }

            if tile.id == "divider:trailing" {
                result.append(tile)
                result.append(contentsOf: previewTrailingSectionTiles)
                appendedTrailingSection = true
                continue
            }

            if isPinnedReorderable(tileID: tile.id)
                || isTrailingReorderable(tileID: tile.id) {
                continue
            }
            result.append(tile)
        }

        if draggedTileGap == .home,
           let gap = dropGap(at: "home"),
           let index = result.firstIndex(where: { $0.id == draggedTileID }) {
            result.insert(gap, at: index + 1)
        }

        // Theme-level layout insertions apply after the editor-preview
        // merge: applying them in `TileStore.rebuildTiles` would lose
        // anything anchored past `divider:trailing` because this
        // method re-builds that section from `previewTrailingSectionTiles`.
        return TileStore.applyingThemeLayoutInsertions(to: result)
    }

    private var pinnedTiles: [Tile] {
        store.tiles.filter { isPinnedReorderable(tileID: $0.id) }
    }

    private var pinnedTileIDs: [String] {
        pinnedTiles.map(\.id)
    }

    private var groupedOpenedAppTilesByFolderID: [String: [Tile]] {
        let groupedEntries: [(folderID: String, tile: Tile)] = store.tiles.compactMap { tile in
            guard case .app = tile.content,
                  let folderID = groupedOpenedAppFolderID(for: tile.id) else {
                return nil
            }
            return (folderID: folderID, tile: tile)
        }

        return Dictionary(grouping: groupedEntries, by: { $0.folderID }).mapValues { entries in
            entries.map { $0.tile }
        }
    }

    private var trailingTiles: [Tile] {
        store.tiles.filter { isTrailingReorderable(tileID: $0.id) }
    }

    private var trailingTileIDs: [String] {
        trailingTiles.map(\.id)
    }

    private var previewPinnedTiles: [Tile] {
        expandedPinnedTiles(from: withDropGap(pinnedTiles, in: .pinned))
    }

    /// Where the dock holds a place open, for a tile that is dragged here from
    /// anywhere.
    private var dropSlot: TileDropSlot? {
        if draggedTileID != nil {
            guard case .slot(let slot) = draggedTileGap else { return nil }
            return slot
        }
        if let index = dockDrag.destinationIndex, let section = dockDrag.destinationSection {
            return TileDropSlot(section: section == .pinned ? .pinned : .trailing, index: index)
        }
        return editMode.paletteDropDestination.map {
            TileDropSlot(section: $0.section == .pinned ? .pinned : .trailing, index: $0.index)
        }
    }

    private func dropGap(at place: String) -> Tile? {
        if draggedTileID != nil {
            return draggedTile.map { .dropGap(at: place, content: $0.content, isGhost: true) }
        }
        // The system's drag image is hidden over an open place, so the icon
        // there is the only one.
        let moved = collapsedTileIDs
        let content: TileContent? = switch dockDrag.kind {
        // The tile it already has can be a widget, which is wider.
        case .app(_, let app): store.tiles.first { moved.contains($0.id) }?.content ?? .app(app)
        case .folder(_, let folder): .folder(folder)
        case .document: nil
        case nil: palettePreviewTile?.content
        }
        return content.map { .dropGap(at: place, content: $0, isGhost: false) }
    }

    private func withDropGap(_ tiles: [Tile], in section: TileDropSlot.Section) -> [Tile] {
        guard let slot = dropSlot, slot.section == section,
              let gap = dropGap(at: "\(section.rawValue):\(slot.index)") else {
            return tiles
        }
        let collapsed = collapsedTileIDs
        var result = tiles
        result.insert(gap, at: TileDropSlot.offset(
            ofIndex: slot.index,
            isShown: tiles.map { !collapsed.contains($0.id) }
        ))
        return result
    }

    /// Tiles that are in the row but take no room, because the gap stands for
    /// them. A dragged one has to stay: its gesture would end with its view.
    private var collapsedTileIDs: Set<String> {
        if draggedTileID != nil { return draggedSelectionTileIDs }
        guard dockDrag.destinationIndex != nil else { return [] }
        return switch dockDrag.kind {
        case .app(_, let app): tileIDs(ofApp: app.bundleIdentifier)
        case .folder(let url, _): tileIDs(ofFolder: url)
        case .document, nil: []
        }
    }

    /// The tiles that go away or move when this app is pinned.
    private func tileIDs(ofApp bundleIdentifier: String) -> Set<String> {
        Set(store.tiles.filter {
            self.bundleIdentifier(for: $0) == bundleIdentifier && groupedOpenedAppFolderID(for: $0.id) == nil
        }.map(\.id))
    }

    /// The tile that moves when this folder is dropped in the dock again.
    private func tileIDs(ofFolder url: URL) -> Set<String> {
        Set([store.trailingFolderTileID(for: url)].compactMap { $0 })
    }

    private var draggedAppFolderIdentifier: String? {
        guard let draggedTile,
              case .appFolder(let folder) = draggedTile.content else {
            return nil
        }

        return folder.identifier
    }

    private func expandedPinnedTiles(from baseTiles: [Tile]) -> [Tile] {
        var result: [Tile] = []

        for tile in baseTiles {
            result.append(tile)

            guard case .appFolder(let folder) = tile.content else {
                continue
            }

            guard folder.identifier != draggedAppFolderIdentifier else {
                continue
            }

            result.append(contentsOf: groupedOpenedAppTilesByFolderID[folder.identifier] ?? [])
        }

        return result
    }

    private var palettePreviewTile: Tile? {
        guard let paletteDrag = editMode.paletteDrag else {
            return nil
        }

        switch paletteDrag.item {
        case .launchpad:
            return Tile(
                id: "editor-preview:launchpad",
                content: .launchpad(LaunchpadTile(identifier: "editor-preview:launchpad"))
            )
        case .startMenu:
            return Tile(
                id: "editor-preview:start-menu",
                content: .startMenu(StartMenuTile(identifier: "editor-preview:start-menu"))
            )
        case .spacer:
            return Tile(id: "editor-preview:spacer", content: .spacer)
        case .flexibleSpacer:
            // Render the in-dock drop preview as a fixed-size spacer so the
            // user has a tile-sized target to land on; the dropped tile is
            // still persisted as `.flexibleSpacer` via the palette item
            // factory and stretches once committed.
            return Tile(id: "editor-preview:flexible-spacer", content: .spacer)
        case .divider:
            return Tile(id: "editor-preview:divider", content: .divider)
        case .widget(let ownerBundleIdentifier, let kind):
            let span = resolvedPaletteWidgetSpan(
                ownerBundleIdentifier: ownerBundleIdentifier,
                kind: kind,
                requestedSpan: paletteDrag.widgetSpan
            )
            return Tile(
                id: "editor-preview:widget",
                content: .widget(WidgetTile(
                    identifier: "editor-preview:widget",
                    title: kind.title,
                    kind: kind,
                    ownerBundleIdentifier: ownerBundleIdentifier,
                    span: span
                ))
            )
        case .smartStack:
            return Tile(
                id: "editor-preview:smart-stack",
                content: .smartStack(SmartStackTile(
                    identifier: "editor-preview:smart-stack",
                    title: "Smart Stack",
                    widgets: WidgetCatalog.smartStackRegistrations.map { $0.makeTile() },
                    span: .three
                ))
            )
        }
    }

    private var previewTrailingTiles: [Tile] {
        withDropGap(trailingTiles, in: .trailing)
    }

    private var previewTrailingSectionTiles: [Tile] {
        let minimizedWindowTiles = store.tiles.compactMap { tile in
            if case .minimizedWindow = tile.content {
                return tile
            }
            return nil
        }

        guard !minimizedWindowTiles.isEmpty else {
            return previewTrailingTiles
        }

        var result: [Tile] = []
        var insertedMinimizedWindows = false

        for tile in previewTrailingTiles {
            if !insertedMinimizedWindows, case .trash = tile.content {
                result.append(contentsOf: minimizedWindowTiles)
                insertedMinimizedWindows = true
            }
            result.append(tile)
        }

        if !insertedMinimizedWindows {
            result.append(contentsOf: minimizedWindowTiles)
        }

        return result
    }

    private var draggedTile: Tile? {
        guard let draggedTileID else {
            return nil
        }

        return store.tiles.first { $0.id == draggedTileID }
    }

    private var orderedDraggedSelectionTileIDs: [String] {
        var result: [String] = []
        if let draggedTileID {
            result.append(draggedTileID)
        }

        for tileID in draggedAdditionalTileIDs where !result.contains(tileID) {
            result.append(tileID)
        }

        return result
    }

    private var draggedSelectionTileIDs: Set<String> {
        Set(orderedDraggedSelectionTileIDs)
    }

    private var draggedSelectionBundleIdentifiers: [String] {
        var seen: Set<String> = []
        var result: [String] = []

        for tileID in orderedDraggedSelectionTileIDs {
            guard let bundleIdentifier = bundleIdentifier(forTileID: tileID),
                  seen.insert(bundleIdentifier).inserted else {
                continue
            }
            result.append(bundleIdentifier)
        }

        return result
    }

    private var draggedPreviewAdditionalBundleIdentifiers: [String] {
        Array(draggedSelectionBundleIdentifiers.dropFirst().suffix(3))
    }

    private var isCollectingAdditionalAppsDuringDrag: Bool {
        draggedBundleIdentifier != nil
    }

    private var hasCollectedAdditionalAppsDuringDrag: Bool {
        !draggedAdditionalTileIDs.isEmpty
    }

    private var scrollAxes: Axis.Set {
        position.isVertical ? .vertical : .horizontal
    }

    private static func layoutComponents(for tiles: [Tile]) -> [TileLayoutComponent] {
        var components: [TileLayoutComponent] = []
        var currentSectionID = "primary"
        var currentTiles: [Tile] = []

        func appendCurrentSection() {
            guard !currentTiles.isEmpty else { return }
            let idx = components.count
            components.append(.section(TileLayoutSection(index: idx, id: currentSectionID, tiles: currentTiles)))
            currentTiles = []
        }

        for tile in tiles {
            if tile.id == "divider:running" || tile.id == "divider:trailing" {
                appendCurrentSection()
                components.append(.divider(tile))
                currentSectionID = tile.id == "divider:running" ? "running" : "trailing"
                continue
            }

            currentTiles.append(tile)
        }

        appendCurrentSection()
        return components
    }

    private func scrollableSectionLayout(
        in proxy: GeometryProxy,
        components: [TileLayoutComponent]
    ) -> ScrollableSectionLayout? {
        guard preferences.overflowBehavior == .scroll else {
            return nil
        }

        let availableAxisLength = projected(size: proxy.size)
        guard totalAxisLength(for: components) > availableAxisLength else {
            return nil
        }

        let sections = components.compactMap { component -> TileLayoutSection? in
            if case .section(let section) = component {
                return section
            }
            return nil
        }
        guard let largestSection = sections.max(by: { axisLength(of: $0.tiles) < axisLength(of: $1.tiles) }) else {
            return nil
        }

        let viewportAxisLength = scrollableSectionAxisLength(
            for: largestSection.id,
            in: components,
            availableAxisLength: availableAxisLength
        )
        guard viewportAxisLength > 0 else {
            return nil
        }

        return ScrollableSectionLayout(index: largestSection.index, id: largestSection.id, axisLength: viewportAxisLength)
    }

    private func totalAxisLength(for components: [TileLayoutComponent]) -> CGFloat {
        let componentLengths = components.reduce(CGFloat(0)) { partialResult, component in
            partialResult + axisLength(of: component)
        }
        let spacings = CGFloat(max(0, components.count - 1)) * effectiveTileSpacing
        return componentLengths + spacings + effectiveEdgePadding * 2
    }

    private func scrollableSectionAxisLength(
        for sectionID: String,
        in components: [TileLayoutComponent],
        availableAxisLength: CGFloat
    ) -> CGFloat {
        let innerAvailableAxisLength = max(0, availableAxisLength - effectiveEdgePadding * 2)
        let spacings = CGFloat(max(0, components.count - 1)) * effectiveTileSpacing
        let fixedAxisLength = components.reduce(CGFloat(0)) { partialResult, component in
            switch component {
            case .section(let section) where section.id == sectionID:
                partialResult
            default:
                partialResult + axisLength(of: component)
            }
        }
        return max(0, innerAvailableAxisLength - fixedAxisLength - spacings)
    }

    private func axisLength(of component: TileLayoutComponent) -> CGFloat {
        switch component {
        case .divider(let tile):
            let size = Self.size(
                for: tile,
                tileSize: effectiveTileSize,
                tileHeight: tileHeight,
                tileSpacing: effectiveTileSpacing,
                position: position,
                compactWidgets: layout.compactsWidgetsForOverflow
            )
            return projected(size: size)
        case .section(let section):
            return axisLength(of: section.tiles)
        }
    }

    private func axisLength(of tiles: [Tile]) -> CGFloat {
        let size = Self.contentSize(
            tiles: tiles,
            tileSize: effectiveTileSize,
            tileHeight: tileHeight,
            tileSpacing: effectiveTileSpacing,
            position: position,
            compactWidgets: layout.compactsWidgetsForOverflow,
            edgePadding: 0
        )
        return projected(size: size)
    }

    private func scrollSectionToEnd(_ section: TileLayoutSection, using scrollProxy: ScrollViewProxy) {
        guard !isDragUnderway,
              let lastTileID = section.tiles.last?.id else {
            return
        }

        DispatchQueue.main.async {
            scrollProxy.scrollTo(lastTileID, anchor: sectionScrollAnchor)
        }
    }

    private var sectionScrollAnchor: UnitPoint {
        position.isVertical ? .bottom : .trailing
    }

    private func scrollContentTrailingInset(for section: TileLayoutSection, isLast: Bool) -> CGFloat {
        if isLast {
            return effectiveEdgePadding
        }

        if preferences.effectiveShowsActivePinnedSeparator, section.id == "primary" {
            return effectiveTileSize * 0.25
        }

        return 0
    }

    private var effectiveEdgePadding: CGFloat {
        layout.scaled(Self.edgePadding)
    }

    private var effectiveTileSize: CGFloat {
        layout.scaled(baseTileSize)
    }

    private var effectiveTileSpacing: CGFloat {
        layout.scaled(preferences.effectiveTileSpacing)
    }

    private var dragPreviewStackTileChromeInset: CGFloat {
        floor(effectiveTileSize * 3 / 32)
    }

    private func dragPreviewStackRotationDegrees(for depth: Int) -> Double {
        let magnitude = Double(depth) * (Double(depth) + 0.5)
        return depth.isMultiple(of: 2) ? magnitude : -magnitude
    }
    
    private func dragPreviewStackOffset(for depth: Int) -> Double {
        let magnitude = Double(depth) * 2.5
        return depth.isMultiple(of: 2) ? magnitude : -magnitude
    }

    private var tileHeight: CGFloat {
        effectiveTileSize + layout.scaled(preferences.effectiveTileVerticalPadding) * 2
    }

    private var baseTileSize: CGFloat {
        dockSettings.displayTileSize
    }

    private var position: ResolvedDockWindowPosition {
        layout.position
    }

    /// Cross-axis alignment that pushes tiles toward the screen edge the
    /// dock is anchored to, so magnified icons grow inward (away from the
    /// edge) instead of bleeding off-screen.
    private var stackVerticalAlignment: VerticalAlignment {
        switch position {
        case .top: return .top
        case .bottom: return .bottom
        case .left, .right: return .center
        }
    }

    private var stackHorizontalAlignment: HorizontalAlignment {
        switch position {
        case .left: return .leading
        case .right: return .trailing
        case .top, .bottom: return .center
        }
    }

    /// Pointer-independent inputs for `TileMagnificationState`, which
    /// resolves per-tile sizes on each pointer move. Built once per canvas
    /// update; the tile list and every tile's resting extent are computed
    /// here instead of on every pointer move.
    ///
    /// Returns nil (magnification suppressed) where it would conflict with
    /// edit mode or when there's no headroom to grow into. A drag suspends the
    /// pointer instead, so the icons shrink back smoothly. Overflow rescaling does NOT disable it: when
    /// the dock is squished, magnification still pops icons up to the full
    /// `largeSize`, which is how Apple's Dock behaves. Scroll overflow IS
    /// disabled: the section's scroll offset and clipped viewport make
    /// cursor-to-tile mapping unreliable.
    private func magnificationContext(
        for tiles: [Tile],
        growth: MagnificationGrowth?
    ) -> TileMagnificationState.Context? {
        guard dockSettings.magnification,
              !editMode.isActive,
              dockSettings.largeSize > dockSettings.tileSize else {
            return nil
        }

        let restIconSize = effectiveTileSize
        let restTileHeight = tileHeight
        let spacing = effectiveTileSpacing
        let position = self.position
        let compactWidgets = layout.compactsWidgetsForOverflow
        let projectedExtent: (CGSize) -> CGFloat = { size in
            position.isVertical ? size.height : size.width
        }

        let items = tiles.map { tile in
            DockMagnificationLayout.Item(
                id: tile.id,
                restExtent: projectedExtent(Self.size(
                    for: tile,
                    tileSize: restIconSize,
                    tileHeight: restTileHeight,
                    tileSpacing: spacing,
                    position: position,
                    compactWidgets: compactWidgets
                )),
                magnifies: shouldMagnify(tile)
            )
        }

        // restIconSize is the scaled (possibly shrunken) resting extent so
        // the falloff lands at the rest size at the edge of the influence
        // radius. maxIconSize is the UNscaled `largeSize` so a crowded,
        // shrunken dock still pops icons up to their full magnified size.
        return TileMagnificationState.Context(
            canvasOrigin: layout.tileCanvasFrame.origin,
            canvasAxisLength: projected(size: layout.tileCanvasFrame.size),
            growth: growth,
            isVertical: position.isVertical,
            items: items,
            spacing: spacing,
            edgePadding: effectiveEdgePadding,
            restIconSize: restIconSize,
            maxIconSize: dockSettings.largeSize,
            magnifiedExtent: { index, iconSize in
                projectedExtent(Self.size(
                    for: tiles[index],
                    tileSize: iconSize,
                    tileHeight: iconSize + (restTileHeight - restIconSize),
                    tileSpacing: spacing,
                    position: position,
                    compactWidgets: compactWidgets
                ))
            }
        )
    }

    /// Tiles that participate in magnification. Dividers keep their
    /// natural extent. Widgets/smart stacks (and apps showing a widget)
    /// only magnify when they're 1×1 — wider spans would have to scale
    /// non-uniformly to grow, which warps their content.
    private func shouldMagnify(_ tile: Tile) -> Bool {
        switch tile.content {
        case .app(let app):
            if let widget = app.displayedWidget {
                return effectiveWidgetSpan(widget.span) == .one
            }
            return true
        case .folder, .trash, .appFolder, .minimizedWindow, .launchpad, .startMenu, .spacer, .flexibleSpacer:
            return true
        case .widget(let widget):
            return effectiveWidgetSpan(widget.span) == .one
        case .smartStack(let stack):
            return effectiveWidgetSpan(stack.span) == .one
        case .divider:
            return false
        }
    }

    private func effectiveWidgetSpan(_ span: TileSpan) -> TileSpan {
        Self.effectiveWidgetSpan(
            span,
            tileSize: effectiveTileSize,
            isVertical: position.isVertical,
            compactWidgets: layout.compactsWidgetsForOverflow
        )
    }

    private var tileSizing: TileSizing {
        TileSizing(
            restIconSize: effectiveTileSize,
            restTileHeight: tileHeight,
            spacing: effectiveTileSpacing,
            position: position,
            compactWidgets: layout.compactsWidgetsForOverflow,
            fillsAxis: fillsAxis
        )
    }

    private func isPinnedReorderable(tileID: String) -> Bool {
        store.isPinnedReorderable(tileID: tileID)
    }

    private func isTrailingReorderable(tileID: String) -> Bool {
        store.isTrailingReorderable(tileID: tileID)
    }

    private func isTileDraggable(_ tile: Tile) -> Bool {
        // Inline children of an app folder (rendered next to the folder
        // tile in inline / grouped-opened modes) are derived from the
        // folder's contents — reordering them as standalone tiles would
        // detach the relationship. Force users through the explicit
        // "Remove from Folder" action instead.
        if tile.id.hasPrefix("folder-running:") {
            return false
        }
        switch tile.content {
        case .app(let app):
            return !app.bundleIdentifier.isEmpty && app.bundleIdentifier != "com.apple.finder"
        case .minimizedWindow:
            return false
        case .appFolder:
            return isPinnedReorderable(tileID: tile.id)
        case .widget, .smartStack:
            return isPinnedReorderable(tileID: tile.id) || isTrailingReorderable(tileID: tile.id)
        case .launchpad, .startMenu, .spacer, .flexibleSpacer, .divider:
            return editMode.isActive && (isPinnedReorderable(tileID: tile.id) || isTrailingReorderable(tileID: tile.id))
        case .folder, .trash:
            return editMode.isActive && isTrailingReorderable(tileID: tile.id)
        }
    }

    private func makePinnedItem(from paletteDrag: DockEditPaletteDrag) -> PinnedTileItem? {
        Self.makePinnedItem(from: paletteDrag)
    }

    private func makePinnedItem(from paletteDrag: DockEditPaletteDrag?) -> PinnedTileItem? {
        guard let paletteDrag else { return nil }
        return Self.makePinnedItem(from: paletteDrag)
    }

    static func makePinnedItem(from paletteDrag: DockEditPaletteDrag) -> PinnedTileItem? {
        makePinnedItem(from: paletteDrag.item, widgetSpan: paletteDrag.widgetSpan)
    }

    static func makePinnedItem(from paletteItem: DockEditPaletteItem, widgetSpan: TileSpan?) -> PinnedTileItem? {
        return switch paletteItem {
        case .launchpad:
            PinnedTileItem.launchpad()
        case .startMenu:
            PinnedTileItem.startMenu()
        case .spacer:
            PinnedTileItem.spacer()
        case .flexibleSpacer:
            PinnedTileItem.flexibleSpacer()
        case .divider:
            PinnedTileItem.divider()
        case .widget(let ownerBundleIdentifier, let kind):
            PinnedTileItem.widget(
                kind: kind,
                ownerBundleIdentifier: ownerBundleIdentifier,
                span: resolvedPaletteWidgetSpan(
                    ownerBundleIdentifier: ownerBundleIdentifier,
                    kind: kind,
                    requestedSpan: widgetSpan
                )
            )
        case .smartStack:
            PinnedTileItem.smartStack()
        }
    }

    private func makeTrailingItem(from paletteDrag: DockEditPaletteDrag?) -> TrailingTileItem? {
        guard let paletteDrag else { return nil }
        return Self.makeTrailingItem(from: paletteDrag)
    }

    static func makeTrailingItem(from paletteDrag: DockEditPaletteDrag) -> TrailingTileItem? {
        return switch paletteDrag.item {
        case .launchpad:
            nil
        case .startMenu:
            nil
        case .spacer:
            TrailingTileItem.spacer()
        case .flexibleSpacer:
            TrailingTileItem.flexibleSpacer()
        case .divider:
            TrailingTileItem.divider()
        case .widget(let ownerBundleIdentifier, let kind):
            TrailingTileItem.widget(
                kind: kind,
                ownerBundleIdentifier: ownerBundleIdentifier,
                span: resolvedPaletteWidgetSpan(
                    ownerBundleIdentifier: ownerBundleIdentifier,
                    kind: kind,
                    requestedSpan: paletteDrag.widgetSpan
                )
            )
        case .smartStack:
            TrailingTileItem.smartStack()
        }
    }

    private func resolvedPaletteWidgetSpan(
        ownerBundleIdentifier: String,
        kind: WidgetKind,
        requestedSpan: TileSpan?
    ) -> TileSpan {
        let supportedSpans = kind.supportedSpans
        if let requestedSpan, supportedSpans.contains(requestedSpan) {
            return requestedSpan
        }

        if let catalogSpan = WidgetCatalog.staticRegistrations.first(where: {
            $0.ownerBundleIdentifier == ownerBundleIdentifier && $0.kind == kind
        })?.defaultSpan,
           supportedSpans.contains(catalogSpan) {
            return catalogSpan
        }

        return supportedSpans.last ?? .one
    }

    private func canDropInPinnedSection(_ tile: Tile) -> Bool {
        isPinnedReorderable(tileID: tile.id) || store.makePinnedItem(from: tile) != nil || bundleIdentifier(for: tile) != nil
    }

    private func canDropInTrailingSection(_ tile: Tile) -> Bool {
        isTrailingReorderable(tileID: tile.id) || store.makeTrailingItem(from: tile) != nil
    }

    private func reorderGesture(for tile: Tile) -> some Gesture {
        // Non-zero minimum so a pure click (no motion) never claims the
        // gesture. On Sequoia, minimumDistance: 0 caused mouse-down to
        // immediately start a drag, eating right-click and tap events.
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                updateDrag(for: tile, value: value)
            }
            .onEnded { value in
                endDrag(for: tile, value: value)
            }
    }

    private func updateDrag(for tile: Tile, value: DragGesture.Value) {
        guard isTileDraggable(tile) else {
            return
        }

        if draggedTileID == nil {
            guard !TileDragSession.shared.isPressSpent else { return }
            TileDragSession.shared.begin(holding: layout.window) { cancelDrag() }
            draggedTileID = tile.id
            draggedAdditionalTileIDs = []
            draggedTileGap = if let index = pinnedTileIDs.firstIndex(of: tile.id) {
                .slot(TileDropSlot(section: .pinned, index: index))
            } else if let index = trailingTileIDs.firstIndex(of: tile.id) {
                .slot(TileDropSlot(section: .trailing, index: index))
            } else {
                .home
            }
            if let gap = displayTiles.first(where: \.isDropGap) {
                magnificationState.copySize(of: tile.id, to: gap.id)
            }
            // Drag wins over hover/widget previews — they'd block the cursor
            // and confuse the reorder animation otherwise.
            WindowPreviewWindowController.shared.dismissCurrent()
            WidgetExpansionWindowController.shared.dismiss(sourceTileID: layout.sourceID(for: tile.id))
            liftIcon(of: tile, from: value.startLocation)
            TileStatusStore.shared.activity(layout.sourceID(for: tile.id)).isDragged = true
            Self.logger.info(
                "Drag started tile=\(tileLogDescription(tile), privacy: .public) gap=\(gapDescription, privacy: .public)"
            )
        }

        guard draggedTileID == tile.id else {
            return
        }

        // The pointer itself, not the gesture's location: that one is relative
        // to the dock's window, which moves when the dock changes size.
        let pointer = NSEvent.mouseLocation
        DraggedTilePanel.shared.move(to: CGPoint(
            x: pointer.x + draggedTileGrabOffset.dx,
            y: pointer.y + draggedTileGrabOffset.dy
        ))
        updateDropTarget(for: tile, at: value.location, pointer: pointer)
        DraggedTilePanel.shared.setLabel(draggedTileLabel(for: tile), edge: position)
    }

    /// Finds out what letting go here would do.
    private func updateDropTarget(for tile: Tile, at location: CGPoint, pointer: CGPoint) {
        updateDraggedOut(tile, pointer: pointer)
        guard !isDraggedTileOut else { return }

        draggedPickupCandidateTileID = dragPickupCandidateTileID(at: location)

        let groupTargetTileID = draggedBundleIdentifier == nil ? nil : appFolderDropTargetTileID(
            at: location,
            selectedTileIDs: draggedSelectionTileIDs,
            selectedBundleIdentifiers: draggedSelectionBundleIdentifiers
        )
        waitForFolder(with: groupTargetTileID)
        if let groupTargetTileID {
            draggedTrashTargetTileID = nil
            moveGap(beside: groupTargetTileID)
            return
        }

        if let trashTargetTileID = trashDropTargetTileID(at: location, sourceTileID: tile.id),
           removal(of: tile) != nil {
            draggedTrashTargetTileID = trashTargetTileID
            return
        }

        draggedTrashTargetTileID = nil
        guard !hasCollectedAdditionalAppsDuringDrag else { return }
        updateGap(for: tile, at: projected(point: location))
    }

    /// Offers to put the dragged app in a folder with this tile once it has been
    /// held there for a moment. Until then a drop goes to the open place.
    private func waitForFolder(with tileID: String?) {
        guard tileID != folderWait?.tileID else { return }
        folderWait?.offer.cancel()
        folderWait = nil
        draggedAppFolderTargetTileID = nil
        guard let tileID else {
            scaleCarriedIcon(for: nil)
            return
        }
        scaleCarriedIcon(for: .waiting)
        // A pointer at rest sends no events, also when the row moves under it.
        let offer = DispatchWorkItem {
            if let frame = tileFrames[tileID], let pointer = layout.window?.pointerOnTiles,
               folderTargetFrame(frame, isOffered: false).contains(pointer) {
                draggedAppFolderTargetTileID = tileID
                scaleCarriedIcon(for: .ready)
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                if let draggedTile {
                    DraggedTilePanel.shared.setLabel(draggedTileLabel(for: draggedTile), edge: position)
                }
            } else {
                waitForFolder(with: nil)
            }
        }
        folderWait = (tileID, offer)
        // Apps picked up along the way are only for making a folder.
        let dwell = hasCollectedAdditionalAppsDuringDrag ? 0 : Self.folderDwell
        DispatchQueue.main.asyncAfter(deadline: .now() + dwell, execute: offer)
    }

    private func scaleCarriedIcon(for phase: FolderJoin.Phase?) {
        let scale = FolderJoin.draggedScale(phase)
        switch phase {
        case nil:
            DraggedTilePanel.shared.scale(to: scale, over: 0.2)
        case .waiting:
            // On its way along the row it crosses many icons, and must not
            // pulse on each of them.
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            DraggedTilePanel.shared.scale(to: scale, over: Self.folderDwell, startsSlowly: true)
        case .ready, .receiving:
            let width = draggedTile.map { draggedIconSize(of: $0).width } ?? effectiveTileSize
            DraggedTilePanel.shared.scale(to: scale * min(1, effectiveTileSize / max(width, 1)), over: 0.25)
        }
    }

    /// The part of a tile that stands for a folder. Its ends stand for the
    /// places beside it, until the folder is offered: then it takes more than a
    /// small slip to lose it.
    private func folderTargetFrame(_ frame: CGRect, isOffered: Bool) -> CGRect {
        let inset = isOffered ? 0.04 : 0.18
        return position.isVertical
            ? frame.insetBy(dx: 0, dy: frame.height * inset)
            : frame.insetBy(dx: frame.width * inset, dy: 0)
    }

    /// Opens the place beside a tile the app may join. The tile itself has to
    /// stay under the pointer.
    private func moveGap(beside tileID: String) {
        let hidden = collapsedTileIDs
        guard !hasCollectedAdditionalAppsDuringDrag,
              let tileIndex = pinnedTileIDs.filter({ !hidden.contains($0) }).firstIndex(of: tileID) else {
            return
        }
        var gapIndex: Int?
        if case .slot(let slot) = draggedTileGap, slot.section == .pinned { gapIndex = slot.index }
        let gap = DragGap.slot(TileDropSlot(
            section: .pinned,
            index: TileDropSlot.index(beside: tileIndex, from: gapIndex)
        ))
        if draggedTileGap != gap { draggedTileGap = gap }
    }

    private func updateGap(for tile: Tile, at positionValue: CGFloat) {
        let isSaved = isPinnedReorderable(tileID: tile.id) || isTrailingReorderable(tileID: tile.id)
        let slot = landingSlot(
            at: positionValue,
            acceptsPinned: canDropInPinnedSection(tile),
            acceptsTrailing: canDropInTrailingSection(tile),
            hidden: collapsedTileIDs,
            isUnsavedApp: !isSaved
        )
        // A tile the dock keeps anyway stays in the last place it was shown in.
        let gap = slot.map(DragGap.slot) ?? (isSaved ? draggedTileGap ?? .home : .home)
        if draggedTileGap != gap { draggedTileGap = gap }
    }

    private func endDrag(for tile: Tile, value: DragGesture.Value) {
        let translationMagnitude = sqrt(value.translation.width * value.translation.width + value.translation.height * value.translation.height)
        Self.logger.info(
            "endDrag tile=\(tileLogDescription(tile), privacy: .public) translation=(\(value.translation.width, privacy: .public),\(value.translation.height, privacy: .public)) magnitude=\(translationMagnitude, privacy: .public) draggedTileID=\(self.draggedTileID ?? "nil", privacy: .public)"
        )
        guard draggedTileID == tile.id else {
            Self.logger.info(
                "Drag ended without active source tile=\(tileLogDescription(tile), privacy: .public)"
            )
            // The drag was cancelled before the button went up.
            TileDragSession.shared.clearSpentPress()
            return
        }
        // The drop does what the dock showed last. A removal also has to be
        // true of where the button went up: the pointer may have moved on.
        if pendingRemoval(of: tile) != nil {
            let releasePoint = canvasAnchor.screenPoint(
                value.location,
                canvasOrigin: layout.tileCanvasFrame.origin
            )
            updateDropTarget(for: tile, at: value.location, pointer: releasePoint ?? NSEvent.mouseLocation)
        }

        Self.logger.info(
            "Drag dropping tile=\(tileLogDescription(tile), privacy: .public) isOut=\(self.isDraggedTileOut, privacy: .public) gap=\(gapDescription, privacy: .public) folderTarget=\(draggedAppFolderTargetTileID ?? "nil", privacy: .public) trashTarget=\(draggedTrashTargetTileID ?? "nil", privacy: .public) selectionCount=\(draggedSelectionBundleIdentifiers.count, privacy: .public)"
        )

        // The tile the icon flies to. It fades where it was let go when the
        // tile left the dock.
        var landingTileID: String? = tile.id
        var joinedApps: [String] = []
        if let removal = pendingRemoval(of: tile) {
            landingTileID = nil
            remove(tile, by: removal)
        } else if let groupTargetTileID = draggedAppFolderTargetTileID,
                  draggedBundleIdentifier != nil {
            let apps = draggedSelectionBundleIdentifiers
            if store.groupApps(bundleIdentifiers: apps, intoTileID: groupTargetTileID) {
                landingTileID = folderTileID(holding: apps)
                joinedApps = apps
            }
        } else if !hasCollectedAdditionalAppsDuringDrag, case .slot(let slot) = draggedTileGap {
            // Apps picked up along the way are only for making a folder.
            landingTileID = move(tile, to: slot)
        }

        if let landingTileID, !joinedApps.isEmpty {
            finishDrag(joining: landingTileID, with: joinedApps, carrying: tile)
        } else {
            finishDrag(landingOn: landingTileID)
        }
    }

    private func folderTileID(holding apps: [String]) -> String? {
        store.tiles.first {
            guard case .appFolder(let folder) = $0.content else { return false }
            return Set(folder.bundleIdentifiers).isSuperset(of: apps)
        }?.id
    }

    /// Saves the tile in the place held open for it.
    /// - Returns: The ID of its tile there, which is a new one in another section.
    private func move(_ tile: Tile, to slot: TileDropSlot) -> String? {
        func reordered(_ ids: [String]) -> [String] {
            var result = ids.filter { $0 != tile.id }
            result.insert(tile.id, at: min(max(slot.index, 0), result.count))
            return result
        }

        let isPinned = isPinnedReorderable(tileID: tile.id)
        let isTrailing = isTrailingReorderable(tileID: tile.id)
        let previousIDs = Set(store.tiles.map(\.id))
        switch slot.section {
        case .pinned where isPinned:
            let ids = reordered(pinnedTileIDs)
            if ids != pinnedTileIDs { store.setPinnedTileOrder(ids: ids) }
            return tile.id
        case .trailing where isTrailing:
            let ids = reordered(trailingTileIDs)
            if ids != trailingTileIDs { store.setTrailingTileOrder(ids: ids) }
            return tile.id
        case .pinned:
            if isTrailing, let item = draggedTile.flatMap(store.makePinnedItem(from:)) {
                store.removeTrailingItem(tileID: tile.id)
                store.insertPinnedItem(item, at: slot.index)
            } else if let bundleIdentifier = draggedBundleIdentifier {
                guard store.pinApp(bundleIdentifier: bundleIdentifier, at: slot.index) else { return tile.id }
            } else {
                return tile.id
            }
        case .trailing:
            guard let item = draggedTile.flatMap(store.makeTrailingItem(from:)) else { return tile.id }
            store.removePinnedItem(tileID: tile.id)
            store.insertTrailingItem(item, at: slot.index)
        }
        let app = bundleIdentifier(for: tile)
        return store.tiles.first {
            !previousIDs.contains($0.id) && (app == nil || bundleIdentifier(for: $0) == app)
        }?.id
    }

    /// Every drag ends here, with or without a drop.
    private func finishDrag(landingOn tileID: String?) {
        let activity = draggedTileID.map { TileStatusStore.shared.activity(layout.sourceID(for: $0)) }
        clearDragState()
        TileDragSession.shared.end()

        guard let tileID else {
            DraggedTilePanel.shared.dismiss()
            activity?.isDragged = false
            return
        }
        landingTileID = tileID
        DraggedTilePanel.shared.land(at: { landing(onTileID: tileID) }) {
            if landingTileID == tileID { landingTileID = nil }
            activity?.isDragged = false
        }
    }

    /// Flies the icon into its place in the folder. One that has no place there
    /// fades in the middle of it.
    private func finishDrag(joining tileID: String, with apps: [String], carrying tile: Tile) {
        let activity = draggedTileID.map { TileStatusStore.shared.activity(layout.sourceID(for: $0)) }
        clearDragState()
        TileDragSession.shared.end()

        receivingFolder = (tileID, FolderJoin(phase: .receiving, apps: apps))
        let tileSize = effectiveTileSize
        let index = placeInFolder(ofTileID: tileID, for: tile)
        let iconExtent = folderMetrics(tileSize: tileSize).iconExtent(of: apps.first ?? "")
        let fadedScale = 0.2 * tileSize / max(draggedIconSize(of: tile).width, 1)
        let folderScale = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : FolderJoin.folderScale
        DraggedTilePanel.shared.land(
            at: {
                landing(onTileID: tileID).map { folder in
                    let grid = folderMetrics(tileSize: tileSize * folder.scale).grid
                    guard let offset = index.flatMap(grid.offset) else {
                        return .init(center: folder.center, scale: fadedScale * folder.scale)
                    }
                    return .init(
                        center: CGPoint(
                            x: folder.center.x + offset.width * folderScale,
                            y: folder.center.y - offset.height * folderScale
                        ),
                        scale: grid.iconExtent * folderScale / iconExtent
                    )
                }
            },
            fades: index == nil
        ) {
            if receivingFolder?.tileID == tileID { receivingFolder = nil }
            activity?.isDragged = false
        }
    }

    private func folderMetrics(tileSize: CGFloat) -> FolderTileMetrics {
        FolderTileMetrics(
            tileSize: tileSize,
            iconPadding: layout.scaled(preferences.effectiveTileIconPadding),
            clipShape: preferences.effectiveTileClipShape
        )
    }

    /// The place of the app in the grid on the folder's tile. Nil if the folder
    /// does not show it, or if what was carried is not the app's icon.
    private func placeInFolder(ofTileID tileID: String, for tile: Tile) -> Int? {
        guard case .app(let app) = tile.content, app.displayedWidget == nil,
              case .appFolder(let folder) = store.tiles.first(where: { $0.id == tileID })?.content,
              folder.displayMode == .grid,
              !store.isInlineAppFolderExpanded(folderID: folder.identifier),
              let index = folder.bundleIdentifiers.firstIndex(of: app.bundleIdentifier),
              index < FolderGrid.capacity else {
            return nil
        }
        return index
    }

    /// The session calls this when the drag has to stop without a drop.
    private func cancelDrag() {
        guard draggedTileID != nil else { return }
        Self.logger.info("Drag cancelled tileID=\(self.draggedTileID ?? "nil", privacy: .public)")
        finishDrag(landingOn: draggedTile?.id)
    }

    /// Moves the icon from the row to the panel that follows the pointer.
    private func liftIcon(of tile: Tile, from start: CGPoint) {
        let size = draggedIconSize(of: tile)
        let frame = tileFrames[tile.id] ?? CGRect(origin: start, size: .zero)
        liftedTileFrame = screenFrame(of: frame) ?? .null
        // A magnified tile is larger than the icon that leaves it, and the
        // pointer has to stay on the icon.
        draggedTileGrabOffset = CGVector(
            dx: min(max(frame.midX - start.x, -size.width / 2), size.width / 2),
            dy: min(max(start.y - frame.midY, -size.height / 2), size.height / 2)
        )
        let pointer = NSEvent.mouseLocation
        DraggedTilePanel.shared.show(
            draggedIcon(for: tile, size: size),
            size: size,
            center: CGPoint(x: pointer.x + draggedTileGrabOffset.dx, y: pointer.y + draggedTileGrabOffset.dy),
            grip: UnitPoint(
                x: 0.5 - draggedTileGrabOffset.dx / max(size.width, 1),
                y: 0.5 + draggedTileGrabOffset.dy / max(size.height, 1)
            ),
            above: layout.window
        )
    }

    private func draggedIconSize(of tile: Tile) -> CGSize {
        Self.size(
            for: tile,
            tileSize: effectiveTileSize,
            tileHeight: tileHeight,
            tileSpacing: effectiveTileSpacing,
            position: position,
            compactWidgets: layout.compactsWidgetsForOverflow
        )
    }

    private func screenFrame(of frame: CGRect) -> CGRect? {
        canvasAnchor.screenPoint(
            CGPoint(x: frame.minX, y: frame.maxY),
            canvasOrigin: layout.tileCanvasFrame.origin
        ).map { CGRect(origin: $0, size: frame.size) }
    }

    private func landing(onTileID tileID: String) -> DraggedTilePanel.Landing? {
        guard let tile = store.tiles.first(where: { $0.id == tileID }),
              let frame = layout.tileFrames[tileID].flatMap(screenFrame(of:)) else {
            return nil
        }
        let size = draggedIconSize(of: tile)
        let magnification = position.isVertical ? frame.height / max(size.height, 1) : frame.width / max(size.width, 1)
        // A tile that is still opening is narrower, and its icon is not.
        return .init(center: CGPoint(x: frame.midX, y: frame.midY), scale: max(1, magnification))
    }

    private func updateDraggedOut(_ tile: Tile, pointer: CGPoint) {
        guard let window = layout.window, let dock = window.chromeScreenFrame() else { return }
        let isOut = TileDragOut.isOut(
            pointer: pointer,
            dock: dock,
            lifted: liftedTileFrame,
            edge: position,
            screen: DocaPreferences.shared.isFloating ? nil : window.screen?.frame,
            tileSize: effectiveTileSize,
            wasOut: isDraggedTileOut
        )
        let removal = isOut ? removal(of: tile) : nil
        guard isOut != isDraggedTileOut || removal != draggedTileRemoval else { return }
        isDraggedTileOut = isOut
        draggedTileRemoval = removal
        guard isOut else { return }
        draggedPickupCandidateTileID = nil
        waitForFolder(with: nil)
        draggedTrashTargetTileID = nil
        draggedTileGap = removal == nil ? .home : nil
    }

    /// What letting go now would do to the tile, if that takes it out.
    private func pendingRemoval(of tile: Tile) -> TileDragRemoval? {
        draggedTrashTargetTileID == nil ? draggedTileRemoval : removal(of: tile)
    }

    private func removal(of tile: Tile) -> TileDragRemoval? {
        // Apps picked up along the way are only for making a folder.
        guard !hasCollectedAdditionalAppsDuringDrag else { return nil }
        var isRunning = false
        let item: TileDragRemoval.Item
        switch tile.content {
        case .app(let app):
            item = app.bundleIdentifier == "com.apple.finder" ? .finder : .app
            isRunning = WorkspaceService.shared.isRunning(bundleIdentifier: app.bundleIdentifier)
        case .appFolder:
            item = .appFolder
        case .trash:
            item = .trash
        case .minimizedWindow:
            item = .minimizedWindow
        case .folder, .launchpad, .startMenu, .widget, .smartStack, .spacer, .flexibleSpacer, .divider:
            item = .other
        }
        return TileDragRemoval.removal(
            of: item,
            isSaved: isPinnedReorderable(tileID: tile.id) || isTrailingReorderable(tileID: tile.id),
            isRunning: isRunning
        )
    }

    private func remove(_ tile: Tile, by removal: TileDragRemoval) {
        switch removal {
        case .unpin:
            if isPinnedReorderable(tileID: tile.id) {
                store.removePinnedItem(tileID: tile.id)
            } else if isTrailingReorderable(tileID: tile.id) {
                store.removeTrailingItem(tileID: tile.id)
            }
        case .forgetRecentApp:
            if let bundleIdentifier = bundleIdentifier(for: tile) {
                store.removeRecentApp(bundleIdentifier: bundleIdentifier)
            }
        }
    }

    private func draggedTileLabel(for tile: Tile) -> String? {
        if pendingRemoval(of: tile) != nil { return String(localized: "Remove") }
        if let target = draggedAppFolderTargetTileID.flatMap({ id in pinnedTiles.first { $0.id == id } }) {
            guard case .appFolder(let folder) = target.content else { return String(localized: "New Folder") }
            return String(localized: "Add to “\(folder.displayName)”")
        }
        switch tile.content {
        case .spacer, .flexibleSpacer, .divider:
            return nil
        default:
            return TileRemoval.name(of: tile)
        }
    }

    /// Nil for a folder that is drawn as the one app it has left to show.
    /// Taking that app out would break up a folder the person does not see.
    private var draggedBundleIdentifier: String? {
        guard let draggedTile, case .app(let app) = draggedTile.content,
              !store.isAppFolder(tileID: draggedTile.id) else {
            return nil
        }
        return app.bundleIdentifier
    }

    private func handleDragKeyDown(_ event: NSEvent) -> Bool {
        // Only when this app is the active one. See `TileDragSession` for the
        // other apps.
        if event.keyCode == 53, draggedTileID != nil {
            TileDragSession.shared.cancel()
            return true
        }

        guard event.type == .keyDown,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
              event.charactersIgnoringModifiers == " " else {
            return false
        }

        return grabPickupCandidateDuringActiveDrag()
    }

    private func grabPickupCandidateDuringActiveDrag() -> Bool {
        guard isCollectingAdditionalAppsDuringDrag,
              let pickupCandidateTileID = draggedPickupCandidateTileID,
              let bundleIdentifier = bundleIdentifier(forTileID: pickupCandidateTileID),
              !draggedSelectionTileIDs.contains(pickupCandidateTileID),
              !draggedSelectionBundleIdentifiers.contains(bundleIdentifier) else {
            return false
        }

        draggedAdditionalTileIDs.append(pickupCandidateTileID)
        draggedPickupCandidateTileID = nil
        waitForFolder(with: nil)
        draggedTrashTargetTileID = nil
        draggedTileGap = .home
        if let draggedTile {
            DraggedTilePanel.shared.setIcon(draggedIcon(for: draggedTile, size: draggedIconSize(of: draggedTile)))
        }
        return true
    }

    /// Where a tile held at this point along the dock would land.
    /// - Parameters:
    ///   - hidden: Tiles that take no room, or will take none once it lands.
    ///   - isUnsavedApp: A running app this dock does not keep. It is pinned only
    ///     once it reaches the pinned ones, or moving it a little inside its own
    ///     section would pin it.
    private func landingSlot(
        at positionValue: CGFloat,
        acceptsPinned: Bool,
        acceptsTrailing: Bool,
        hidden: Set<String>,
        isUnsavedApp: Bool = false
    ) -> TileDropSlot? {
        func span(_ tileID: String) -> ClosedRange<CGFloat>? {
            tileFrames[tileID].map { frame in
                let start = projected(point: frame.origin)
                return start...(start + projected(size: frame.size))
            }
        }
        func spans(_ tiles: [Tile]) -> [ClosedRange<CGFloat>?] {
            tiles.filter { !hidden.contains($0.id) }.map { span($0.id) }
        }
        let all = tileFrames.keys.compactMap(span)
        guard let start = all.map(\.lowerBound).min(), let end = all.map(\.upperBound).max() else { return nil }

        let trailing = spans(trailingTiles)
        let sectionEnd = span("divider:trailing").map { ($0.lowerBound + $0.upperBound) / 2 }
            ?? trailing.first.flatMap { $0?.lowerBound }
            ?? .infinity
        var pinnedLimit = sectionEnd
        if isUnsavedApp {
            if let divider = span("divider:running") {
                pinnedLimit = divider.upperBound
            } else {
                // The open place counts as pinned too, or it would close again
                // as soon as the pointer is over it.
                let pinnedEnd = spans(withDropGap(pinnedTiles, in: .pinned)).compactMap { $0?.upperBound }.max()
                    ?? span("pinned:com.apple.finder")?.upperBound
                    ?? start
                let ownPlace = draggedTileID.flatMap(span)?.lowerBound ?? .infinity
                pinnedLimit = min(pinnedEnd + effectiveTileSize / 2, ownPlace)
            }
        }
        return TileDropSlot.landing(
            at: positionValue,
            in: TileDropSlot.Row(
                pinned: spans(pinnedTiles),
                trailing: trailing,
                pinnedLimit: pinnedLimit,
                trailingStart: sectionEnd,
                reach: (start - effectiveTileSize)...(end + effectiveTileSize)
            ),
            acceptsPinned: acceptsPinned,
            acceptsTrailing: acceptsTrailing
        )
    }

    private func updateExternalDragDestinationIndex(at location: CGPoint?) {
        guard let location, let kind = dockDrag.kind else {
            dockDrag.destinationIndex = nil
            dockDrag.destinationSection = nil
            dockDrag.documentTargetTileID = nil
            return
        }
        let positionValue = projected(point: location)
        switch kind {
        case .document:
            // Documents can target an app tile (open-with) or the Trash tile
            // (move to trash). Without the trash fallback the drop lands with
            // no target and performDragOperation silently rejects it.
            let targetID = documentDropTargetTileID(at: location)
                ?? trashDropTargetTileID(at: location, sourceTileID: "")
            if dockDrag.documentTargetTileID != targetID { dockDrag.documentTargetTileID = targetID }
            if dockDrag.destinationIndex != nil { dockDrag.destinationIndex = nil }
            if dockDrag.destinationSection != nil { dockDrag.destinationSection = nil }
            dockDrag.updateSpringLoadCandidate(springLoadCandidateTileID(at: location))
            return
        case .app(_, let app):
            setExternalDestination(landingSlot(
                at: positionValue,
                // Finder always has its own tile and cannot be pinned.
                acceptsPinned: app.bundleIdentifier != "com.apple.finder",
                acceptsTrailing: false,
                hidden: tileIDs(ofApp: app.bundleIdentifier)
            ))
        case .folder(let folderURL, _):
            // Hovering over an app tile → open-with target (any app, like document drops).
            if let targetID = documentDropTargetTileID(at: location) {
                if dockDrag.documentTargetTileID != targetID { dockDrag.documentTargetTileID = targetID }
                if dockDrag.destinationIndex != nil { dockDrag.destinationIndex = nil }
                if dockDrag.destinationSection != nil { dockDrag.destinationSection = nil }
                dockDrag.updateSpringLoadCandidate(springLoadCandidateTileID(at: location))
                return
            }
            if dockDrag.documentTargetTileID != nil { dockDrag.documentTargetTileID = nil }
            dockDrag.updateSpringLoadCandidate(springLoadCandidateTileID(at: location))
            let moved = tileIDs(ofFolder: folderURL)
            let others = trailingTiles.filter { !moved.contains($0.id) }
            let trashIndex = others.firstIndex { $0.content == .trash } ?? others.count
            setExternalDestination(landingSlot(
                at: positionValue,
                acceptsPinned: false,
                acceptsTrailing: true,
                hidden: moved
            ).map { TileDropSlot(section: $0.section, index: min($0.index, trashIndex)) })
        }
    }

    private func setExternalDestination(_ slot: TileDropSlot?) {
        let section = slot.map { $0.section == .pinned ? DockDragService.Section.pinned : .trailing }
        if dockDrag.destinationIndex != slot?.index { dockDrag.destinationIndex = slot?.index }
        if dockDrag.destinationSection != section { dockDrag.destinationSection = section }
    }

    private func updatePaletteDropDestinationFromCursor(at location: CGPoint?) {
        guard let location, let paletteDrag = editMode.paletteDrag else {
            return
        }
        let destination = landingSlot(
            at: projected(point: location),
            acceptsPinned: Self.makePinnedItem(from: paletteDrag) != nil,
            acceptsTrailing: Self.makeTrailingItem(from: paletteDrag) != nil,
            hidden: []
        ).map {
            DockEditDropDestination(section: $0.section == .pinned ? .pinned : .trailing, index: $0.index)
        }
        if editMode.paletteDropDestination != destination { editMode.paletteDropDestination = destination }
    }

    private func documentDropTargetTileID(at location: CGPoint) -> String? {
        guard !editMode.isActive else { return nil }
        for tile in displayTiles.reversed() where !tile.isDropGap {
            guard let frame = tileFrames[tile.id], frame.contains(location) else { continue }
            guard case .app(let app) = tile.content,
                  app.displayedWidget == nil,
                  !app.bundleIdentifier.isEmpty else {
                return nil
            }
            return tile.id
        }
        return nil
    }

    /// Tile id under the cursor that should spring-open during a drag.
    /// Grid-mode app folders and grid-mode regular folders qualify; list/
    /// inline presentations can't host drop targets per item.
    private func springLoadCandidateTileID(at location: CGPoint) -> String? {
        guard !editMode.isActive else { return nil }
        for tile in displayTiles.reversed() where !tile.isDropGap {
            guard let frame = tileFrames[tile.id], frame.contains(location) else { continue }
            switch tile.content {
            case .appFolder(let folder)
                where folder.contentViewMode == .grid && !folder.apps.isEmpty:
                return tile.id
            case .folder(let folder)
                where folder.displayMode == .folder && folder.contentViewMode == .grid:
                return tile.id
            default:
                return nil
            }
        }
        return nil
    }

    private func clearDragState() {
        if draggedTileID != nil {
            Self.logger.debug(
                "Clearing drag state tileID=\(draggedTileID ?? "nil", privacy: .public) gap=\(gapDescription, privacy: .public)"
            )
        }
        draggedTileID = nil
        draggedTileGrabOffset = .zero
        liftedTileFrame = .null
        isDraggedTileOut = false
        draggedTileRemoval = nil
        draggedTileGap = nil
        waitForFolder(with: nil)
        draggedTrashTargetTileID = nil
        draggedAdditionalTileIDs = []
        draggedPickupCandidateTileID = nil
    }

    private func bundleIdentifier(for tile: Tile) -> String? {
        guard case .app(let app) = tile.content else {
            return nil
        }
        return app.bundleIdentifier.isEmpty ? nil : app.bundleIdentifier
    }

    private var gapDescription: String {
        switch draggedTileGap {
        case .home: "home"
        case .slot(let slot): "\(slot.section.rawValue):\(slot.index)"
        case nil: "none"
        }
    }

    private func tileLogDescription(_ tile: Tile) -> String {
        "\(tile.id):\(tileKindDescription(tile))"
    }

    private func tileKindDescription(_ tile: Tile) -> String {
        switch tile.content {
        case .app(let app):
            return "app(\(app.bundleIdentifier))"
        case .appFolder(let folder):
            return "appFolder(\(folder.identifier))"
        case .folder(let folder):
            return "folder(\(folder.url.lastPathComponent))"
        case .widget(let widget):
            return "widget(\(widget.kind.rawValue))"
        case .smartStack:
            return "smartStack"
        case .spacer:
            return "spacer"
        case .flexibleSpacer:
            return "flexibleSpacer"
        case .divider:
            return "divider"
        case .launchpad:
            return "launchpad"
        case .startMenu:
            return "startMenu"
        case .trash:
            return "trash"
        case .minimizedWindow(let window):
            return "minimizedWindow(\(window.windowIdentifier))"
        }
    }

    private func bundleIdentifier(forTileID tileID: String) -> String? {
        guard let tile = store.tiles.first(where: { $0.id == tileID }) else {
            return nil
        }

        return bundleIdentifier(for: tile)
    }

    private func appFolderDropTargetTileID(
        at location: CGPoint,
        selectedTileIDs: Set<String>,
        selectedBundleIdentifiers: [String]
    ) -> String? {
        let selectedBundleIdentifierSet = Set(selectedBundleIdentifiers)

        for tile in pinnedTiles where !selectedTileIDs.contains(tile.id) {
            switch tile.content {
            case .app(let app):
                guard !selectedBundleIdentifierSet.contains(app.bundleIdentifier) else {
                    continue
                }
            case .minimizedWindow:
                continue
            case .appFolder(let folder):
                guard folder.bundleIdentifiers.allSatisfy({ !selectedBundleIdentifierSet.contains($0) }) else {
                    continue
                }
            case .launchpad, .startMenu, .widget, .smartStack, .folder, .spacer, .flexibleSpacer, .divider, .trash:
                continue
            }

            guard let frame = tileFrames[tile.id] else {
                continue
            }

            if folderTargetFrame(frame, isOffered: tile.id == draggedAppFolderTargetTileID).contains(location) {
                return tile.id
            }
        }

        return nil
    }

    private func trashDropTargetTileID(at location: CGPoint, sourceTileID: String) -> String? {
        for tile in trailingTiles where tile.id != sourceTileID {
            guard case .trash = tile.content,
                  let frame = tileFrames[tile.id],
                  frame.contains(location) else {
                continue
            }
            return tile.id
        }
        return nil
    }

    private func dragPickupCandidateTileID(at location: CGPoint) -> String? {
        guard isCollectingAdditionalAppsDuringDrag else {
            return nil
        }

        let selectedBundleIdentifiers = Set(draggedSelectionBundleIdentifiers)

        for tile in displayTiles.reversed() {
            guard !draggedSelectionTileIDs.contains(tile.id),
                  !store.isAppFolder(tileID: tile.id),
                  let bundleIdentifier = bundleIdentifier(for: tile),
                  !selectedBundleIdentifiers.contains(bundleIdentifier),
                  let frame = tileFrames[tile.id] else {
                continue
            }

            if folderTargetFrame(frame, isOffered: false).contains(location) {
                return tile.id
            }
        }

        return nil
    }

    private func groupedOpenedAppFolderID(for tileID: String) -> String? {
        guard tileID.hasPrefix("folder-running:") else {
            return nil
        }

        let suffix = tileID.dropFirst("folder-running:".count)
        guard let separatorIndex = suffix.lastIndex(of: ":") else {
            return nil
        }

        return String(suffix[..<separatorIndex])
    }

    private func projected(size: CGSize) -> CGFloat {
        position.isVertical ? size.height : size.width
    }

    private func projected(point: CGPoint) -> CGFloat {
        position.isVertical ? point.y : point.x
    }

    static func size(
        for tile: Tile,
        tileSize: CGFloat,
        tileHeight: CGFloat,
        tileSpacing: CGFloat = 0,
        position: ResolvedDockWindowPosition,
        compactWidgets: Bool = false
    ) -> CGSize {
        let dividerExtent = tileSize * 0.5

        return switch (position.isVertical, tile.content) {
        case (false, .divider):
            CGSize(width: dividerExtent, height: tileHeight)
        case (false, .app(let app)) where app.displayedWidget != nil:
            CGSize(
                width: spanExtent(
                    for: effectiveWidgetSpan(app.displayedWidget?.span ?? .one, tileSize: tileSize, isVertical: false, compactWidgets: compactWidgets),
                    baseTileSize: tileSize,
                    tileSpacing: tileSpacing
                ),
                height: tileHeight
            )
        case (false, .widget(let widget)):
            CGSize(width: spanExtent(for: effectiveWidgetSpan(widget.span, tileSize: tileSize, isVertical: false, compactWidgets: compactWidgets), baseTileSize: tileSize, tileSpacing: tileSpacing), height: tileHeight)
        case (false, .smartStack(let stack)):
            CGSize(width: spanExtent(for: effectiveWidgetSpan(stack.span, tileSize: tileSize, isVertical: false, compactWidgets: compactWidgets), baseTileSize: tileSize, tileSpacing: tileSpacing), height: tileHeight)
        case (false, _):
            CGSize(width: tileSize, height: tileHeight)
        case (true, .divider):
            CGSize(width: tileHeight, height: dividerExtent)
        case (true, .app(let app)) where app.displayedWidget != nil:
            CGSize(
                width: tileHeight,
                height: spanExtent(
                    for: effectiveWidgetSpan(app.displayedWidget?.span ?? .one, tileSize: tileSize, isVertical: true, compactWidgets: compactWidgets),
                    baseTileSize: tileSize,
                    tileSpacing: tileSpacing
                )
            )
        case (true, .widget(let widget)):
            CGSize(width: tileHeight, height: spanExtent(for: effectiveWidgetSpan(widget.span, tileSize: tileSize, isVertical: true, compactWidgets: compactWidgets), baseTileSize: tileSize, tileSpacing: tileSpacing))
        case (true, .smartStack(let stack)):
            CGSize(width: tileHeight, height: spanExtent(for: effectiveWidgetSpan(stack.span, tileSize: tileSize, isVertical: true, compactWidgets: compactWidgets), baseTileSize: tileSize, tileSpacing: tileSpacing))
        case (true, _):
            CGSize(width: tileHeight, height: tileSize)
        }
    }

    private static func effectiveWidgetSpan(_ span: TileSpan, tileSize: CGFloat, isVertical: Bool, compactWidgets: Bool) -> TileSpan {
        if compactWidgets || isVertical {
            return .one
        }

        return span
    }

    private static func spanExtent(for span: TileSpan, baseTileSize: CGFloat, tileSpacing: CGFloat) -> CGFloat {
        let spanCount = CGFloat(span.rawValue)
        return baseTileSize * spanCount + tileSpacing * max(0, spanCount - 1)
    }

    /// Total content size for the given tile list, including inter-tile spacing
    /// and outer stack padding. Used by MainWindow to size itself to fit.
    static func contentSize(
        tiles: [Tile],
        tileSize: CGFloat,
        tileHeight: CGFloat,
        tileSpacing: CGFloat,
        position: ResolvedDockWindowPosition,
        compactWidgets: Bool = false,
        edgePadding: CGFloat = Self.edgePadding
    ) -> CGSize {
        let sizes = tiles.map {
            size(for: $0, tileSize: tileSize, tileHeight: tileHeight, tileSpacing: tileSpacing, position: position, compactWidgets: compactWidgets)
        }
        let spacings = max(0, CGFloat(tiles.count) - 1) * tileSpacing

        if position.isVertical {
            let height = sizes.reduce(CGFloat(0)) { $0 + $1.height } + spacings + edgePadding * 2
            let width = sizes.map(\.width).max() ?? tileSize
            return CGSize(width: width, height: height)
        }

        let width = sizes.reduce(CGFloat(0)) { $0 + $1.width } + spacings + edgePadding * 2
        let height = sizes.map(\.height).max() ?? tileHeight
        return CGSize(width: width, height: height)
    }

    /// Whether an app dropped from outside only moves the tile it already has.
    /// One that is in a folder gets a tile of its own.
    private static func movesTile(ofApp bundleIdentifier: String, in tiles: [Tile]) -> Bool {
        var hasTile = false
        for tile in tiles {
            switch tile.content {
            case .app(let app) where app.bundleIdentifier == bundleIdentifier: hasTile = true
            case .appFolder(let folder) where folder.apps.contains(where: { $0.bundleIdentifier == bundleIdentifier }):
                return false
            default: break
            }
        }
        return hasTile
    }

    static func previewedTiles(
        from tiles: [Tile],
        paletteDrag: DockEditPaletteDrag?,
        paletteDropDestination: DockEditDropDestination?,
        externalAppDropPreview: AppTile? = nil,
        externalFolderDropPreview: FolderTile? = nil
    ) -> [Tile] {
        var previewTiles = tiles

        if let externalAppDropPreview, !movesTile(ofApp: externalAppDropPreview.bundleIdentifier, in: tiles) {
            let insertionIndex = previewTiles.firstIndex(where: { $0.id == "divider:trailing" }) ?? previewTiles.count
            previewTiles.insert(
                Tile(id: "drop-preview", content: .app(externalAppDropPreview)),
                at: insertionIndex
            )
        }

        // A folder that is already in the dock moves, and needs no more room.
        if let externalFolderDropPreview,
           TileStore.shared.trailingFolderTileID(for: externalFolderDropPreview.url) == nil {
            let dividerIndex = previewTiles.firstIndex(where: { $0.id == "divider:trailing" }) ?? previewTiles.count
            previewTiles.insert(
                Tile(id: "drop-preview", content: .folder(externalFolderDropPreview)),
                at: min(dividerIndex + 1, previewTiles.count)
            )
        }

        guard let paletteDrag,
              let paletteDropDestination,
              let previewTile = palettePreviewTile(for: paletteDrag) else {
            return previewTiles
        }

        switch paletteDropDestination.section {
        case .pinned:
            let insertionIndex = previewTiles.firstIndex(where: { $0.id == "divider:trailing" }) ?? previewTiles.count
            previewTiles.insert(previewTile, at: insertionIndex)
        case .trailing:
            let insertionIndex = min(
                max(0, (previewTiles.firstIndex(where: { $0.id == "divider:trailing" }) ?? (previewTiles.count - 1)) + 1),
                previewTiles.count
            )
            previewTiles.insert(previewTile, at: insertionIndex)
        }

        return previewTiles
    }

    private static func palettePreviewTile(for paletteDrag: DockEditPaletteDrag) -> Tile? {
        switch paletteDrag.item {
        case .launchpad:
            return Tile(
                id: "editor-preview:launchpad",
                content: .launchpad(LaunchpadTile(identifier: "editor-preview:launchpad"))
            )
        case .startMenu:
            return Tile(
                id: "editor-preview:start-menu",
                content: .startMenu(StartMenuTile(identifier: "editor-preview:start-menu"))
            )
        case .spacer:
            return Tile(id: "editor-preview:spacer", content: .spacer)
        case .flexibleSpacer:
            // Render the in-dock drop preview as a fixed-size spacer so the
            // user has a tile-sized target to land on; the dropped tile is
            // still persisted as `.flexibleSpacer` via the palette item
            // factory and stretches once committed.
            return Tile(id: "editor-preview:flexible-spacer", content: .spacer)
        case .divider:
            return Tile(id: "editor-preview:divider", content: .divider)
        case .widget(let ownerBundleIdentifier, let kind):
            return Tile(
                id: "editor-preview:widget",
                content: .widget(WidgetTile(
                    identifier: "editor-preview:widget",
                    title: kind.title,
                    kind: kind,
                    ownerBundleIdentifier: ownerBundleIdentifier,
                    span: resolvedPaletteWidgetSpan(
                        ownerBundleIdentifier: ownerBundleIdentifier,
                        kind: kind,
                        requestedSpan: paletteDrag.widgetSpan
                    )
                ))
            )
        case .smartStack:
            return Tile(
                id: "editor-preview:smart-stack",
                content: .smartStack(SmartStackTile(
                    identifier: "editor-preview:smart-stack",
                    title: "Smart Stack",
                    widgets: WidgetCatalog.smartStackRegistrations.map { $0.makeTile() },
                    span: .three
                ))
            )
        }
    }

    private static func resolvedPaletteWidgetSpan(
        ownerBundleIdentifier: String,
        kind: WidgetKind,
        requestedSpan: TileSpan?
    ) -> TileSpan {
        let supportedSpans = kind.supportedSpans
        if let requestedSpan, supportedSpans.contains(requestedSpan) {
            return requestedSpan
        }

        if let catalogSpan = WidgetCatalog.staticRegistrations.first(where: {
            $0.ownerBundleIdentifier == ownerBundleIdentifier && $0.kind == kind
        })?.defaultSpan,
           supportedSpans.contains(catalogSpan) {
            return catalogSpan
        }

        return supportedSpans.last ?? .one
    }
}

private struct TileLayoutSection: Identifiable {
    let index: Int
    let id: String
    let tiles: [Tile]
}

private enum TileLayoutComponent: Identifiable {
    case section(TileLayoutSection)
    case divider(Tile)

    var id: String {
        switch self {
        case .section(let section):
            "section:\(section.id)"
        case .divider(let tile):
            tile.id
        }
    }

    var index: Int? {
        switch self {
        case .section(let section):
            return section.index
        default:
            return nil
        }
    }
}

private struct ScrollableSectionLayout {
    let index: Int
    let id: String
    let axisLength: CGFloat
}

/// Held for the length of a drag. A section that starts or stops scrolling
/// builds its tiles again, and the gesture of the dragged one would end with
/// its view.
private final class ScrollDecision {
    var layout: ScrollableSectionLayout?
}

private struct TileFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct TileDragKeyMonitor: NSViewRepresentable {
    let keyDownHandler: (NSEvent) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(keyDownHandler: keyDownHandler)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.start()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.keyDownHandler = keyDownHandler
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        var keyDownHandler: (NSEvent) -> Bool
        private var eventMonitor: Any?

        init(keyDownHandler: @escaping (NSEvent) -> Bool) {
            self.keyDownHandler = keyDownHandler
        }

        func start() {
            guard eventMonitor == nil else { return }
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.keyDownHandler(event) ? nil : event
            }
        }

        func stop() {
            guard let eventMonitor else { return }
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }

        deinit {
            stop()
        }
    }
}

/// Resting tile metrics, used to turn a magnified icon side into a frame.
private struct TileSizing: Equatable {
    let restIconSize: CGFloat
    let restTileHeight: CGFloat
    let spacing: CGFloat
    let position: ResolvedDockWindowPosition
    let compactWidgets: Bool
    /// Whether the dock spans its edge, with room left over for a flexible
    /// spacer.
    let fillsAxis: Bool

    /// Padding stays constant while the icon grows, matching Apple's Dock
    /// where the icon scales but the tile chrome around it stays thin.
    func frame(for tile: Tile, iconSize: CGFloat) -> CGSize {
        let isMagnified = iconSize > restIconSize
        return TileContainerView.size(
            for: tile,
            tileSize: isMagnified ? iconSize : restIconSize,
            tileHeight: isMagnified ? iconSize + (restTileHeight - restIconSize) : restTileHeight,
            tileSpacing: spacing,
            position: position,
            compactWidgets: compactWidgets
        )
    }
}

/// One tile at its current magnified size, and as much of it as is there while
/// it opens or closes. Reads only its own `TileMagnificationSlot` and
/// `TilePresenceSlot`, so a pointer move re-renders just the tiles whose size
/// changed instead of the whole dock.
private struct MagnifiedTileSlot: View {
    let tile: Tile
    let isDocumentDropTarget: Bool
    let folderJoin: FolderJoin?
    let isTrashDropTarget: Bool
    let sizing: TileSizing
    let magnification: TileMagnificationSlot
    let presence: TilePresenceSlot
    let revision: Int

    var body: some View {
        let iconSize = magnification.iconSize ?? sizing.restIconSize
        let size = sizing.frame(for: tile, iconSize: iconSize)
        let presence = presence.value
        // A flexible spacer's main-axis size is unbounded so the surrounding
        // HStack/VStack distributes leftover chrome space to it.
        let isFlexible = tile.content == .flexibleSpacer && sizing.fillsAxis && presence >= 1
        let isHorizontal = !sizing.position.isVertical
        TileView(
            tile: tile,
            isDragging: tile.isDropGap,
            isDocumentDropTarget: isDocumentDropTarget,
            folderJoin: folderJoin,
            isTrashDropTarget: isTrashDropTarget,
            renderedTileSize: iconSize
        )
            .frame(
                minWidth: isFlexible && isHorizontal ? size.width : nil,
                maxWidth: isFlexible && isHorizontal ? .infinity : nil,
                minHeight: isFlexible && !isHorizontal ? size.height : nil,
                maxHeight: isFlexible && !isHorizontal ? .infinity : nil
            )
            .frame(
                width: isFlexible && isHorizontal ? nil : size.width,
                height: isFlexible && !isHorizontal ? nil : size.height
            )
            // Never quite zero: nothing can be drawn at that scale.
            .scaleEffect(max(presence, 0.01))
            .opacity(presence)
            .frame(
                width: isFlexible || !isHorizontal ? nil : size.width * presence,
                height: isFlexible || isHorizontal ? nil : size.height * presence
            )
    }
}

/// The space after a tile, which opens and closes with it.
private struct TileSpacing: ViewModifier {
    let spacing: CGFloat
    let isVertical: Bool
    let presence: TilePresenceSlot
    let revision: Int

    func body(content: Content) -> some View {
        content.padding(isVertical ? .bottom : .trailing, spacing * presence.value)
    }
}

/// Shifts the tile stack so the icon under the cursor stays put as its
/// neighbors grow. Reading the offset here, not in the canvas, keeps a
/// pointer move from rebuilding the tiles.
private struct MagnificationAnchorOffset: ViewModifier {
    let isVertical: Bool
    let state: TileMagnificationState

    func body(content: Content) -> some View {
        content.offset(
            x: isVertical ? 0 : state.anchorOffset,
            y: isVertical ? state.anchorOffset : 0
        )
    }
}
