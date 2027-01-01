//
//  DockSnapshotRenderer.swift
//  Doca
//

#if DEBUG
import AppKit
import SwiftUI

/// Draws a whole dock with sample items to PNG files and quits, without
/// touching the system Dock:
///
///     scripts/render_dock.sh <path/to/Doca.app> <folder>
///
/// It fills the saved dock with samples, so it refuses to run under Doca's own
/// bundle identifier, where the person's dock is saved. The script runs it from
/// a copy with another one. Glass needs a screen behind it, so a translucent
/// color stands in for it here.
enum DockSnapshotRenderer {
    private struct Scene {
        let name: String
        var style: DockStyle = .glass
        var tone: DockTone = .dark
        var colorMode: WidgetColorMode = .colorful
        var showsTileBackgrounds = true
        var position: DockWindowPosition = .bottom
    }

    private static let scenes = [
        Scene(name: "glass-dark"),
        Scene(name: "glass-light", tone: .light),
        Scene(name: "solid-dark", style: .solid),
        Scene(name: "transparent", style: .transparent),
        Scene(name: "monochrome", colorMode: .monochrome),
        Scene(name: "no-tiles", showsTileBackgrounds: false),
        Scene(name: "left", position: .left),
    ]

    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--render-dock"), arguments.count > flag + 1 else {
            return false
        }
        guard Bundle.main.bundleIdentifier?.hasSuffix(".snapshots") == true else {
            FileHandle.standardError.write(Data("Use scripts/render_dock.sh instead\n".utf8))
            exit(EXIT_FAILURE)
        }
        NSApp.setActivationPolicy(.prohibited)
        let folder = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            fillDock()
            for scene in scenes {
                try draw(scene, to: folder.appending(path: "dock-\(scene.name).png"))
            }
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func fillDock() {
        let preferences = DockyPreferences.shared
        // The apps someone has open are nobody else's business.
        preferences.showsRunningApps = false
        preferences.showsMinimizedWindows = false

        func widget(_ widget: NativeWidget, _ span: TileSpan) -> PinnedTileItem {
            .widget(
                kind: .native(widget),
                ownerBundleIdentifier: widget.ownerIdentifier,
                span: span
            )
        }
        preferences.pinnedItems = [
            .app(bundleIdentifier: "com.apple.Safari"),
            .app(bundleIdentifier: "com.apple.mail"),
            .app(bundleIdentifier: "com.apple.Notes"),
            .appFolder(displayName: "Media", bundleIdentifiers: [
                "com.apple.Music", "com.apple.TV", "com.apple.Photos", "com.apple.podcasts",
            ]),
            .appFolder(displayName: "Office", bundleIdentifiers: [
                "com.apple.iCal", "com.apple.reminders", "com.apple.AddressBook", "com.apple.calculator",
            ]),
            widget(.digitalClock, .two),
            widget(.pomodoro, .two),
            widget(.water, .two),
            widget(.worldClock, .three),
            widget(.cpu, .two),
            widget(.memory, .two),
        ]
        preferences.trailingItems = [.trash()]
        _ = TileStore.shared
    }

    private static func draw(_ scene: Scene, to url: URL) throws {
        let doca = DocaPreferences.shared
        doca.dockStyle = scene.style
        doca.dockTone = scene.tone
        doca.widgetColorMode = scene.colorMode
        doca.showsWidgetTileBackgrounds = scene.showsTileBackgrounds
        DockyPreferences.shared.windowPosition = scene.position

        let preferences = DockyPreferences.shared
        let layout = DockLayoutService()
        let isVertical = layout.position.isVertical
        let tileSize = DockSettingsService.shared.displayTileSize
        let size = TileContainerView.contentSize(
            tiles: TileStore.shared.tiles,
            tileSize: tileSize,
            tileHeight: tileSize + preferences.effectiveTileVerticalPadding * 2,
            tileSpacing: preferences.effectiveTileSpacing,
            position: layout.position
        )
        layout.setChromeSize(size)
        let standIn = scene.style == .glass
            ? (scene.tone == .light ? Color.white.opacity(0.35) : Color.black.opacity(0.35))
            : Color.clear
        let host = NSHostingView(
            rootView: MainWindowView(layout: layout)
                .frame(width: size.width, height: size.height)
                .background(standIn, in: .rect(cornerRadius: 22, style: .continuous))
                .padding(36)
                .background {
                    LinearGradient(
                        colors: [Color(red: 0.16, green: 0.22, blue: 0.5), Color(red: 0.86, green: 0.45, blue: 0.42)],
                        startPoint: isVertical ? .top : .leading,
                        endPoint: isVertical ? .bottom : .trailing
                    )
                }
        )
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // Lets the tiles arrange themselves and the icons load.
        RunLoop.main.run(until: .now + 1)
        window.setContentSize(host.fittingSize)
        RunLoop.main.run(until: .now + 1)
        host.layoutSubtreeIfNeeded()

        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: image)
        guard let data = image.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }
}
#endif
