//
//  AppArrival.swift
//  Doca
//

/// What to do about a process that has just appeared.
///
/// macOS announces the launch of an ordinary app, but not of a menu bar app.
/// One that gets its Dock icon while it starts can have it before anyone gets to
/// observe the app, and then nothing ever reports the change.
nonisolated enum AppArrival: Equatable, Sendable {
    /// It has no Dock icon, or the dock knows it already.
    case ignore
    /// Ask again once it has launched. Most apps are ordinary ones, which the
    /// dock hears about by then.
    case waitForLaunch
    case show

    static func action(hasDockIcon: Bool, isLaunched: Bool, isKnown: Bool) -> AppArrival {
        guard hasDockIcon, !isKnown else { return .ignore }
        return isLaunched ? .show : .waitForLaunch
    }
}
