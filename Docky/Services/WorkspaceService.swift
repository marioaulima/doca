//
//  WorkspaceService.swift
//  Docky
//
//  Observes NSWorkspace for live workspace state. First pass: running apps
//  (regular activation policy only, background agents and menu-bar-only
//  apps are filtered out since they don't belong in a dock). Running apps
//  are exposed in a stable order: still-running apps keep their position,
//  newly-launched apps append to the end. Designed to grow: frontmost app,
//  space changes, display changes, etc. can land here as new @Published
//  properties.
//

import AppKit
import ApplicationServices
import Combine
import CoreImage
import CoreMedia
import ScreenCaptureKit

enum AppFolderTileLayout {
    case leftRight, rightLeft, topBottom, bottomTop, quarters
}

struct RunningApp: Hashable, Identifiable {
    let bundleIdentifier: String
    let localizedName: String
    let processIdentifier: pid_t
    let bundleURL: URL?
    let launchDate: Date?
    let isHidden: Bool

    var id: String { bundleIdentifier }
}

final class WorkspaceService: ObservableObject {
    static let shared = WorkspaceService()

    /// Ordered list: still-running apps keep their position across refreshes,
    /// newly-launched apps append. Terminated apps are removed in place.
    @Published private(set) var runningApps: [RunningApp] = []
    @Published private(set) var minimizedWindows: [AppWindow] = []
    @Published private(set) var minimizedWindowPreviews: [String: NSImage] = [:]
    @Published private(set) var appWindowPreviews: [String: NSImage] = [:]
    /// Bundle identifier of the app that currently owns the system
    /// activation (foreground), or `nil` when nothing is frontmost
    /// (rare, typically transient during space switches).
    @Published private(set) var frontmostBundleIdentifier: String?

    private var runningByBundleID: [String: RunningApp] = [:]

    var runningBundleIdentifiers: Set<String> { Set(runningByBundleID.keys) }

    private var observers: [NSObjectProtocol] = []
    private var dockPresence: DockPresenceObserver?
    private var cancellables: Set<AnyCancellable> = []
    private var attemptedMinimizedWindowPreviewIDs: Set<String> = []
    private var liveFocusPreviewSession: LiveWindowPreviewSession?

    /// A minimized-window capture can miss on its first try — the genie
    /// animation leaves the offscreen content briefly unavailable, or the
    /// SCWindow match hasn't settled. Rather than mark the window done
    /// after one miss (which left it permanently thumbnail-less), retry a
    /// few times with a short delay before giving up.
    private let maxMinimizedPreviewAttempts = 3
    private let minimizedPreviewRetryDelay: Duration = .milliseconds(400)

    /// What each cached thumbnail shows, to tell when a new one is needed.
    private var appWindowPictures: [String: WindowPicture] = [:]
    /// Windows waiting for a thumbnail, captured one at a time.
    private var appWindowPreviewQueue: [AppWindow] = []
    /// When the capture in progress began, or nil when there is none.
    private var appWindowCaptureStart: Date?
    /// ScreenCaptureKit can fail to answer at all. After this long, new
    /// requests stop waiting for it.
    private let captureTimeout: TimeInterval = 5
    private var previewContentCache = ShareableContentCache()

    private init() {
        refresh()
        subscribe()
        subscribeToPermissions()
        subscribeToRegistry()
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
    }

    func isRunning(bundleIdentifier: String) -> Bool {
        runningByBundleID[bundleIdentifier] != nil
    }

    func isFrontmost(bundleIdentifier: String) -> Bool {
        frontmostBundleIdentifier == bundleIdentifier
    }

    func isHidden(bundleIdentifier: String) -> Bool {
        runningByBundleID[bundleIdentifier]?.isHidden == true
    }

    func minimizedWindowPreview(for window: AppWindow) -> NSImage? {
        minimizedWindowPreviews[window.windowIdentifier]
    }

    func activateOrOpen(bundleIdentifier: String) {
        guard let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
            // Not running: launch it.
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
                openApplication(at: appURL)
            }
            return
        }

        let accessibilityGranted = PermissionsService.shared.accessibility == .granted
        let windows = appWindows(bundleIdentifier: bundleIdentifier)
        let visibleWindows = windows.filter { !$0.isMinimized }
        let isFrontmost = !runningApp.isHidden
            && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleIdentifier
        var windowElsewhere: CGWindowID?
        let action = AppClick.action(
            isStarting: !runningApp.isFinishedLaunching,
            isFrontmost: isFrontmost,
            windows: accessibilityGranted
                ? .init(visible: visibleWindows.count, minimized: windows.count - visibleWindows.count)
                : nil
        ) {
            windowElsewhere = windowOnAnotherSpace(
                pid: runningApp.processIdentifier,
                ignoring: Set(windows.compactMap(\.cgWindowID))
            )
            return windowElsewhere != nil
        }

        switch action {
        case .launch, .reopen:
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return }
            if action == .launch {
                openApplication(at: appURL)
            } else {
                reopenApplication(at: appURL)
            }
        case .activate:
            // Activating the app that is already in front doesn't change Spaces.
            if isFrontmost, let windowElsewhere,
               WindowRegistry.shared.bringForwardViaSLPS(pid: runningApp.processIdentifier, cgWindowID: windowElsewhere) {
                return
            }
            runningApp.unhide()
            runningApp.activateTransferringFrontmost(options: [.activateAllWindows])
        case .restoreMinimized:
            guard let window = WindowRegistry.shared.mostRecentlyMinimized(bundleIdentifier: bundleIdentifier) else { return }
            _ = restoreMinimizedWindow(window)
        case .frontmostBehavior:
            applyFrontmostAppTileClickBehavior(runningApp: runningApp, visibleWindows: visibleWindows)
        }
    }

    /// A live, ordinary window the window server knows for `pid` that isn't on
    /// the active Space (ordered-in filters stale closed-window entries).
    private func windowOnAnotherSpace(pid: pid_t, ignoring known: Set<CGWindowID>) -> CGWindowID? {
        guard let entries = CGWindowListCopyWindowInfo([], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let connection = CGSMainConnectionID()
        for entry in entries {
            guard (entry[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (entry[kCGWindowLayer as String] as? Int) == 0,
                  ((entry[kCGWindowAlpha as String] as? Double) ?? 0) > 0,
                  (entry[kCGWindowIsOnscreen as String] as? Bool) != true,
                  let windowID = entry[kCGWindowNumber as String] as? CGWindowID,
                  !known.contains(windowID),
                  SLSWindowIsOrderedIn(connection, windowID) else {
                continue
            }
            return windowID
        }
        return nil
    }

    private func applyFrontmostAppTileClickBehavior(
        runningApp: NSRunningApplication,
        visibleWindows: [AppWindow]
    ) {
        let resolved = DockyPreferences.shared.appTileFrontmostClickBehavior

        switch resolved {
        case .none:
            return
        case .hide:
            runningApp.hide()
        case .cycleWindows:
            cycleFrontmostAppWindows(visibleWindows)
        case .minimizeAll:
            minimizeAllWindows(visibleWindows)
        }
    }

    private func cycleFrontmostAppWindows(_ visibleWindows: [AppWindow]) {
        guard visibleWindows.count > 1, let next = visibleWindows.last else { return }
        _ = focus(window: next)
    }

    private func minimizeAllWindows(_ visibleWindows: [AppWindow]) {
        for window in visibleWindows {
            _ = minimize(window: window)
        }
    }

    func open(fileURLs: [URL], withApplicationBundleIdentifier bundleIdentifier: String) {
        guard !fileURLs.isEmpty,
              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(fileURLs, withApplicationAt: appURL, configuration: configuration) { _, error in
            guard let error else {
                return
            }

            NSLog("[Docky] Failed to open dropped files with app %@: %@ (%@)", bundleIdentifier, fileURLs.map(\.path).joined(separator: ", "), error.localizedDescription)
        }
    }

    func appWindows(bundleIdentifier: String) -> [AppWindow] {
        WindowRegistry.shared.windows(forBundleIdentifier: bundleIdentifier)
    }

    func switchableWindows(forceRefresh: Bool = false) -> [AppWindow] {
        // Registry is event-driven; the cached snapshot is always fresh, so
        // `forceRefresh` is now a no-op kept for source-compat.
        _ = forceRefresh
        return WindowRegistry.shared.visible
    }

    /// The last thumbnail taken, which may be out of date. Ask for a new one
    /// with `requestAppWindowPreviews(for:)`.
    func appWindowPreview(for window: AppWindow) -> NSImage? {
        let id = window.windowIdentifier
        // The picture taken while minimizing is the last look of the window.
        if window.isMinimized, let image = minimizedWindowPreviews[id] { return image }
        return appWindowPreviews[id]
    }

    func liveFocusPreviewImage(for window: AppWindow) async -> NSImage? {
        guard PermissionsService.shared.screenCapture == .granted else {
            return appWindowPreviews[window.windowIdentifier]
        }

        if let cgWindowID = window.cgWindowID,
           let cgImage = await Self.windowImage(of: cgWindowID) {
            return makeFullSizeImage(from: cgImage)
        }

        return await captureFullSizeAppWindowImage(for: window) ?? appWindowPreviews[window.windowIdentifier]
    }

    func startLiveFocusPreview(
        for window: AppWindow,
        onFrame: @escaping @MainActor (NSImage?) -> Void
    ) async -> Bool {
        stopLiveFocusPreview()

        guard PermissionsService.shared.screenCapture == .granted else {
            return false
        }

        do {
            let shareableContent = try await shareableContentIncludingOffscreenWindows()
            guard !Task.isCancelled,
                  let shareableWindow = matchingShareableWindow(for: window, in: shareableContent.windows) else {
                return false
            }

            let session = LiveWindowPreviewSession(
                shareableWindow: shareableWindow,
                captureSize: fullSizeCaptureSize(for: shareableWindow.frame.size, screenBounds: window.screenBounds),
                onFrame: onFrame
            )
            try await session.start()
            // `stopLiveFocusPreview` can't stop a session that isn't stored yet.
            guard !Task.isCancelled else {
                session.stop()
                return false
            }
            liveFocusPreviewSession = session
            return true
        } catch {
            NSLog("[Docky] Live focus preview stream failed for \(window.windowIdentifier): \(error.localizedDescription)")
            return false
        }
    }

    func stopLiveFocusPreview() {
        liveFocusPreviewSession?.stop()
        liveFocusPreviewSession = nil
    }

    @discardableResult
    func focus(window: AppWindow) -> Bool {
        WindowRegistry.shared.focus(window)
    }

    /// Puts an app in front so that its menu can be used. A click on its icon
    /// would also open, restore, hide or switch its windows.
    ///
    /// - Parameter needsWindow: Brings a minimized window back when the app has
    ///   no other one.
    func bringForward(bundleIdentifier: String, needsWindow: Bool = false) async {
        func runningApp() -> NSRunningApplication? {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first
        }
        if runningApp() == nil {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return }
            openApplication(at: url)
        }
        // It has no menu before that.
        for _ in 0..<100 where runningApp()?.isFinishedLaunching != true {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if needsWindow, let app = runningApp(), let window = minimizedWindow(ofAppWithoutAnother: app) {
            restoreMinimizedWindow(window)
        } else {
            focusApplication(bundleIdentifier: bundleIdentifier)
        }
    }

    /// The window minimized last, if every window of the app is.
    private func minimizedWindow(ofAppWithoutAnother app: NSRunningApplication) -> AppWindow? {
        guard let bundleIdentifier = app.bundleIdentifier else { return nil }
        let windows = appWindows(bundleIdentifier: bundleIdentifier)
        guard windows.allSatisfy(\.isMinimized),
              windowOnAnotherSpace(pid: app.processIdentifier, ignoring: Set(windows.compactMap(\.cgWindowID))) == nil else {
            return nil
        }
        return WindowRegistry.shared.mostRecentlyMinimized(bundleIdentifier: bundleIdentifier)
    }

    func focusApplication(bundleIdentifier: String) {
        guard let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
            return
        }

        runningApp.unhide()
        runningApp.activateTransferringFrontmost()
    }

    @discardableResult
    func minimize(window: AppWindow) -> Bool {
        WindowRegistry.shared.minimize(window)
    }

    @discardableResult
    func close(window: AppWindow) -> Bool {
        WindowRegistry.shared.close(window)
    }

    // MARK: - Window geometry actions

    @discardableResult
    func zoom(window: AppWindow) -> Bool {
        let ok = WindowRegistry.shared.zoom(window)
        if ok { _ = focus(window: window) }
        return ok
    }

    @discardableResult
    func fill(window: AppWindow) -> Bool {
        guard let screen = currentScreen(for: window) else { return false }
        let ok = resize(window, toNSFrame: screen.visibleFrame)
        if ok { _ = focus(window: window) }
        return ok
    }

    @discardableResult
    func center(window: AppWindow) -> Bool {
        guard let screen = currentScreen(for: window),
              let size = window.frame?.size, size.width > 0, size.height > 0 else {
            return false
        }
        let v = screen.visibleFrame
        let target = CGRect(
            x: v.midX - size.width / 2,
            y: v.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        let ok = resize(window, toNSFrame: target)
        if ok { _ = focus(window: window) }
        return ok
    }

    @discardableResult
    func fillLeftHalf(window: AppWindow) -> Bool {
        fillRect(of: window) { v in
            CGRect(x: v.minX, y: v.minY, width: v.width / 2, height: v.height)
        }
    }

    @discardableResult
    func fillRightHalf(window: AppWindow) -> Bool {
        fillRect(of: window) { v in
            CGRect(x: v.midX, y: v.minY, width: v.width / 2, height: v.height)
        }
    }

    @discardableResult
    func fillTopHalf(window: AppWindow) -> Bool {
        // NSScreen Y grows upward; "top half" sits at higher Y.
        fillRect(of: window) { v in
            CGRect(x: v.minX, y: v.midY, width: v.width, height: v.height / 2)
        }
    }

    @discardableResult
    func fillBottomHalf(window: AppWindow) -> Bool {
        fillRect(of: window) { v in
            CGRect(x: v.minX, y: v.minY, width: v.width, height: v.height / 2)
        }
    }

    @discardableResult
    func fillTopLeftQuarter(window: AppWindow) -> Bool {
        fillRect(of: window) { v in
            CGRect(x: v.minX, y: v.midY, width: v.width / 2, height: v.height / 2)
        }
    }

    @discardableResult
    func fillTopRightQuarter(window: AppWindow) -> Bool {
        fillRect(of: window) { v in
            CGRect(x: v.midX, y: v.midY, width: v.width / 2, height: v.height / 2)
        }
    }

    @discardableResult
    func fillBottomLeftQuarter(window: AppWindow) -> Bool {
        fillRect(of: window) { v in
            CGRect(x: v.minX, y: v.minY, width: v.width / 2, height: v.height / 2)
        }
    }

    @discardableResult
    func fillBottomRightQuarter(window: AppWindow) -> Bool {
        fillRect(of: window) { v in
            CGRect(x: v.midX, y: v.minY, width: v.width / 2, height: v.height / 2)
        }
    }

    private func fillRect(of window: AppWindow, _ make: (CGRect) -> CGRect) -> Bool {
        guard let screen = currentScreen(for: window) else { return false }
        let ok = resize(window, toNSFrame: make(screen.visibleFrame))
        if ok { _ = focus(window: window) }
        return ok
    }

    /// Tiles up to four windows on the screen of the first window (the
    /// "anchor"). Order matters: the first window in `windows` takes the
    /// first-named position in the layout (e.g., for `.leftRight`, windows[0]
    /// is the left half). Caller is expected to pass windows in the order
    /// the user understands as "first" (typically WindowRegistry MRU).
    @discardableResult
    func tile(windows: [AppWindow], layout: AppFolderTileLayout) -> Bool {
        guard windows.count >= 2,
              let screen = currentScreen(for: windows[0]) else { return false }
        let v = screen.visibleFrame
        let leftHalf = CGRect(x: v.minX, y: v.minY, width: v.width / 2, height: v.height)
        let rightHalf = CGRect(x: v.midX, y: v.minY, width: v.width / 2, height: v.height)
        let topHalf = CGRect(x: v.minX, y: v.midY, width: v.width, height: v.height / 2)
        let bottomHalf = CGRect(x: v.minX, y: v.minY, width: v.width, height: v.height / 2)
        let quarters: [CGRect] = [
            CGRect(x: v.minX, y: v.midY, width: v.width / 2, height: v.height / 2), // TL
            CGRect(x: v.midX, y: v.midY, width: v.width / 2, height: v.height / 2), // TR
            CGRect(x: v.minX, y: v.minY, width: v.width / 2, height: v.height / 2), // BL
            CGRect(x: v.midX, y: v.minY, width: v.width / 2, height: v.height / 2), // BR
        ]

        let placements: [(AppWindow, CGRect)]
        switch layout {
        case .leftRight:
            placements = [(windows[0], leftHalf), (windows[1], rightHalf)]
        case .rightLeft:
            placements = [(windows[0], rightHalf), (windows[1], leftHalf)]
        case .topBottom:
            placements = [(windows[0], topHalf), (windows[1], bottomHalf)]
        case .bottomTop:
            placements = [(windows[0], bottomHalf), (windows[1], topHalf)]
        case .quarters:
            let n = min(windows.count, 4)
            placements = (0..<n).map { (windows[$0], quarters[$0]) }
        }

        var allOk = true
        for (window, frame) in placements {
            allOk = resize(window, toNSFrame: frame) && allOk
        }
        // Surface every tiled window, windows on inactive Spaces won't be
        // visible after resize until SLPS pulls them forward. Focus in order
        // so the first-in-the-layout-name window ends up frontmost / key.
        for (window, _) in placements.reversed() {
            _ = focus(window: window)
        }
        return allOk
    }

    /// Routes an NSScreen-space target rect through the AX-space (Y-flipped
    /// against the primary display) coordinates that `WindowRegistry.resize`
    /// expects. Same flip used by `WindowReservationService`.
    private func resize(_ window: AppWindow, toNSFrame nsFrame: CGRect) -> Bool {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return false }
        let axFrame = CGRect(
            x: nsFrame.minX,
            y: primaryHeight - nsFrame.maxY,
            width: nsFrame.width,
            height: nsFrame.height
        )
        return WindowRegistry.shared.resize(window, to: axFrame)
    }

    /// Picks the NSScreen the window mostly occupies. Falls back to the main
    /// screen when AX has no frame for the window (some apps return zero).
    private func currentScreen(for window: AppWindow) -> NSScreen? {
        guard let axFrame = window.frame,
              let primaryHeight = NSScreen.screens.first?.frame.height else {
            return NSScreen.main
        }
        let nsFrame = CGRect(
            x: axFrame.minX,
            y: primaryHeight - axFrame.maxY,
            width: axFrame.width,
            height: axFrame.height
        )
        var best: (screen: NSScreen, area: CGFloat)?
        for screen in NSScreen.screens {
            let intersection = screen.frame.intersection(nsFrame)
            let area = intersection.width * intersection.height
            if area > 0, area > (best?.area ?? 0) {
                best = (screen, area)
            }
        }
        return best?.screen ?? NSScreen.main
    }

    private func openApplication(at appURL: URL) {
        AppLaunchService.shared.open(appURL)
    }

    /// Asks a running app for a window. `AppLaunchService` would show it as
    /// starting.
    private func reopenApplication(at appURL: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            guard let error else { return }
            NSLog("[Doca] Failed to reopen %@: %@", appURL.path, error.localizedDescription)
        }
    }

    func revealApplicationInFinder(bundleIdentifier: String) {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([appURL])
    }

    func showAllWindows(bundleIdentifier: String) {
        guard let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
            return
        }

        runningApp.unhide()
        runningApp.activateTransferringFrontmost()
        // The Dock targets App Exposé at whatever app is frontmost when the
        // call arrives. The small delay lets activation land first so Exposé
        // surfaces the correct app's windows.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            CoreDockSendNotification("com.apple.expose.front.awake")
        }
    }

    @discardableResult
    func restoreMinimizedWindow(_ window: AppWindow) -> Bool {
        WindowRegistry.shared.focus(window)
    }

    @discardableResult
    func closeMinimizedWindow(_ window: AppWindow) -> Bool {
        WindowRegistry.shared.close(window)
    }

    func hide(bundleIdentifier: String) {
        guard let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
            return
        }

        runningApp.hide()
    }

    func quit(bundleIdentifier: String, force: Bool = false) {
        guard let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
            return
        }

        if force {
            runningApp.forceTerminate()
        } else {
            runningApp.terminate()
        }
    }

    func refresh() {
        refreshRunningApps()
        refreshWindowDerivedState()
    }

    private func refreshRunningApps() {
        // Docky is invisible to itself: filtering at this source removes
        // it from every downstream surface (dock tiles, settings pickers,
        // grouped running apps in folders, etc.) without needing per-site
        // exclusions. Matched by bundle ID so debug launches from Xcode
        // are filtered too.
        let dockyBundleID = Bundle.main.bundleIdentifier
        let regular = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != dockyBundleID
        }
        var newMap: [String: RunningApp] = [:]
        for app in regular {
            guard let bundleID = app.bundleIdentifier else { continue }
            newMap[bundleID] = RunningApp(
                bundleIdentifier: bundleID,
                localizedName: app.localizedName ?? bundleID,
                processIdentifier: app.processIdentifier,
                bundleURL: app.bundleURL,
                launchDate: app.launchDate,
                isHidden: app.isHidden
            )
        }

        let ordered = newMap.values.sorted(by: Self.byLaunchDate)

        runningByBundleID = newMap
        if runningApps != ordered {
            runningApps = ordered
        }
    }

    /// Oldest → newest. Apps without a launchDate (rare; system apps launched
    /// before our process) are treated as oldest. Bundle identifier is used
    /// as a deterministic tiebreaker.
    nonisolated private static func byLaunchDate(_ lhs: RunningApp, _ rhs: RunningApp) -> Bool {
        switch (lhs.launchDate, rhs.launchDate) {
        case let (l?, r?):
            return l == r
                ? lhs.bundleIdentifier < rhs.bundleIdentifier
                : l < r
        case (nil, _?): return true
        case (_?, nil): return false
        case (nil, nil): return lhs.bundleIdentifier < rhs.bundleIdentifier
        }
    }

    private func subscribe() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ]
        for name in names {
            let token = center.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refresh()
            }
            observers.append(token)
        }

        // Track the frontmost (foreground) app independently of the
        // running-apps list so the "active tile background" can paint
        // under just the focused tile, not every running one.
        let frontmostToken = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.updateFrontmost(app ?? NSWorkspace.shared.frontmostApplication)
        }
        observers.append(frontmostToken)

        dockPresence = DockPresenceObserver { [weak self] app in
            guard let self, let bundleIdentifier = app.bundleIdentifier else { return false }
            return self.isRunning(bundleIdentifier: bundleIdentifier)
        } onChange: { [weak self] app in
            self?.refreshRunningApps()
            WindowRegistry.shared.dockPresenceChanged(of: app)
        }

        // Seed once so the first render after launch already reflects
        // whichever app was foreground when Docky came up.
        updateFrontmost(NSWorkspace.shared.frontmostApplication)
    }

    private func updateFrontmost(_ app: NSRunningApplication?) {
        let next = app?.bundleIdentifier
        guard next != frontmostBundleIdentifier else { return }
        frontmostBundleIdentifier = next
    }

    private func subscribeToPermissions() {
        PermissionsService.shared.$screenCapture
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshWindowDerivedState()
            }
            .store(in: &cancellables)
    }

    /// Follows the registry's window list.
    ///
    /// Also refreshes the running-apps list when an app opens its first window
    /// or loses its last one, to catch apps that never report having finished
    /// launching. That lists every running app, so it is not done for anything
    /// else that happens to a window: some change their title all the time.
    private func subscribeToRegistry() {
        WindowRegistry.shared.$windows
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshWindowDerivedState()
            }
            .store(in: &cancellables)

        WindowRegistry.shared.$windows
            .map { Set($0.map(\.processIdentifier)) }
            .removeDuplicates()
            .throttle(for: .milliseconds(100), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.refreshRunningApps()
            }
            .store(in: &cancellables)
    }

    /// Debug-only: takes every thumbnail again. Useful when the initial
    /// captures missed windows (e.g. permission was granted afterwards)
    /// and they're stuck without one.
    func forceRefreshWindowPreviews() {
        attemptedMinimizedWindowPreviewIDs.removeAll()
        refreshWindowDerivedState()
        appWindowPictures.removeAll()
        requestAppWindowPreviews(for: WindowRegistry.shared.visible)
    }

    private func refreshWindowDerivedState() {
        let registry = WindowRegistry.shared
        let nextMinimized = registry.minimized
        if nextMinimized != minimizedWindows {
            minimizedWindows = nextMinimized
        }
        refreshMinimizedWindowPreviews(for: nextMinimized)
        discardUnusedAppWindowPreviews()
    }

    private func refreshMinimizedWindowPreviews(for windows: [AppWindow]) {
        guard PermissionsService.shared.screenCapture == .granted else {
            if !minimizedWindowPreviews.isEmpty {
                minimizedWindowPreviews = [:]
            }
            attemptedMinimizedWindowPreviewIDs = []
            return
        }

        let activeWindowIdentifiers = Set(windows.map(\.windowIdentifier))
        var updatedPreviews = minimizedWindowPreviews
        var didChange = false

        for windowIdentifier in updatedPreviews.keys where !activeWindowIdentifiers.contains(windowIdentifier) {
            updatedPreviews.removeValue(forKey: windowIdentifier)
            didChange = true
        }

        attemptedMinimizedWindowPreviewIDs = attemptedMinimizedWindowPreviewIDs.intersection(activeWindowIdentifiers)

        for window in windows {
            guard updatedPreviews[window.windowIdentifier] == nil,
                  !attemptedMinimizedWindowPreviewIDs.contains(window.windowIdentifier) else {
                continue
            }

            attemptedMinimizedWindowPreviewIDs.insert(window.windowIdentifier)
            captureMinimizedWindowPreviewIfNeeded(for: window, attempt: 1)
        }

        if didChange {
            minimizedWindowPreviews = updatedPreviews
        }
    }

    private func captureMinimizedWindowPreviewIfNeeded(for window: AppWindow, attempt: Int) {
        Task { [weak self] in
            guard let self else { return }
            let preview = await self.captureMinimizedWindowPreview(for: window)

            // Bail if the window came back on screen while we were
            // capturing; `refreshMinimizedWindowPreviews` has already
            // pruned its id, so a new chain can start cleanly next time.
            guard self.minimizedWindows.contains(where: { $0.windowIdentifier == window.windowIdentifier }) else {
                return
            }

            if let preview {
                guard self.minimizedWindowPreviews[window.windowIdentifier] == nil else { return }
                var updatedPreviews = self.minimizedWindowPreviews
                updatedPreviews[window.windowIdentifier] = preview
                self.minimizedWindowPreviews = updatedPreviews
                return
            }

            // Capture missed (commonly a genie-animation race where the
            // offscreen content isn't ready yet). Retry a bounded number
            // of times before giving up instead of leaving the window
            // permanently thumbnail-less after a single miss.
            guard attempt < self.maxMinimizedPreviewAttempts else { return }
            try? await Task.sleep(for: self.minimizedPreviewRetryDelay)
            guard self.minimizedWindows.contains(where: { $0.windowIdentifier == window.windowIdentifier }),
                  self.minimizedWindowPreviews[window.windowIdentifier] == nil else {
                return
            }
            self.captureMinimizedWindowPreviewIfNeeded(for: window, attempt: attempt + 1)
        }
    }

    /// Forgets thumbnails of closed windows, and all of them once Screen
    /// Recording is taken away.
    private func discardUnusedAppWindowPreviews() {
        let isAllowed = PermissionsService.shared.screenCapture == .granted
        let ids = isAllowed ? Set(WindowRegistry.shared.windows.map(\.windowIdentifier)) : []
        appWindowPictures = appWindowPictures.filter { ids.contains($0.key) }
        guard appWindowPreviews.keys.contains(where: { !ids.contains($0) }) else { return }
        appWindowPreviews = appWindowPreviews.filter { ids.contains($0.key) }
    }

    /// Takes new thumbnails where the cached ones are out of date. Call it when
    /// thumbnails are about to be shown: nothing is captured otherwise. Cached
    /// images stay in `appWindowPreviews` until their replacement is ready.
    func requestAppWindowPreviews(for windows: [AppWindow]) {
        guard PermissionsService.shared.screenCapture == .granted else { return }

        let now = Date()
        for window in windows {
            let id = window.windowIdentifier
            // A minimized window has nothing on screen to capture.
            guard !window.isMinimized,
                  appWindowPictures[id]?.isOutdated(title: window.windowTitle, size: window.frame?.size, now: now) ?? true
            else { continue }
            appWindowPreviewQueue.removeAll { $0.windowIdentifier == id }
            appWindowPreviewQueue.append(window)
        }

        // The list of shareable windows may be from before these ones opened.
        previewContentCache = ShareableContentCache()
        guard !appWindowPreviewQueue.isEmpty else { return }
        if let start = appWindowCaptureStart, now.timeIntervalSince(start) < captureTimeout { return }
        appWindowCaptureStart = now
        Task { [weak self] in
            await self?.captureQueuedAppWindowPreviews()
        }
    }

    private func captureQueuedAppWindowPreviews() async {
        defer { appWindowCaptureStart = nil }
        while !appWindowPreviewQueue.isEmpty {
            // Cards without any image come first.
            let index = appWindowPreviewQueue.firstIndex { appWindowPreviews[$0.windowIdentifier] == nil } ?? 0
            let window = appWindowPreviewQueue.remove(at: index)
            let id = window.windowIdentifier
            let start = Date()
            appWindowCaptureStart = start
            let picture = WindowPicture(takenAt: start, title: window.windowTitle, size: window.frame?.size)

            guard let preview = await captureAppWindowPreview(for: window, shareableContentCache: previewContentCache),
                  PermissionsService.shared.screenCapture == .granted,
                  // After `captureTimeout` a newer capture may have overtaken this one.
                  appWindowPictures[id].map({ $0.takenAt < start }) ?? true,
                  WindowRegistry.shared.windows.contains(where: { $0.windowIdentifier == id }) else {
                continue
            }
            appWindowPreviews[id] = preview
            appWindowPictures[id] = picture
        }
    }

    private func captureAppWindowPreview(
        for window: AppWindow,
        shareableContentCache: ShareableContentCache
    ) async -> NSImage? {
        guard PermissionsService.shared.screenCapture == .granted else {
            return nil
        }

        let maxSize = CGSize(width: 480, height: 300)
        if let cgWindowID = window.cgWindowID,
           let thumbnail = await Self.windowThumbnail(of: cgWindowID, expectedFrame: window.frame, maxSize: maxSize) {
            return makeFullSizeImage(from: thumbnail)
        }

        do {
            let shareableContent: SCShareableContent
            if let cachedContent = shareableContentCache.content {
                shareableContent = cachedContent
            } else {
                shareableContent = try await shareableContentIncludingOffscreenWindows()
                shareableContentCache.content = shareableContent
            }

            guard let shareableWindow = matchingShareableWindow(for: window, in: shareableContent.windows) else {
                NSLog(
                    "[Doca] App window preview: no shareable window for \(window.windowIdentifier) title=\(window.windowTitle) totalShareableWindows=\(shareableContent.windows.count)"
                )
                return nil
            }

            if let thumbnail = await Self.windowThumbnail(
                of: shareableWindow.windowID,
                expectedFrame: window.frame,
                maxSize: maxSize
            ) {
                return makeFullSizeImage(from: thumbnail)
            }

            let configuration = SCStreamConfiguration()
            let captureSize = constrainedCaptureSize(for: shareableWindow.frame.size)
            configuration.width = Int(captureSize.width)
            configuration.height = Int(captureSize.height)
            configuration.capturesAudio = false
            if FeatureGate.shared.isAvailable(.streamMicrophoneCapture), #available(macOS 15.0, *) {
                configuration.captureMicrophone = false
            }
            configuration.showsCursor = false
            configuration.scalesToFit = true
            configuration.ignoreShadowsSingleWindow = true
            configuration.ignoreGlobalClipSingleWindow = true

            let filter = SCContentFilter(desktopIndependentWindow: shareableWindow)
            let cgImage = try await captureImage(contentFilter: filter, configuration: configuration)
            return await Self.inBackground { Self.thumbnail(of: cgImage, maxSize: maxSize) }
                .flatMap(makeFullSizeImage)
        } catch {
            NSLog("[Docky] App window preview capture failed for \(window.windowIdentifier): \(error.localizedDescription)")
            return nil
        }
    }

    private func captureFullSizeAppWindowImage(for window: AppWindow) async -> NSImage? {
        guard PermissionsService.shared.screenCapture == .granted else {
            return nil
        }

        do {
            let shareableContent = try await shareableContentIncludingOffscreenWindows()
            guard let shareableWindow = matchingShareableWindow(for: window, in: shareableContent.windows) else {
                return nil
            }

            let configuration = SCStreamConfiguration()
            let captureSize = fullSizeCaptureSize(for: shareableWindow.frame.size, screenBounds: window.screenBounds)
            configuration.width = Int(captureSize.width)
            configuration.height = Int(captureSize.height)
            configuration.capturesAudio = false
            if FeatureGate.shared.isAvailable(.streamMicrophoneCapture), #available(macOS 15.0, *) {
                configuration.captureMicrophone = false
            }
            configuration.showsCursor = false
            configuration.scalesToFit = false
            configuration.ignoreShadowsSingleWindow = true
            configuration.ignoreGlobalClipSingleWindow = true

            let filter = SCContentFilter(desktopIndependentWindow: shareableWindow)
            let cgImage = try await captureImage(contentFilter: filter, configuration: configuration)
            return makeFullSizeImage(from: cgImage)
        } catch {
            NSLog("[Docky] Live focus preview capture failed for \(window.windowIdentifier): \(error.localizedDescription)")
            return nil
        }
    }

    private func captureMinimizedWindowPreview(for window: AppWindow) async -> NSImage? {
        guard PermissionsService.shared.screenCapture == .granted else {
            return nil
        }
        let maxSize = CGSize(width: 320, height: 200)

        do {
            let shareableContent = try await shareableContentIncludingOffscreenWindows()
            guard let shareableWindow = matchingShareableWindow(for: window, in: shareableContent.windows) else {
                NSLog(
                    "[Doca] Minimized window preview: no shareable window for \(window.windowIdentifier) title=\(window.windowTitle) totalShareableWindows=\(shareableContent.windows.count)"
                )
                return nil
            }

            if let thumbnail = await Self.windowThumbnail(
                of: shareableWindow.windowID,
                expectedFrame: window.frame,
                maxSize: maxSize
            ) {
                return makeFullSizeImage(from: thumbnail)
            }

            let configuration = SCStreamConfiguration()
            let captureSize = constrainedCaptureSize(for: shareableWindow.frame.size)
            configuration.width = Int(captureSize.width)
            configuration.height = Int(captureSize.height)
            configuration.capturesAudio = false
            if FeatureGate.shared.isAvailable(.streamMicrophoneCapture), #available(macOS 15.0, *) {
                configuration.captureMicrophone = false
            }
            configuration.showsCursor = false
            configuration.scalesToFit = true
            configuration.ignoreShadowsSingleWindow = true
            configuration.ignoreGlobalClipSingleWindow = true

            let filter = SCContentFilter(desktopIndependentWindow: shareableWindow)
            let cgImage = try await captureImage(contentFilter: filter, configuration: configuration)
            return await Self.inBackground { Self.thumbnail(of: cgImage, maxSize: maxSize) }
                .flatMap(makeFullSizeImage)
        } catch {
            NSLog("[Docky] Minimized window preview capture failed for \(window.windowIdentifier): \(error.localizedDescription)")
            return nil
        }
    }

    private func matchingShareableWindow(for window: AppWindow, in windows: [SCWindow]) -> SCWindow? {
        // Exact identity match on the CGWindowID. `SCWindow.windowID` is a
        // CGWindowID, as is `cgWindowID` (resolved via `_AXUIElementGetWindow`).
        // The old code compared `windowNumber` here — that's the `AXWindowNumber`
        // attribute, a *different* value — so the exact match silently failed and
        // two same-titled windows (e.g. two Helium windows) fell through to the
        // title+index fallback and got swapped.
        if let cgWindowID = window.cgWindowID,
           let exactMatch = windows.first(where: { $0.windowID == cgWindowID }) {
            return exactMatch
        }

        let candidates = windows.filter { shareableWindow in
            guard let owningApplication = shareableWindow.owningApplication else {
                return false
            }

            return owningApplication.processID == window.processIdentifier
                || owningApplication.bundleIdentifier == window.bundleIdentifier
        }

        // Frame-shape filter: when AX gave us a frame, prefer
        // SCWindows whose own frame matches that frame's size
        // within a reasonable tolerance. This eliminates sliver
        // overlays (chrome strips, dynamic-island shims, etc.)
        // that an app owns alongside its real content window —
        // a single Simulator process can publish a thin "control"
        // window plus the actual iPhone content window, and the
        // legacy match-by-title/index path would happily pick the
        // strip and we'd capture a 4-pixel-tall thumbnail.
        let shapeMatched = candidates.filter { sc in
            isFrameApproximatelyEqual(sc.frame, to: window.frame)
        }
        let primaryPool = shapeMatched.isEmpty ? candidates : shapeMatched

        let titledCandidates = primaryPool.filter { shareableWindow in
            normalizedWindowTitle(shareableWindow.title) == normalizedWindowTitle(window.windowTitle)
        }

        // Fallback index: position of `window` within its app's window list.
        // The registry maintains stable ordering, so this is consistent across
        // calls within a process run.
        let lookupIndex = WindowRegistry.shared
            .windows(forBundleIdentifier: window.bundleIdentifier)
            .firstIndex(where: { $0.id == window.id }) ?? 0

        if titledCandidates.indices.contains(lookupIndex) {
            return titledCandidates[lookupIndex]
        }

        if let titleMatch = titledCandidates.first {
            return titleMatch
        }

        if primaryPool.indices.contains(lookupIndex) {
            return primaryPool[lookupIndex]
        }

        return primaryPool.first ?? candidates.first
    }

    /// True when both rectangles have positive sizes and each
    /// dimension is within 20% of the other. Used to reject
    /// sliver / chrome SCWindows that don't resemble the AX
    /// element's reported window.
    private func isFrameApproximatelyEqual(_ a: CGRect, to b: CGRect?) -> Bool {
        guard let b, a.width > 0, a.height > 0, b.width > 0, b.height > 0 else {
            return false
        }
        let dw = abs(a.width - b.width) / b.width
        let dh = abs(a.height - b.height) / b.height
        return dw < 0.20 && dh < 0.20
    }

    /// Sanity check on a `CGWindowListCreateImagePrivate` result:
    /// the legacy API will happily hand back a 4-px-tall strip when
    /// the supplied window ID points at a chrome / overlay window
    /// rather than the AX element's actual content. If the captured
    /// CGImage's aspect ratio is more than 3× off from the AX frame
    /// we discard it and let the call site fall through to the SC
    /// path.
    nonisolated private static func isCaptureShapeReasonable(_ cgImage: CGImage, expectedFrame: CGRect?) -> Bool {
        guard let expectedFrame, expectedFrame.width > 0, expectedFrame.height > 0,
              cgImage.width > 0, cgImage.height > 0 else {
            return true
        }
        let imageRatio = CGFloat(cgImage.width) / CGFloat(cgImage.height)
        let frameRatio = expectedFrame.width / expectedFrame.height
        let ratio = imageRatio / frameRatio
        return ratio < 3 && ratio > (1.0 / 3.0)
    }

    private func normalizedWindowTitle(_ title: String?) -> String {
        (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func shareableContentIncludingOffscreenWindows() async throws -> SCShareableContent {
        try await withCheckedThrowingContinuation { continuation in
            SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) { content, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let content else {
                    continuation.resume(throwing: NSError(domain: "Docky.WindowPreview", code: -2, userInfo: nil))
                    return
                }

                continuation.resume(returning: content)
            }
        }
    }

    private func constrainedCaptureSize(for sourceSize: CGSize) -> CGSize {
        guard sourceSize.width > 0, sourceSize.height > 0 else {
            return CGSize(width: 320, height: 200)
        }

        let maxSize = CGSize(width: 640, height: 400)
        let scale = min(maxSize.width / sourceSize.width, maxSize.height / sourceSize.height, 1)
        return CGSize(
            width: max(1, floor(sourceSize.width * scale)),
            height: max(1, floor(sourceSize.height * scale))
        )
    }

    private func fullSizeCaptureSize(for sourceSize: CGSize, screenBounds: CGRect?) -> CGSize {
        guard sourceSize.width > 0, sourceSize.height > 0 else {
            return CGSize(width: 1, height: 1)
        }

        let scaleFactor = backingScaleFactor(for: screenBounds)

        return CGSize(
            width: max(1, ceil(sourceSize.width * scaleFactor)),
            height: max(1, ceil(sourceSize.height * scaleFactor))
        )
    }

    private func backingScaleFactor(for screenBounds: CGRect?) -> CGFloat {
        guard let screenBounds else {
            return NSScreen.main?.backingScaleFactor ?? 2
        }

        let bestScreen = NSScreen.screens.max { lhs, rhs in
            intersectionArea(lhs.frame, with: screenBounds) < intersectionArea(rhs.frame, with: screenBounds)
        }

        return bestScreen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    private func intersectionArea(_ lhs: CGRect, with rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull, !intersection.isEmpty else {
            return 0
        }

        return intersection.width * intersection.height
    }

    private func captureImage(
        contentFilter: SCContentFilter,
        configuration: SCStreamConfiguration
    ) async throws -> CGImage {
        return try await withCheckedThrowingContinuation { continuation in
            SCScreenshotManager.captureImage(contentFilter: contentFilter, configuration: configuration) { image, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let image else {
                    continuation.resume(throwing: NSError(domain: "Docky.WindowPreview", code: -1, userInfo: nil))
                    return
                }

                continuation.resume(returning: image)
            }
        }
    }

    // MARK: - Background capture

    /// The WindowServer takes tens of milliseconds per window, long enough to
    /// drop frames if the main thread waited for it.
    nonisolated private static let captureQueue = DispatchQueue(
        label: "Doca.WorkspaceService.capture",
        qos: .userInitiated,
        attributes: .concurrent
    )

    private static func inBackground(_ work: @escaping @Sendable () -> CGImage?) async -> CGImage? {
        await withCheckedContinuation { continuation in
            captureQueue.async { continuation.resume(returning: work()) }
        }
    }

    private static func windowImage(of id: CGWindowID) async -> CGImage? {
        await inBackground {
            CGWindowListCreateImagePrivate(.null, [.optionIncludingWindow], id, [.boundsIgnoreFraming, .bestResolution])
        }
    }

    private static func windowThumbnail(
        of id: CGWindowID,
        expectedFrame: CGRect?,
        maxSize: CGSize
    ) async -> CGImage? {
        // One pixel per point is already more than a thumbnail needs, except
        // for windows smaller than the thumbnail itself.
        let isLarge = expectedFrame.map { $0.width >= maxSize.width || $0.height >= maxSize.height } ?? false
        let resolution: CGWindowImageOption = isLarge ? .nominalResolution : .bestResolution
        return await inBackground {
            guard let image = CGWindowListCreateImagePrivate(
                .null,
                [.optionIncludingWindow],
                id,
                [.boundsIgnoreFraming, resolution]
            ), isCaptureShapeReasonable(image, expectedFrame: expectedFrame) else { return nil }
            return thumbnail(of: image, maxSize: maxSize)
        }
    }

    nonisolated private static func thumbnail(of image: CGImage, maxSize: CGSize) -> CGImage? {
        guard image.width > 0, image.height > 0 else { return nil }

        let scale = min(maxSize.width / CGFloat(image.width), maxSize.height / CGFloat(image.height), 1)
        let width = max(1, Int(CGFloat(image.width) * scale))
        let height = max(1, Int(CGFloat(image.height) * scale))
        func context(_ colorSpace: CGColorSpace?) -> CGContext? {
            guard let colorSpace, colorSpace.model == .rgb else { return nil }
            return CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
        // HDR color spaces don't fit in 8 bits.
        guard let context = context(image.colorSpace) ?? context(CGColorSpace(name: CGColorSpace.sRGB)) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private func makeFullSizeImage(from cgImage: CGImage) -> NSImage? {
        guard cgImage.width > 0, cgImage.height > 0 else {
            return nil
        }

        let image = NSImage(
            cgImage: cgImage,
            size: CGSize(width: cgImage.width, height: cgImage.height)
        )
        image.isTemplate = false
        return image
    }

}

private final class ShareableContentCache {
    var content: SCShareableContent?
}

/// Tells when an app gains or loses its Dock icon while it runs. Some menu bar
/// apps do that each time their window opens or closes, and macOS only tells
/// whoever observes the app itself.
private final class DockPresenceObserver {
    private let isKnown: (NSRunningApplication) -> Bool
    private let onChange: (NSRunningApplication) -> Void
    private var runningApps: NSKeyValueObservation?
    private var observations: [NSRunningApplication: [NSKeyValueObservation]] = [:]

    init(
        isKnown: @escaping (NSRunningApplication) -> Bool,
        onChange: @escaping (NSRunningApplication) -> Void
    ) {
        self.isKnown = isKnown
        self.onChange = onChange
        // The change only has the apps that came or went, so a helper process
        // starting doesn't go through every running app.
        runningApps = NSWorkspace.shared.observe(\.runningApplications, options: [.initial, .old, .new]) { [weak self] _, change in
            let gone = change.oldValue ?? []
            let new = change.newValue ?? []
            DispatchQueue.main.async { self?.update(gone: gone, new: new) }
        }
    }

    private func update(gone: [NSRunningApplication], new: [NSRunningApplication]) {
        for app in gone where observations.removeValue(forKey: app) != nil {
            // macOS doesn't always announce the end of an app that changed.
            if app.isTerminated { onChange(app) }
        }
        for app in new {
            observations[app] = [app.observe(\.activationPolicy) { [weak self] app, _ in
                DispatchQueue.main.async { self?.onChange(app) }
            }]
            showIfMissed(app)
        }
    }

    private func showIfMissed(_ app: NSRunningApplication) {
        switch AppArrival.action(
            hasDockIcon: app.activationPolicy == .regular,
            isLaunched: app.isFinishedLaunching,
            isKnown: isKnown(app)
        ) {
        case .ignore:
            break
        case .waitForLaunch:
            observations[app]?.append(app.observe(\.isFinishedLaunching) { [weak self] app, _ in
                DispatchQueue.main.async { self?.showIfMissed(app) }
            })
        case .show:
            onChange(app)
        }
    }
}

private final class LiveWindowPreviewSession: NSObject, SCStreamOutput {
    private let stream: SCStream
    private let outputQueue = DispatchQueue(label: "Docky.LiveWindowPreview", qos: .userInteractive)
    private let ciContext = CIContext(options: nil)
    private let onFrame: @MainActor (NSImage?) -> Void
    private var isStopped = false

    init(
        shareableWindow: SCWindow,
        captureSize: CGSize,
        onFrame: @escaping @MainActor (NSImage?) -> Void
    ) {
        let configuration = SCStreamConfiguration()
        configuration.width = Int(captureSize.width)
        configuration.height = Int(captureSize.height)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.queueDepth = 3
        configuration.capturesAudio = false
        if FeatureGate.shared.isAvailable(.streamMicrophoneCapture), #available(macOS 15.0, *) {
            configuration.captureMicrophone = false
        }
        configuration.showsCursor = false
        configuration.scalesToFit = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.ignoreGlobalClipSingleWindow = true

        self.stream = SCStream(
            filter: SCContentFilter(desktopIndependentWindow: shareableWindow),
            configuration: configuration,
            delegate: nil
        )
        self.onFrame = onFrame

        super.init()
    }

    func start() async throws {
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)
        try await stream.startCapture()
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true

        try? stream.removeStreamOutput(self, type: .screen)
        Task {
            try? await stream.stopCapture()
        }
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of outputType: SCStreamOutputType
    ) {
        guard outputType == .screen,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let rect = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
        guard let cgImage = ciContext.createCGImage(ciImage, from: rect) else {
            return
        }

        let image = NSImage(cgImage: cgImage, size: CGSize(width: cgImage.width, height: cgImage.height))
        image.isTemplate = false

        Task { @MainActor in
            self.onFrame(image)
        }
    }
}
