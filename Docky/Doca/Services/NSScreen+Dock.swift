//
//  NSScreen+Dock.swift
//  Doca
//

import AppKit
import ColorSync

extension NSScreen {
    /// Identifies the physical display. Unlike the display ID, it survives a
    /// restart and plugging the display into another port. Falls back to the
    /// display ID for a display that reports no UUID.
    var displayUUID: String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let displayID = (deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return "display-\(displayID)"
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// The display under a point. Counts the top edge, which is where the
    /// pointer stops and which `CGRect.contains` leaves out.
    static func containing(_ point: CGPoint) -> NSScreen? {
        screens.first { NSMouseInRect(point, $0.frame, false) }
    }

    /// The part of the display a dock can use without the menu bar ever
    /// covering it, even one that hides itself.
    var dockUsableFrame: CGRect {
        let hasMenuBar = NSScreen.screensHaveSeparateSpaces || self == NSScreen.screens.first
        return DockPlacement.usableFrame(
            screen: frame,
            visible: visibleFrame,
            safeAreaTop: safeAreaInsets.top,
            menuBarHeight: hasMenuBar ? max(NSStatusBar.system.thickness, 24) : 0
        )
    }
}
