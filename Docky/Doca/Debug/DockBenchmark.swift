//
//  DockBenchmark.swift
//  Doca
//

#if DEBUG
import AppKit
import Combine
import SwiftUI

/// Drives a dock of 24 apps with made-up pointer, click and app-switch events
/// and prints what each costs:
///
///     scripts/bench_dock.sh <path/to/Doca.app>
///
/// Like the snapshot renderer, it runs only from a copy with its own bundle
/// identifier. The events stay inside this process.
enum DockBenchmark {
    /// How many times a tile's body ran since the last reset.
    static var tileBodies = 0

    /// The tile under a made-up pointer. SwiftUI's hover ignores made-up events.
    static let hovered = PassthroughSubject<String?, Never>()

    private static let apps = [
        "Safari", "mail", "Notes", "iCal", "reminders", "AddressBook", "calculator", "Music", "TV", "Photos",
        "podcasts", "Maps", "weather", "stocks", "VoiceMemos", "freeform", "Preview", "TextEdit", "Dictionary",
        "Chess", "Stickies", "clock", "Home", "AppStore",
    ].map { "com.apple.\($0)" }

    static func runIfRequested() -> Bool {
        guard CommandLine.arguments.contains("--bench-dock") else { return false }
        guard Bundle.main.bundleIdentifier?.hasSuffix(".snapshots") == true else {
            print("Use scripts/bench_dock.sh instead")
            exit(EXIT_FAILURE)
        }
        NSApp.setActivationPolicy(.prohibited)
        // Starts after launch has finished, so events are delivered normally.
        // Not from the main queue, which would then run nothing else.
        RunLoop.main.perform { MainActor.assumeIsolated { run() } }
        return true
    }

    private static func run() {
        let preferences = DockyPreferences.shared
        preferences.windowPosition = .bottom
        preferences.showsRunningApps = false
        preferences.showsMinimizedWindows = false
        preferences.pinnedItems = apps.map { .app(bundleIdentifier: $0) }
        preferences.trailingItems = [.trash()]
        DockSettingsService.shared.setTileSize(48)
        DockSettingsService.shared.setLargeSize(96)
        DockSettingsService.shared.setMagnification(true)

        let layout = DockLayoutService()
        let tileSize = DockSettingsService.shared.displayTileSize
        let size = TileContainerView.contentSize(
            tiles: TileStore.shared.tiles,
            tileSize: tileSize,
            tileHeight: tileSize + preferences.effectiveTileVerticalPadding * 2,
            tileSpacing: preferences.effectiveTileSpacing,
            position: layout.position
        )
        layout.setChromeSize(size)
        let host = NSHostingView(rootView: MainWindowView(layout: layout).frame(width: size.width, height: size.height))
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let window = NSPanel(
            contentRect: NSRect(x: screen.minX, y: screen.minY, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        // Invisible, and the real pointer passes through it.
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = true
        window.orderFrontRegardless()
        dock = window
        pump(1.5)

        let step = tileSize + preferences.effectiveTileSpacing
        func point(_ tile: Int) -> CGPoint { CGPoint(x: step * (CGFloat(tile) + 0.5), y: size.height / 2) }

        let sweep = measure(240) { index in
            let progress = CGFloat(index) / 240
            layout.magnification.updatePointer(at: CGPoint(x: size.width * progress, y: size.height / 2))
        }
        report("pointer move", sweep)
        layout.magnification.clearPointer()
        pump(0.4)

        let tiles = TileStore.shared.tiles.filter { if case .app = $0.content { true } else { false } }
        let press = measure(60) { index in
            let sourceID = layout.sourceID(for: tiles[(index / 2) % tiles.count].id)
            TilePressService.shared.registerHover(tileID: sourceID, isHovering: true)
            send(index.isMultiple(of: 2) ? .leftMouseDown : .leftMouseUp, at: point(index / 2), in: window)
        }
        report("mouse down or up", press)

        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let activation = measure(60) { index in
            NSWorkspace.shared.notificationCenter.post(
                name: NSWorkspace.didActivateApplicationNotification,
                object: NSWorkspace.shared,
                userInfo: [NSWorkspace.applicationUserInfoKey: running[index % running.count]]
            )
        }
        report("app switch", activation)

        var delays: [Double] = []
        for tile in stride(from: 2, to: 20, by: 2) {
            let before = CACurrentMediaTime()
            hovered.send(tiles[tile].id)
            while !isTooltipVisible, CACurrentMediaTime() - before < 1.5 { pump(0.001) }
            delays.append(isTooltipVisible ? (CACurrentMediaTime() - before) * 1000 : .infinity)
            hovered.send(nil)
            pump(0.25)
        }
        delays.sort()
        print(String(format: "tooltip           median %6.1f ms   worst %6.1f ms", delays[delays.count / 2], delays.last ?? 0))

        // A mouse-down whose mouse-up never arrives.
        TilePressService.shared.registerHover(tileID: layout.sourceID(for: tiles[0].id), isHovering: true)
        send(.leftMouseDown, at: point(1), in: window)
        pump(0.5)
        print("lost mouse-up     \(TilePressService.shared.pressedTileID == nil ? "released" : "STUCK")")
        exit(EXIT_SUCCESS)
    }

    /// Any window besides the dock that came up on hover.
    private static var isTooltipVisible: Bool {
        NSApp.windows.contains { $0.isVisible && $0 !== dock && $0.frame.height < 80 }
    }

    private static weak var dock: NSWindow?

    private static func send(_ type: NSEvent.EventType, at point: CGPoint, in window: NSWindow) {
        guard let event = NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    /// Runs the event loop, as the app would.
    private static func pump(_ seconds: TimeInterval) {
        let end = Date(timeIntervalSinceNow: seconds)
        repeat {
            if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        } while Date() < end
    }

    private struct Cost {
        var milliseconds: [Double]
        var bodies: Double
    }

    /// Main-thread time used by each step, with one 120 Hz frame for each.
    private static func measure(_ steps: Int, _ body: (Int) -> Void) -> Cost {
        var costs: [Double] = []
        tileBodies = 0
        for index in 0..<steps {
            let before = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            body(index)
            pump(1.0 / 120)
            costs.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - before) / 1_000_000)
        }
        return Cost(milliseconds: costs.sorted(), bodies: Double(tileBodies) / Double(steps))
    }

    private static func report(_ name: String, _ cost: Cost) {
        let values = cost.milliseconds
        let label = name.padding(toLength: 17, withPad: " ", startingAt: 0)
        print(String(
            format: "%@ median %6.2f ms   95%% %6.2f ms   worst %6.2f ms   tiles redrawn %5.1f",
            label, values[values.count / 2], values[values.count * 95 / 100], values.last ?? 0, cost.bodies
        ))
    }
}
#endif
