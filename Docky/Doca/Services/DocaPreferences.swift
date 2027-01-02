//
//  DocaPreferences.swift
//  Doca
//

import CoreGraphics
import Foundation
import Observation

/// Settings Doca adds on top of `DockyPreferences`. They live apart so that
/// changes from upstream keep merging cleanly.
@Observable
final class DocaPreferences {
    static let shared = DocaPreferences()

    static let edgeDistanceRange: ClosedRange<Double> = 0...40

    // MARK: Look

    var dockStyle: DockStyle { didSet { store(dockStyle.rawValue, .dockStyle) } }
    var dockTone: DockTone { didSet { store(dockTone.rawValue, .dockTone) } }
    var widgetColorMode: WidgetColorMode { didSet { store(widgetColorMode.rawValue, .widgetColorMode) } }
    var showsWidgetTileBackgrounds: Bool { didSet { store(showsWidgetTileBackgrounds, .showsWidgetTileBackgrounds) } }

    // MARK: Layout

    var dockAlignment: DockAlignment { didSet { store(dockAlignment.rawValue, .dockAlignment) } }
    /// Extra gap, in points, between the dock and its screen edge.
    var dockEdgeDistance: Double { didSet { store(dockEdgeDistance, .dockEdgeDistance) } }
    var isFloating: Bool { didSet { store(isFloating, .isFloating) } }
    var isFloatingPositionLocked: Bool { didSet { store(isFloatingPositionLocked, .isFloatingPositionLocked) } }
    /// Center of the floating dock on each display, keyed by display UUID and
    /// relative to that display's origin. The center, not the origin, so the
    /// dock grows evenly when a tile is added.
    var floatingPositions: [String: CGPoint] {
        didSet { store(try? JSONEncoder().encode(floatingPositions), .floatingPositions) }
    }
    var showsOnAllDisplays: Bool { didSet { store(showsOnAllDisplays, .showsOnAllDisplays) } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func value<T>(_ key: Key, _ fallback: T) -> T {
            defaults.object(forKey: key.rawValue) as? T ?? fallback
        }
        func choice<T: RawRepresentable>(_ key: Key, _ fallback: T) -> T where T.RawValue == String {
            defaults.string(forKey: key.rawValue).flatMap(T.init(rawValue:)) ?? fallback
        }

        dockStyle = choice(.dockStyle, .glass)
        dockTone = choice(.dockTone, .automatic)
        widgetColorMode = choice(.widgetColorMode, .colorful)
        showsWidgetTileBackgrounds = value(.showsWidgetTileBackgrounds, true)
        dockAlignment = choice(.dockAlignment, .center)
        let distance: Double = value(.dockEdgeDistance, 0)
        dockEdgeDistance = min(max(distance, Self.edgeDistanceRange.lowerBound), Self.edgeDistanceRange.upperBound)
        isFloating = value(.isFloating, false)
        isFloatingPositionLocked = value(.isFloatingPositionLocked, false)
        floatingPositions = defaults.data(forKey: Key.floatingPositions.rawValue)
            .flatMap { try? JSONDecoder().decode([String: CGPoint].self, from: $0) } ?? [:]
        showsOnAllDisplays = value(.showsOnAllDisplays, false)
    }

    private enum Key: String {
        case dockStyle = "doca.dockStyle"
        case dockTone = "doca.dockTone"
        case widgetColorMode = "doca.widgetColorMode"
        case showsWidgetTileBackgrounds = "doca.showsWidgetTileBackgrounds"
        case dockAlignment = "doca.dockAlignment"
        case dockEdgeDistance = "doca.dockEdgeDistance"
        case isFloating = "doca.isFloating"
        case isFloatingPositionLocked = "doca.isFloatingPositionLocked"
        case floatingPositions = "doca.floatingPositions"
        case showsOnAllDisplays = "doca.showsOnAllDisplays"
    }

    private func store(_ value: Any?, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }
}
