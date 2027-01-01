//
//  SettingsSnapshotRenderer.swift
//  Doca
//

#if DEBUG
import AppKit
import SwiftUI

/// Draws the Dock Style settings page to PNG files and quits:
///
///     Doca.app/Contents/MacOS/Doca --render-dock-style <folder>
enum SettingsSnapshotRenderer {
    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--render-dock-style"), arguments.count > flag + 1 else {
            return false
        }
        let folder = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        for name in [NSAppearance.Name.darkAqua, .aqua] {
            let size = NSSize(width: 620, height: 560)
            let host = NSHostingView(rootView: DockStyleSettingsView().frame(width: size.width, height: size.height))
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.appearance = NSAppearance(named: name)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))

            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(EXIT_FAILURE) }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let file = folder.appending(path: name == .aqua ? "dock-style-light.png" : "dock-style-dark.png")
            try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
        }
        exit(EXIT_SUCCESS)
    }
}
#endif
