//
//  DockAppearance.swift
//  Doca
//

import Foundation

nonisolated enum DockStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case glass
    case solid
    case transparent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .glass: String(localized: "Glass")
        case .solid: String(localized: "Solid")
        case .transparent: String(localized: "No Background")
        }
    }
}

nonisolated enum DockTone: String, CaseIterable, Identifiable, Codable, Sendable {
    case automatic
    case clear
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .clear: String(localized: "Clear")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }
}

nonisolated enum WidgetColorMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case colorful
    case monochrome

    var id: String { rawValue }

    var title: String {
        switch self {
        case .colorful: String(localized: "Colorful")
        case .monochrome: String(localized: "Monochrome")
        }
    }
}

/// Where the dock sits along its screen edge. "Start" is left on a
/// horizontal dock and top on a vertical one.
nonisolated enum DockAlignment: String, CaseIterable, Identifiable, Codable, Sendable {
    case start
    case center
    case end

    var id: String { rawValue }

    func title(isVertical: Bool) -> String {
        switch self {
        case .start: isVertical ? String(localized: "Top") : String(localized: "Left")
        case .center: String(localized: "Center")
        case .end: isVertical ? String(localized: "Bottom") : String(localized: "Right")
        }
    }
}
