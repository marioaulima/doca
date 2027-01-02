//
//  DockLayoutService.swift
//  Docky
//

import Combine
import CoreGraphics
import Foundation
import Observation
import QuartzCore
import SwiftUI

enum DockDividerPositionClass {
    case left
    case center
    case right
}

/// Layout of one dock: its edge, sizes and live magnification. The primary
/// dock uses `shared`; with a dock on every display each of the others has its
/// own, which its views read from the environment (`\.dockLayout`).
@Observable
final class DockLayoutService {
    static let shared = DockLayoutService()

    /// The dock this layout belongs to.
    @ObservationIgnored weak var window: MainWindow? {
        didSet { tileMotion.window = window }
    }
    /// Tells this dock's tiles apart from the same tiles on other docks.
    @ObservationIgnored private let sourcePrefix: String

    @ObservationIgnored let magnification = DockMagnificationService()
    @ObservationIgnored let chromeMetrics = DockChromeMetricsService()
    @ObservationIgnored let tileMagnification: TileMagnificationState
    @ObservationIgnored let tileMotion = TileMotionState()

    private(set) var contentScale: CGFloat = 1
    @ObservationIgnored private var scaleGlide: (from: CGFloat, to: CGFloat, start: TimeInterval)?
    @ObservationIgnored private var scaledTileCount: Int?
    @ObservationIgnored private var drawnRow: CGRect?
    private(set) var compactsWidgetsForOverflow = false
    private(set) var chromeSize: CGSize = .zero
    private(set) var tileCanvasFrame: CGRect = .zero
    /// Extra window room before and after the dock along its axis, so
    /// magnified icons on a dock that fills its edge can spill out to the
    /// screen edge instead of being cut off by the window. The dock view
    /// pads itself by these amounts to stay at its resting position.
    private(set) var alongAxisLeadingInset: CGFloat = 0
    private(set) var alongAxisTrailingInset: CGFloat = 0
    /// Space between the dock and the sides of its window. On the side of its
    /// edge it goes on to the edge of the display.
    private(set) var windowInsets = EdgeInsets()

    /// The edge this dock hangs from. Magnified icons, popovers and tooltips
    /// open away from it. On a floating dock this is the nearest edge, not the
    /// one chosen in Settings.
    private(set) var position: ResolvedDockWindowPosition
    /// Where the tiles sit along the dock's axis. `.center` while the dock
    /// fills its edge, when there is nothing left to align.
    private(set) var alignment: DockAlignment = .center
    private(set) var magnificationGrowth: MagnificationGrowth = .centered

    /// Tile frames in the dock view's coordinates, for AppKit-side hit tests.
    /// Not observed: the tile canvas writes it after every layout.
    @ObservationIgnored var tileFrames: [String: CGRect] = [:] {
        didSet { window?.tilesDidMove() }
    }
    /// For a tile in a section that scrolls, the part of the dock that shows
    /// the section. The tiles out of view are still laid out past it.
    @ObservationIgnored var scrollViewports: [String: CGRect] = [:]
    /// The tile under the pointer. A subject and not observed, so that it
    /// redraws only the tile the pointer left and the one it entered.
    @ObservationIgnored let hoveredTileID = CurrentValueSubject<String?, Never>(nil)
    /// Dividers and spacers. Outside edit mode they do nothing when clicked,
    /// so a floating dock can be dragged by them.
    @ObservationIgnored var structuralTileIDs: Set<String> = []

    /// - Parameter mirroredDisplay: The display of an additional dock. Nil for
    ///   the primary one.
    init(mirroredDisplay: String? = nil) {
        sourcePrefix = mirroredDisplay.map { $0 + "|" } ?? ""
        tileMagnification = TileMagnificationState(pointer: magnification, motion: tileMotion)
        position = DockyPreferences.shared.windowPosition
            .resolved(systemOrientation: DockSettingsService.shared.orientation)
        tileMotion.onFrame = { [weak self] now in
            self?.stepScale(at: now)
            self?.tileMagnification.resolve()
        }
    }

    /// Identifies a tile as the source of a preview, a panel or a press.
    func sourceID(for tileID: String) -> String {
        sourcePrefix + tileID
    }

    /// The values the dock's window lays itself out with, read without
    /// observing them. The window writes them too, inside its own observation
    /// of the settings, and observing them there would lay it out twice.
    var snapshot: (position: DockEdge, alignment: DockAlignment, chromeSize: CGSize) {
        (_position, _alignment, _chromeSize)
    }

    /// The tiles that can be pointed at.
    var tileRow: DockTileRow {
        let visible = tileFrames.compactMap { id, frame in
            tileMotion.isLeaving(id) ? nil : (id, scrollViewports[id].map(frame.intersection) ?? frame)
        }
        return DockTileRow(edge: _position, tiles: Dictionary(uniqueKeysWithValues: visible))
    }

    /// Space between the dock and the side of the window at its edge.
    var edgeInset: CGFloat {
        switch position {
        case .top: windowInsets.top
        case .bottom: windowInsets.bottom
        case .left: windowInsets.leading
        case .right: windowInsets.trailing
        }
    }

    func setArrangement(
        position: ResolvedDockWindowPosition,
        alignment: DockAlignment,
        magnificationGrowth: MagnificationGrowth
    ) {
        if _position != position { self.position = position }
        if _alignment != alignment { self.alignment = alignment }
        if _magnificationGrowth != magnificationGrowth { self.magnificationGrowth = magnificationGrowth }
    }

    func setAlongAxisInsets(leading: CGFloat, trailing: CGFloat) {
        if abs(_alongAxisLeadingInset - leading) > 0.0001 {
            alongAxisLeadingInset = leading
        }
        if abs(_alongAxisTrailingInset - trailing) > 0.0001 {
            alongAxisTrailingInset = trailing
        }
    }

    func setWindowInsets(_ insets: EdgeInsets) {
        if _windowInsets != insets { windowInsets = insets }
    }

    func setContentScale(_ scale: CGFloat) {
        let clampedScale = min(max(scale, 0), 1)
        // A crowded dock resizes every tile when one comes or goes. That has
        // to take as long as the tile does. Changes from Settings or from the
        // display apply at once.
        let tileCount = TileStore.shared.tiles.count + (DockDragService.shared.kind == nil ? 0 : 1)
        let isTileChange = scaledTileCount != nil && scaledTileCount != tileCount
        scaledTileCount = tileCount
        guard abs((scaleGlide?.to ?? _contentScale) - clampedScale) > 0.0001 else { return }
        guard isTileChange, tileMotion.isAnimated else {
            scaleGlide = nil
            contentScale = clampedScale
            return
        }
        scaleGlide = (_contentScale, clampedScale, CACurrentMediaTime())
        tileMotion.run()
    }

    private func stepScale(at now: TimeInterval) {
        guard let glide = scaleGlide else { return }
        let progress = min(max((now - glide.start) / TileListMotion.duration, 0), 1)
        if progress >= 1 { scaleGlide = nil }
        contentScale = glide.from + (glide.to - glide.from) * progress * progress * (3 - 2 * progress)
    }

    /// Whether the tiles are shrunk to fit, so the row fills the dock's edge.
    /// While the scale changes, that is only so if it holds at both ends.
    var isShrunkToFit: Bool {
        if let scaleGlide { return max(scaleGlide.from, scaleGlide.to) < 0.999 && contentScale < 0.999 }
        return contentScale < 0.999
    }

    func setCompactsWidgetsForOverflow(_ compactsWidgetsForOverflow: Bool) {
        guard _compactsWidgetsForOverflow != compactsWidgetsForOverflow else { return }
        self.compactsWidgetsForOverflow = compactsWidgetsForOverflow
    }

    func setChromeSize(_ size: CGSize) {
        guard abs(_chromeSize.width - size.width) > 0.0001 || abs(_chromeSize.height - size.height) > 0.0001 else {
            return
        }
        chromeSize = size
        updateChromeMetrics()
    }

    /// Where the row of tiles, and the dock's background with it, is drawn.
    func setDrawnRow(_ frame: CGRect) {
        drawnRow = frame
        updateChromeMetrics()
    }

    private func updateChromeMetrics() {
        guard let drawnRow, !_tileCanvasFrame.isEmpty else { return }
        let drawn = DockHoverArea.drawn(
            drawnRow,
            canvas: _tileCanvasFrame,
            size: _chromeSize,
            edge: _position,
            alignment: _alignment
        )
        chromeMetrics.setAlongAxis(growth: drawn.growth, offset: drawn.offset)
    }

    func setTileCanvasFrame(_ frame: CGRect) {
        guard abs(_tileCanvasFrame.minX - frame.minX) > 0.0001
            || abs(_tileCanvasFrame.minY - frame.minY) > 0.0001
            || abs(_tileCanvasFrame.width - frame.width) > 0.0001
            || abs(_tileCanvasFrame.height - frame.height) > 0.0001 else {
            return
        }
        tileCanvasFrame = frame
        updateChromeMetrics()
    }

    func scaled(_ value: CGFloat) -> CGFloat {
        value * contentScale
    }
}

extension EnvironmentValues {
    /// Layout of the dock a view belongs to.
    @Entry var dockLayout: DockLayoutService = .shared
}
