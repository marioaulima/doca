//
//  LayoutSettingsSnapshotRenderer.swift
//  Doca
//

#if DEBUG
import AppKit
import SwiftUI

/// Draws the Layout settings page to PNG files and quits, without starting
/// the dock or showing a window:
///
///     Doca.app/Contents/MacOS/Doca --render-layout-settings <folder>
///
/// The page is drawn docked and floating, in light and dark, from throwaway
/// settings.
enum LayoutSettingsSnapshotRenderer {
    private static let suiteName = "doca.layout-settings-snapshot"

    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--render-layout-settings"), arguments.count > flag + 1 else {
            return false
        }
        let folder = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                for isFloating in [false, true] {
                    let name = (isFloating ? "floating" : "docked") + (appearance == .aqua ? "-light" : "-dark")
                    try render(
                        isFloating: isFloating,
                        appearance: appearance,
                        to: folder.appending(path: "\(name).png")
                    )
                }
            }
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func render(isFloating: Bool, appearance: NSAppearance.Name, to url: URL) throws {
        guard let defaults = UserDefaults(suiteName: suiteName) else { throw CocoaError(.fileWriteUnknown) }
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let doca = DocaPreferences(defaults: defaults)
        doca.isFloating = isFloating
        doca.dockEdgeDistance = 12

        // A form needs a window to lay out its controls. This one is never
        // ordered in.
        let frame = CGRect(x: 0, y: 0, width: 620, height: 820)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let hosting = NSHostingView(rootView: DockLayoutSettingsView(doca: doca))
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.4)
        hosting.layoutSubtreeIfNeeded()

        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }
}
#endif
