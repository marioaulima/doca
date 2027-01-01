//
//  DockLayoutService.swift
//  Docky
//

import CoreGraphics
import Foundation
import Observation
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
    @ObservationIgnored weak var window: MainWindow?
    /// Tells this dock's tiles apart from the same tiles on other docks.
    @ObservationIgnored private let sourcePrefix: String

    @ObservationIgnored let magnification = DockMagnificationService()
    @ObservationIgnored let chromeMetrics = DockChromeMetricsService()
    @ObservationIgnored let tileMagnification: TileMagnificationState

    private(set) var contentScale: CGFloat = 1
    private(set) var compactsWidgetsForOverflow = false
    private(set) var chromeSize: CGSize = .zero
    private(set) var tileCanvasFrame: CGRect = .zero
    /// Extra window room before and after the dock along its axis, so
    /// magnified icons on a dock that fills its edge can spill out to the
    /// screen edge instead of being cut off by the window. The dock view
    /// pads itself by these amounts to stay at its resting position.
    private(set) var alongAxisLeadingInset: CGFloat = 0
    private(set) var alongAxisTrailingInset: CGFloat = 0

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
    @ObservationIgnored var tileFrames: [String: CGRect] = [:]
    /// Dividers and spacers. Outside edit mode they do nothing when clicked,
    /// so a floating dock can be dragged by them.
    @ObservationIgnored var structuralTileIDs: Set<String> = []

    /// - Parameter mirroredDisplay: The display of an additional dock. Nil for
    ///   the primary one.
    init(mirroredDisplay: String? = nil) {
        sourcePrefix = mirroredDisplay.map { $0 + "|" } ?? ""
        tileMagnification = TileMagnificationState(pointer: magnification, chromeMetrics: chromeMetrics)
        position = DockyPreferences.shared.windowPosition
            .resolved(systemOrientation: DockSettingsService.shared.orientation)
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

    func setContentScale(_ scale: CGFloat) {
        let clampedScale = min(max(scale, 0), 1)
        guard abs(_contentScale - clampedScale) > 0.0001 else { return }
        contentScale = clampedScale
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
    }

    func setTileCanvasFrame(_ frame: CGRect) {
        guard abs(_tileCanvasFrame.minX - frame.minX) > 0.0001
            || abs(_tileCanvasFrame.minY - frame.minY) > 0.0001
            || abs(_tileCanvasFrame.width - frame.width) > 0.0001
            || abs(_tileCanvasFrame.height - frame.height) > 0.0001 else {
            return
        }
        tileCanvasFrame = frame
    }

    func scaled(_ value: CGFloat) -> CGFloat {
        value * contentScale
    }
}

extension EnvironmentValues {
    /// Layout of the dock a view belongs to.
    @Entry var dockLayout: DockLayoutService = .shared
}
