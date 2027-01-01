//
//  AppClick.swift
//  Doca
//

import Foundation

/// What a click on the icon of an app that is already in memory does.
nonisolated enum AppClick: Equatable, Sendable {
    /// Open it like an app that isn't running: it is still starting.
    case launch
    /// Ask it for a window.
    case reopen
    case activate
    case restoreMinimized
    /// What the user chose for clicks on the app that is already in front.
    case frontmostBehavior

    /// The windows Accessibility lists, which leaves out the ones on other
    /// Spaces.
    struct Windows: Equatable, Sendable {
        var visible: Int
        var minimized: Int
    }

    /// `windows` is nil without Accessibility. `hasWindowOnAnotherSpace` is slow
    /// to find out, so it is only asked when it matters.
    static func action(
        isStarting: Bool,
        isFrontmost: Bool,
        windows: Windows?,
        hasWindowOnAnotherSpace: () -> Bool
    ) -> AppClick {
        guard let windows else { return .activate }
        if windows.visible > 0 { return isFrontmost ? .frontmostBehavior : .activate }
        if windows.minimized > 0 {
            // Activating an app that is already in front doesn't change Spaces.
            return !isFrontmost && hasWindowOnAnotherSpace() ? .activate : .restoreMinimized
        }
        if hasWindowOnAnotherSpace() { return .activate }
        return isStarting ? .launch : .reopen
    }
}
