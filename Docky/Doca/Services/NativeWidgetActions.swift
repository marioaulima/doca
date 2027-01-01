//
//  NativeWidgetActions.swift
//  Doca
//

import Foundation

/// What a click on one of Doca's widgets does, what its context menu adds,
/// and which settings it offers.
enum NativeWidgetActions {
    static func handleTap(on widget: NativeWidget, settings: WidgetSettings) {
        switch widget {
        case .cpu, .memory, .network:
            SystemStatusService.shared.openInActivityMonitor()
        default:
            break
        }
    }

    static func contextActions(for widget: NativeWidget, settings: WidgetSettings) -> [ContextAction] {
        []
    }

    static func settingsSchema(for widget: NativeWidget) -> [WidgetSettingsField] {
        []
    }
}
