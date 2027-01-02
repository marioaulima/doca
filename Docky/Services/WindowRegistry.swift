//
//  WindowRegistry.swift
//  Docky
//
//  Single source of truth for "what windows exist right now" across all
//  running apps. Subscribes per-app to AX notifications and maintains a
//  long-lived `[AppWindow]` whose identity is the underlying `AXUIElement`.
//
//  Why this exists:
//  - The poll-and-rebuild approach (re-enumerate AX windows on each call,
//    match by derived identifier strings) is fragile under title changes,
//    AX reordering, or rapid focus cycling. Identifying a window by the
//    actual AXUIElement is stable for the lifetime of the window, so a
//    raise/minimize/close call always targets the picked window or fails
//    cleanly when the window is gone.
//  - The list is kept fresh in the background, so consumers (window
//    switcher, tile click logic) read a ready snapshot instead of paying
//    the enumeration cost each interaction.
//
//  Threading: the list only changes on main — AX observers are added to the
//  main run loop, and `NSWorkspace` notifications are delivered on the main
//  queue. Asking an app about its windows blocks until it answers, so that
//  happens in the background (`AXWindowReader`) and the result comes back to
//  main. Only actions on a single window talk to its app from main, and only
//  until the app lets one call time out (`ask`).
//

import AppKit
import ApplicationServices
import Combine
import ScreenCaptureKit
import os

nonisolated private let axWindowNumberAttribute = "AXWindowNumber" as CFString
nonisolated private let axCloseAction = "AXClose" as CFString
nonisolated private let axEnhancedUIAttribute = "AXEnhancedUserInterface" as CFString
private let minimumTrackedWindowSize = CGSize(width: 100, height: 100)

/// System helpers whose AX windows would leak into the switcher / preview if
/// we treated them like regular apps. Most are filtered by activation policy
/// already; this is a defensive belt-and-braces layer for cases where an
/// agent transiently flips to `.regular` (Notification Center has done this
/// in the past).
private let filteredBundleIdentifiers: Set<String> = [
    "com.apple.notificationcenterui",
    "com.apple.WindowManager",
    "com.apple.dock",
]

/// Stable, opaque identity for an `AppWindow`. Backed by the
/// `AXUIElement`'s CF identity — equal and hashable across the lifetime
/// of the underlying window. `AXUIElement` is an immutable reference that any
/// thread may use, hence `@unchecked Sendable` here and in `AppWindow`.
nonisolated struct WindowID: Hashable, @unchecked Sendable {
    nonisolated fileprivate let element: AXUIElement

    nonisolated static func == (lhs: WindowID, rhs: WindowID) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }

    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(Int(bitPattern: CFHash(element)))
    }

    /// Stable string form for callers that need a string key (preview cache
    /// keys, debug logs). Stable within a single process run but not across
    /// launches.
    nonisolated var stableString: String {
        String(format: "ax:%lx", CFHash(element))
    }
}

/// A window observed in the registry. Identity is the underlying
/// `AXUIElement`; all other fields are best-effort snapshots updated as
/// AX notifications arrive.
nonisolated struct AppWindow: Identifiable, Hashable, @unchecked Sendable {
    nonisolated fileprivate let element: AXUIElement
    nonisolated let bundleIdentifier: String
    nonisolated let processIdentifier: pid_t
    nonisolated let appDisplayName: String
    nonisolated let windowTitle: String
    nonisolated let isMinimized: Bool
    nonisolated let windowNumber: Int?
    nonisolated let cgWindowID: CGWindowID?
    nonisolated let frame: CGRect?

    nonisolated var id: WindowID { WindowID(element: element) }

    /// Compatibility alias matching the previous API surface.
    nonisolated var windowIdentifier: String { id.stableString }

    /// Compatibility alias matching the previous API surface.
    nonisolated var screenBounds: CGRect? { frame }

    /// What can change about a window besides its title, for whoever doesn't
    /// show that. Some windows change it several times a second.
    nonisolated struct Placement: Equatable, Sendable {
        let id: WindowID
        let cgWindowID: CGWindowID?
        let frame: CGRect?
        let isMinimized: Bool
    }

    nonisolated var placement: Placement {
        Placement(id: id, cgWindowID: cgWindowID, frame: frame, isMinimized: isMinimized)
    }

    nonisolated static func == (lhs: AppWindow, rhs: AppWindow) -> Bool {
        CFEqual(lhs.element, rhs.element)
            && lhs.bundleIdentifier == rhs.bundleIdentifier
            && lhs.processIdentifier == rhs.processIdentifier
            && lhs.appDisplayName == rhs.appDisplayName
            && lhs.windowTitle == rhs.windowTitle
            && lhs.isMinimized == rhs.isMinimized
            && lhs.windowNumber == rhs.windowNumber
            && lhs.cgWindowID == rhs.cgWindowID
            && lhs.frame == rhs.frame
    }

    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(WindowID(element: element))
    }

    nonisolated fileprivate func with(title: String?, frame: CGRect?) -> AppWindow {
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return AppWindow(
            element: element,
            bundleIdentifier: bundleIdentifier,
            processIdentifier: processIdentifier,
            appDisplayName: appDisplayName,
            windowTitle: title.isEmpty ? appDisplayName : title,
            isMinimized: isMinimized,
            windowNumber: windowNumber,
            cgWindowID: cgWindowID,
            frame: frame
        )
    }
}

final class WindowRegistry: ObservableObject {
    static let shared = WindowRegistry()
    private static let logger = Logger(subsystem: "gt.quintero.Docky", category: "WindowRegistry")

    /// Observed-order window list across all tracked apps. Order is stable:
    /// new windows are appended; updates land in place; removals leave a
    /// hole that the next snapshot fills.
    @Published private(set) var windows: [AppWindow] = []

    /// Windows currently minimized, in registry order. To find the one that
    /// was minimized last, use `mostRecentlyMinimized(bundleIdentifier:)`.
    var minimized: [AppWindow] {
        windows.filter(\.isMinimized)
    }

    func mostRecentlyMinimized(bundleIdentifier: String) -> AppWindow? {
        let candidates = windows.filter { $0.isMinimized && $0.bundleIdentifier == bundleIdentifier }
        let id = minimizeOrder.mostRecent(among: candidates.map(\.id))
        return candidates.first { $0.id == id }
    }

    /// Windows that are visible (non-minimized) and large enough to be
    /// interactable — the natural "switchable" set. Also gated by
    /// `isCapturable`, so windows the switcher / preview pipeline can't
    /// usefully represent never leak through.
    var visible: [AppWindow] {
        switchable(includeMinimized: false)
    }

    /// Same as `visible` but optionally folds minimized windows back in
    /// so the switcher / hover preview can present them under a
    /// "(minimized)" badge. Minimized windows skip the strict
    /// `isCapturable` test (CGWindowServer often omits bounds for them,
    /// which would otherwise filter them out) and are kept whenever
    /// they have a `cgWindowID` to identify them.
    func switchable(includeMinimized: Bool) -> [AppWindow] {
        switchable(windows, includeMinimized: includeMinimized)
    }

    func switchable(_ candidates: [AppWindow], includeMinimized: Bool) -> [AppWindow] {
        guard !candidates.isEmpty else { return [] }
        // One snapshot for the whole pass: asking the WindowServer about each
        // window separately takes about as long as listing all of them.
        let onScreenSizes = Self.onScreenWindowSizes()
        return candidates.filter { window in
            if window.isMinimized {
                return includeMinimized && window.cgWindowID != nil
            }
            return isCapturable(window, onScreenSizes: onScreenSizes)
        }
    }

    /// True when a window has a working CGWindowID, the WindowServer
    /// still reports bounds for it, and those bounds are large enough
    /// to be a real content window (>= 100x100). Filters out auxiliary
    /// overlays, menu-bar strips, and AX entries whose underlying CG
    /// window has already gone away.
    private func isCapturable(_ window: AppWindow, onScreenSizes: [CGWindowID: CGSize]) -> Bool {
        if let size = window.frame?.size,
           size.width < minimumTrackedWindowSize.width
            || size.height < minimumTrackedWindowSize.height {
            return false
        }
        guard let cgWindowID = window.cgWindowID,
              let size = onScreenSizes[cgWindowID] else {
            return false
        }
        return size.width >= minimumTrackedWindowSize.width
            && size.height >= minimumTrackedWindowSize.height
    }

    private static func onScreenWindowSizes() -> [CGWindowID: CGSize] {
        let descriptions = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        var sizes: [CGWindowID: CGSize] = [:]
        for entry in descriptions {
            guard let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
            sizes[id] = frame.size
        }
        return sizes
    }

    /// How long an app gets to answer one Accessibility call. Calls made on
    /// the main thread stall the dock for up to this long.
    nonisolated static let messagingTimeout: Float = 0.25

    /// Concurrent, so an app that hangs only holds up its own windows.
    nonisolated private static let accessibilityQueue = DispatchQueue(
        label: "Doca.WindowRegistry.accessibility",
        qos: .userInitiated,
        attributes: .concurrent
    )

    /// One per app, so it gets requests in the order they were made.
    private var requestQueues: [pid_t: DispatchQueue] = [:]
    private var readSchedules: [pid_t: WindowReadSchedule] = [:]
    /// What the next read of each app has to find out.
    private var pendingReads: [pid_t: WindowReadRequest] = [:]
    private var focusOrder = FocusOrder<WindowID>()
    private var minimizeOrder = MinimizeOrder<WindowID>()

    private var applicationObservers: [pid_t: AXObserver] = [:]
    private var registrations: [pid_t: RegistrationSchedule] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var permissionsCancellable: AnyCancellable?
    private var observationsActive = false
    /// Debounced follow-up task that runs `reconcileWithScreenCapture`
    /// after a burst of AX updates settles. See
    /// `scheduleScreenCaptureReconciliation` for details.
    private var screenCaptureReconciliationTask: Task<Void, Never>?

    private init() {
        permissionsCancellable = PermissionsService.shared.$accessibility
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                if status == .granted {
                    self.startObservingIfNeeded()
                } else {
                    self.stopObserving()
                }
            }

        if PermissionsService.shared.accessibility == .granted {
            startObservingIfNeeded()
        }
    }

    deinit {
        stopObserving()
    }

    // MARK: - Lookup

    func windows(forBundleIdentifier bundleIdentifier: String) -> [AppWindow] {
        windows.filter { $0.bundleIdentifier == bundleIdentifier }
    }

    func windowsByRecency(forBundleIdentifier bundleIdentifier: String) -> [AppWindow] {
        // The registry's `windows` array is maintained in per-window MRU
        // order: focus/activation events bump only the actually-focused
        // window to the front (see `bumpWindowToTop`). For this app, the
        // first match is the most recently focused window — its other
        // windows sit wherever they were last seen.
        windows(forBundleIdentifier: bundleIdentifier)
    }

    // MARK: - Window operations

    /// Brings `window` to the front. Prefers the SLPS path (private SkyLight)
    /// because it targets a specific CGWindowID — only the picked window comes
    /// forward, instead of every window of the app. Falls back to AX-raise +
    /// `NSRunningApplication.activate()` when no CGWindowID is available
    /// (rare; see `WindowRegistry.cgWindowID`) or when SLPS is unavailable.
    @discardableResult
    func focus(_ window: AppWindow) -> Bool {
        guard PermissionsService.shared.accessibility == .granted else {
            PermissionsService.shared.presentPermissionAlert(for: .accessibility, actionTitle: "focus app windows")
            return false
        }

        let pid = window.processIdentifier
        let element: AXUIElement
        switch reach(window) {
        case .ready(let live): element = live
        case .busy: return focusBusyApp(window)
        case .gone: return false
        }

        let restored = window.isMinimized ? Self.setMinimized(false, element, asking(pid)) : true
        if isStuck(pid) { return focusBusyApp(window) }

        if let cgWindowID = window.cgWindowID,
           bringForwardViaSLPS(pid: pid, cgWindowID: cgWindowID) {
            // Best-effort: AX raise to confirm Z-order in AX, and mark as main so
            // the app's "main window changed" hooks fire. Failures here don't
            // unwind — the SLPS call already brought the window front.
            _ = Self.raise(element, asking(pid))
            _ = ask(pid) { AXUIElementSetAttributeValue(element, kAXMainWindowAttribute as CFString, kCFBooleanTrue) }

            // SLPS doesn't unhide the app process itself; if it was hidden,
            // surface it now so its windows can actually display.
            if let runningApp = NSRunningApplication(processIdentifier: pid),
               runningApp.isHidden {
                runningApp.unhide()
            }
            return restored
        }

        // Legacy fallback: raise via AX, then activate the whole app. This
        // brings every window of the app forward — what we're trying to avoid
        // — but it's the only thing that works when CGWindowID lookup fails.
        let raised = Self.raise(element, asking(pid))

        if let runningApp = NSRunningApplication(processIdentifier: pid) {
            DispatchQueue.main.async {
                runningApp.unhide()
                runningApp.activateTransferringFrontmost()
            }
        }

        return restored && raised
    }

    /// The WindowServer can show a window without its app's help. The app gets
    /// the rest when it wakes up, without the dock waiting for it.
    private func focusBusyApp(_ window: AppWindow) -> Bool {
        let isMinimized = window.isMinimized
        sendInBackground(to: window) { element in
            (!isMinimized || Self.setMinimized(false, element)) && Self.raise(element) ? .done : .notDone
        }

        let runningApp = NSRunningApplication(processIdentifier: window.processIdentifier)
        if runningApp?.isHidden == true { runningApp?.unhide() }
        if let cgWindowID = window.cgWindowID,
           bringForwardViaSLPS(pid: window.processIdentifier, cgWindowID: cgWindowID) {
            return true
        }
        runningApp?.activateTransferringFrontmost()
        return runningApp != nil
    }

    /// Brings one window forward without asking its app, so also one on another
    /// Space, which Accessibility doesn't list.
    func bringForwardViaSLPS(pid: pid_t, cgWindowID: CGWindowID) -> Bool {
        var psn = ProcessSerialNumber()
        guard GetProcessForPID(pid, &psn) == noErr else { return false }

        let result = _SLPSSetFrontProcessWithOptions(&psn, cgWindowID, SLPSMode.userGenerated.rawValue)
        guard result == .success else { return false }

        // Synthetic event handshake — without this the window comes up but
        // keyboard input still routes to the previous app.
        slpsMakeKeyWindow(psn: &psn, windowID: cgWindowID)
        return true
    }

    @discardableResult
    func minimize(_ window: AppWindow) -> Bool {
        guard PermissionsService.shared.accessibility == .granted else {
            PermissionsService.shared.presentPermissionAlert(for: .accessibility, actionTitle: "minimize app windows")
            return false
        }

        return act(on: window) { Self.setMinimized(true, $0, $1) ? .done : .notDone }
    }

    @discardableResult
    func close(_ window: AppWindow) -> Bool {
        guard PermissionsService.shared.accessibility == .granted else {
            PermissionsService.shared.presentPermissionAlert(for: .accessibility, actionTitle: "close app windows")
            return false
        }

        return act(on: window) { Self.close($0, $1) }
    }

    /// Presses the window's green zoom button via AX. Mirrors what the user
    /// would get clicking the title-bar button or selecting Window > Zoom —
    /// macOS handles the toggle between user-set size and visibleFrame fit.
    @discardableResult
    func zoom(_ window: AppWindow) -> Bool {
        guard PermissionsService.shared.accessibility == .granted else {
            PermissionsService.shared.presentPermissionAlert(for: .accessibility, actionTitle: "zoom app windows")
            return false
        }

        guard case .ready(let element) = reach(window) else { return false }
        return Self.press(kAXZoomButtonAttribute as CFString, of: element, asking(window.processIdentifier)) == .done
    }

    /// Resize-and-move via AX. No permission alert: callers (background
    /// services) want a silent failure when permission is missing.
    ///
    /// Also true when the app got stuck on the way and does the rest when it
    /// wakes up.
    @discardableResult
    func resize(_ window: AppWindow, to frame: CGRect) -> Bool {
        guard PermissionsService.shared.accessibility == .granted else { return false }

        var origin = frame.origin
        var size = frame.size
        guard let positionValue = AXValueCreate(.cgPoint, &origin),
              let sizeValue = AXValueCreate(.cgSize, &size)
        else { return false }

        let pid = window.processIdentifier
        guard case .ready(let element) = reach(window) else { return false }
        // Shrink before moving so a maximized window can fit at its new origin.
        // Moving first can be clamped to the screen edge, leaving the gap on
        // the opposite side after the size change. Reapply the size afterward
        // because the source screen can constrain a cross-display expansion.
        var steps = [
            AttributeChange(element: element, attribute: kAXSizeAttribute as CFString, value: sizeValue),
            AttributeChange(element: element, attribute: kAXPositionAttribute as CFString, value: positionValue),
            AttributeChange(element: element, attribute: kAXSizeAttribute as CFString, value: sizeValue),
        ]
        // Enhanced UI animates AX frame changes. A following position write
        // can then see the old, full-width frame and get clamped to its edge.
        // Disable it only for this transaction and restore the app's setting.
        let application = AXUIElementCreateApplication(pid)
        var enhancedUIValue: CFTypeRef?
        if ask(pid, { AXUIElementCopyAttributeValue(application, axEnhancedUIAttribute, &enhancedUIValue) }) == .success,
           (enhancedUIValue as? Bool) == true {
            steps.insert(AttributeChange(element: application, attribute: axEnhancedUIAttribute, value: kCFBooleanFalse), at: 0)
            steps.append(AttributeChange(element: application, attribute: axEnhancedUIAttribute, value: kCFBooleanTrue))
        }

        var isDone = true
        let rest = AppRequests.sendInOrder(steps, isStuck: { isStuck(pid) }) { step in
            let error = ask(pid, step.send)
            guard error != .success else { return }
            if step.attribute == axEnhancedUIAttribute {
                Self.logger.error("Failed to change AXEnhancedUserInterface for pid \(pid, privacy: .public): AXError \(error.rawValue, privacy: .public)")
            } else {
                isDone = false
            }
        }
        if !rest.isEmpty {
            sendInBackground(to: window) { _ in
                rest.map { $0.send() }.allSatisfy { $0 == .success } ? .done : .notDone
            }
        }
        return isDone || isStuck(pid)
    }

    private enum Reachability {
        case ready(AXUIElement)
        /// The app didn't answer in time.
        case busy
        case gone
    }

    /// Returns a live `AXUIElement` for the window's logical identity. Probes
    /// the cached element with a cheap position read; if it is no longer
    /// valid, re-reads the app and tries to relocate the same window by
    /// `cgWindowID` (the only stable cross-element identifier we keep).
    /// Skipping this lets stale element pointers silently no-op
    /// `focus`/`minimize`/`close`/`resize`.
    private func reach(_ window: AppWindow) -> Reachability {
        let pid = window.processIdentifier
        // It may have recovered since. Only an answer to a read can tell.
        if isStuck(pid) { requestRead(of: pid, WindowReadRequest(isFull: true), .now) }

        var value: CFTypeRef?
        switch ask(pid, { AXUIElementCopyAttributeValue(window.element, kAXPositionAttribute as CFString, &value) }) {
        case .success: return .ready(window.element)
        case .cannotComplete: return .busy
        default: break
        }

        guard let cgID = window.cgWindowID,
              let app = NSRunningApplication(processIdentifier: pid) else { return .gone }
        guard let read = AXWindowReader.read(WindowReadJob(app: app, request: WindowReadRequest(isFull: true)))?.windows else {
            markStuck(pid)
            return .busy
        }

        readSchedules[pid]?.listChanged()
        setWindows(WindowListRules.merge(windows, read: read) { $0.processIdentifier == pid })
        guard let match = windows.first(where: { $0.processIdentifier == pid && $0.cgWindowID == cgID }) else {
            return .gone
        }
        return .ready(match.element)
    }

    private func isStuck(_ pid: pid_t) -> Bool {
        readSchedules[pid]?.isStuck == true
    }

    private func markStuck(_ pid: pid_t) {
        readSchedules[pid, default: WindowReadSchedule()].callTimedOut()
        requestRead(of: pid, WindowReadRequest(isFull: true), .now)
    }

    /// For calls on the main thread, where the dock stands still until the app
    /// answers. One that timed out isn't asked again before it answers a read
    /// in the background.
    private func ask(_ pid: pid_t, _ call: () -> AXError) -> AXError {
        guard !isStuck(pid) else { return .cannotComplete }
        var patience = AppPatience(timeout: TimeInterval(Self.messagingTimeout))
        let error = patience.call(call)
        if patience.isExhausted { markStuck(pid) }
        return error
    }

    /// Makes one Accessibility call, or decides not to.
    private typealias Caller = (() -> AXError) -> AXError

    private func asking(_ pid: pid_t) -> Caller {
        { self.ask(pid, $0) }
    }

    /// Does `action` right away, or in the background if the app isn't
    /// answering. True only when it worked right away.
    private func act(
        on window: AppWindow,
        _ action: @escaping @Sendable (AXUIElement, Caller) -> AppRequests.Outcome
    ) -> Bool {
        switch reach(window) {
        case .ready(let element):
            let outcome = action(element, asking(window.processIdentifier))
            guard outcome == .notDone, isStuck(window.processIdentifier) else { return outcome == .done }
        case .busy:
            break
        case .gone:
            return false
        }
        sendInBackground(to: window) { action($0, { $0() }) }
        return false
    }

    /// For an app that isn't answering: tries a few times in the background,
    /// which takes a few seconds at most.
    private func sendInBackground(
        to window: AppWindow,
        _ action: @escaping @Sendable (AXUIElement) -> AppRequests.Outcome
    ) {
        let id = window.id
        let queue = requestQueues[window.processIdentifier]
            ?? DispatchQueue(label: "Doca.WindowRegistry.requests", target: Self.accessibilityQueue)
        requestQueues[window.processIdentifier] = queue
        queue.async {
            AppRequests.keepTrying(4) { action(id.element) }
        }
    }

    nonisolated private static func setMinimized(
        _ minimized: Bool,
        _ element: AXUIElement,
        _ ask: Caller = { $0() }
    ) -> Bool {
        ask {
            AXUIElementSetAttributeValue(
                element,
                kAXMinimizedAttribute as CFString,
                minimized ? kCFBooleanTrue : kCFBooleanFalse
            )
        } == .success
    }

    nonisolated private static func raise(_ element: AXUIElement, _ ask: Caller = { $0() }) -> Bool {
        ask { AXUIElementPerformAction(element, kAXRaiseAction as CFString) } == .success
    }

    nonisolated private static func close(_ element: AXUIElement, _ ask: Caller) -> AppRequests.Outcome {
        // Few windows have this action. Without checking, silence could mean a
        // refusal that is still to come or a window that is already closing.
        var actions: CFArray?
        if ask({ AXUIElementCopyActionNames(element, &actions) }) == .success,
           (actions as? [String])?.contains(axCloseAction as String) == true {
            let outcome = perform(axCloseAction, on: element, ask)
            guard outcome == .notDone else { return outcome }
        }
        return press(kAXCloseButtonAttribute as CFString, of: element, ask)
    }

    nonisolated private static func press(
        _ button: CFString,
        of windowElement: AXUIElement,
        _ ask: Caller
    ) -> AppRequests.Outcome {
        var value: CFTypeRef?
        guard ask({ AXUIElementCopyAttributeValue(windowElement, button, &value) }) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return .notDone
        }
        return perform(kAXPressAction as CFString, on: value as! AXUIElement, ask)
    }

    /// For actions that do something again each time they are asked for.
    nonisolated private static func perform(
        _ action: CFString,
        on element: AXUIElement,
        _ ask: Caller
    ) -> AppRequests.Outcome {
        switch ask({ AXUIElementPerformAction(element, action) }) {
        case .success: .done
        case .cannotComplete: .unanswered
        default: .notDone
        }
    }

    // MARK: - Observation lifecycle

    private func startObservingIfNeeded() {
        guard !observationsActive else { return }
        observationsActive = true

        subscribeToWorkspaceLifecycle()
        let apps = currentRegularApps()
        for app in apps {
            follow(app)
        }
    }

    private func stopObserving() {
        guard observationsActive else { return }
        observationsActive = false

        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        for (_, observer) in applicationObservers {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(observer),
                .commonModes
            )
        }
        applicationObservers.removeAll()
        for pid in Array(registrations.keys) { registrations[pid]?.cancel() }

        screenCaptureReconciliationTask?.cancel()
        pendingReads.removeAll()
        // Kept, not removed, so reads still on their way are recognized as old.
        for pid in Array(readSchedules.keys) { readSchedules[pid]?.cancel() }
        setWindows([])
    }

    private func subscribeToWorkspaceLifecycle() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            center.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                self?.handleAppLaunched(notification)
            },
            center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.follow(app)
            },
            center.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                self?.handleAppTerminated(notification)
            },
            center.addObserver(
                forName: NSWorkspace.didHideApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
                self?.removeWindows(for: pid)
            },
            center.addObserver(
                forName: NSWorkspace.didUnhideApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.follow(app)
                self?.requestRead(of: app.processIdentifier, WindowReadRequest(isFull: true, checksForMissingWindows: true), .now)
            },
            // AX's view of windows can drift after a Space switch — windows on
            // the now-inactive Space sometimes get hidden/shown inconsistently.
            // Re-snapshot so MRU and visibility reflect the new Space.
            center.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.readAllApps()
            },
        ]
    }

    private func handleAppLaunched(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        follow(app)
    }

    private func handleAppTerminated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        forget(app.processIdentifier)
        registrations[app.processIdentifier] = nil
        readSchedules[app.processIdentifier] = nil
        requestQueues[app.processIdentifier] = nil
    }

    /// Call when an app gained or lost its Dock icon, which some do while they
    /// run.
    func dockPresenceChanged(of app: NSRunningApplication) {
        if !app.isTerminated, shouldTrack(app) {
            follow(app)
        } else {
            forget(app.processIdentifier)
        }
    }

    private func currentRegularApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter(shouldTrack)
    }

    private func shouldTrack(_ app: NSRunningApplication) -> Bool {
        guard app.activationPolicy == .regular else { return false }
        if let bundleId = app.bundleIdentifier {
            if filteredBundleIdentifiers.contains(bundleId) { return false }
            // Docky itself is invisible to every Docky-owned surface
            // (dock tiles, window switcher). Excluded by bundle ID so
            // running the app as a debug helper from Xcode is filtered
            // out too.
            if bundleId == Bundle.main.bundleIdentifier { return false }
        }
        return true
    }

    // MARK: - Per-app AX observer

    /// Listens to `app` and then reads its windows, so nothing that happens in
    /// between is missed. Call it whenever something happens to an app, because
    /// one that didn't answer in time has to be asked again.
    private func follow(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard observationsActive, pid > 0, shouldTrack(app) else { return }

        if applicationObservers[pid] == nil {
            var observer: AXObserver?
            let createStatus = AXObserverCreate(pid, axObserverCallback, &observer)
            guard createStatus == .success, let observer else {
                requestRead(of: pid, WindowReadRequest(isFull: true, checksForMissingWindows: true), .now)
                return
            }

            applicationObservers[pid] = observer
            CFRunLoopAddSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(observer),
                .commonModes
            )
        }
        perform(registrations[pid, default: RegistrationSchedule()].request(), for: pid)
    }

    private func perform(_ step: RegistrationSchedule.Step, for pid: pid_t) {
        switch step {
        case .none:
            break
        case .wait(let delay, let ticket):
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let step = self.registrations[pid]?.waitEnded(ticket: ticket) else { return }
                self.perform(step, for: pid)
            }
        case .register(let ticket):
            register(pid, ticket: ticket)
        }
    }

    /// Registering asks the app once per notification, so it can't happen on
    /// the main thread.
    private func register(_ pid: pid_t, ticket: Int) {
        guard let observer = applicationObservers[pid] else { return }
        let registration = ObserverRegistration(
            observer: observer,
            pid: pid,
            context: Unmanaged.passUnretained(self).toOpaque()
        )
        Self.accessibilityQueue.async { [weak self] in
            let succeeded = registration.register()
            DispatchQueue.main.async {
                guard let self,
                      let outcome = self.registrations[pid]?.finish(ticket: ticket, succeeded: succeeded) else { return }
                if outcome.readsWindows {
                    self.requestRead(of: pid, WindowReadRequest(isFull: true, checksForMissingWindows: true), .now)
                }
                self.perform(outcome.next, for: pid)
            }
        }
    }

    private func forget(_ pid: pid_t) {
        removeObserver(for: pid)
        removeWindows(for: pid)
    }

    private func removeObserver(for pid: pid_t) {
        registrations[pid]?.cancel()
        guard let observer = applicationObservers.removeValue(forKey: pid) else {
            return
        }
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .commonModes
        )
    }

    private func pid(for observer: AXObserver) -> pid_t? {
        applicationObservers.first(where: { $0.value === observer })?.key
    }

    fileprivate func handleNotification(
        observer: AXObserver,
        element: AXUIElement,
        notificationName: CFString
    ) {
        guard let pid = pid(for: observer) else { return }
        let name = notificationName as String
        let id = WindowID(element: element)
        let isKnown = windows.contains { $0.id == id }

        switch name {
        case kAXFocusedWindowChangedNotification,
             kAXMainWindowChangedNotification:
            // Per-window MRU: the notification's element IS the now-focused
            // window. Move just that one to the front; the app's other
            // windows stay where they were in the global list.
            let moment = focusOrder.nextMoment()
            if isKnown {
                setWindows(movingToFront(id, at: moment, in: windows))
            } else {
                requestRead(of: pid, WindowReadRequest(focus: .init(target: .window(id), moment: moment)), .now)
            }

        case kAXApplicationActivatedNotification,
             kAXApplicationShownNotification:
            // App-level signal — ask for the currently focused window and
            // move only that one (not the app's whole block).
            let moment = focusOrder.nextMoment()
            requestRead(of: pid, WindowReadRequest(focus: .init(target: .ask, moment: moment)), .now)

        case kAXWindowCreatedNotification,
             kAXWindowMiniaturizedNotification,
             kAXWindowDeminiaturizedNotification:
            // These can fire for background apps (e.g., "open in new window"
            // from a notification). Don't bump — just refresh in place.
            requestRead(of: pid, WindowReadRequest(isFull: true, checksForMissingWindows: true), .now)

        case kAXWindowMovedNotification,
             kAXWindowResizedNotification:
            // Dragging sends dozens of these a second.
            requestRead(
                of: pid,
                isKnown
                    ? WindowReadRequest(changed: [id])
                    : WindowReadRequest(isFull: true, checksForMissingWindows: true),
                .soon
            )

        case kAXTitleChangedNotification:
            // Title-changed can fire for non-window elements (menu items,
            // sheets); ignore unless we know the window.
            guard isKnown else { return }
            requestRead(of: pid, WindowReadRequest(changed: [id]), .soon)

        case kAXApplicationHiddenNotification:
            removeWindows(for: pid)

        case kAXUIElementDestroyedNotification:
            if isKnown {
                readSchedules[pid]?.listChanged()
                setWindows(windows.filter { $0.id != id })
            } else {
                // Element pointer mismatch can happen for some apps — fall back
                // to a per-app read to keep state correct.
                requestRead(of: pid, WindowReadRequest(isFull: true, checksForMissingWindows: true), .soon)
            }

        default:
            break
        }
    }

    // MARK: - Background reads

    private func requestRead(
        of pid: pid_t,
        _ request: WindowReadRequest,
        _ urgency: WindowReadSchedule.Urgency
    ) {
        guard observationsActive, pid > 0 else { return }
        pendingReads[pid, default: WindowReadRequest()].add(request)
        perform(readSchedules[pid, default: WindowReadSchedule()].request(urgency), for: pid)
    }

    private func perform(_ step: WindowReadSchedule.Step, for pid: pid_t) {
        switch step {
        case .none:
            break
        case .wait(let delay, let ticket):
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let step = self.readSchedules[pid]?.waitEnded(ticket: ticket) else { return }
                self.perform(step, for: pid)
            }
        case .read(let ticket):
            startRead(of: pid, ticket: ticket)
        }
    }

    private func startRead(of pid: pid_t, ticket: Int) {
        guard let app = NSRunningApplication(processIdentifier: pid), shouldTrack(app) else {
            removeWindows(for: pid)
            return
        }

        let request = pendingReads.removeValue(forKey: pid) ?? WindowReadRequest()
        let job = WindowReadJob(
            app: app,
            request: request,
            changedWindows: windows.filter { request.changed.contains($0.id) }
        )
        Self.accessibilityQueue.async { [weak self] in
            let result = AXWindowReader.read(job)
            DispatchQueue.main.async {
                self?.finishRead(job, ticket: ticket, result: result)
            }
        }
    }

    private func finishRead(_ job: WindowReadJob, ticket: Int, result: WindowReadResult?) {
        let pid = job.processIdentifier
        switch readSchedules[pid]?.finish(ticket: ticket, failed: result == nil) {
        case .apply(let next):
            if let result { apply(result, of: job) }
            perform(next, for: pid)
        case .discard(let next):
            // Ask the same again, together with whatever came up meanwhile.
            var request = job.request
            if let newer = pendingReads[pid] { request.add(newer) }
            pendingReads[pid] = request
            perform(next, for: pid)
        case .ignore, nil:
            break
        }
    }

    private func apply(_ result: WindowReadResult, of job: WindowReadJob) {
        let pid = job.processIdentifier
        var next: [AppWindow]
        if let read = result.windows {
            next = WindowListRules.merge(windows, read: read) { $0.processIdentifier == pid }
        } else {
            next = WindowListRules.patch(windows, with: result.changedWindows)
        }

        if let focused = result.focused, let moment = job.request.focus?.moment {
            // Some apps hand out a different element for the same window, so
            // fall back to the system's window number.
            let match = next.first { $0.id == focused.id } ?? next.first {
                $0.processIdentifier == pid && $0.cgWindowID != nil && $0.cgWindowID == focused.cgWindowID
            }
            if let match {
                next = movingToFront(match.id, at: moment, in: next)
            } else if result.windows == nil {
                // A window we haven't seen yet. Look for it once.
                requestRead(
                    of: pid,
                    WindowReadRequest(
                        isFull: true,
                        checksForMissingWindows: true,
                        focus: .init(target: .window(focused.id), moment: moment)
                    ),
                    .now
                )
            }
        }

        setWindows(next)
        if job.request.checksForMissingWindows { scheduleScreenCaptureReconciliation() }
    }

    // MARK: - Snapshot mutation

    /// Every change goes through here, so the list is published once per
    /// change and only when something is different.
    private func setWindows(_ next: [AppWindow]) {
        guard next != windows else { return }
        minimizeOrder.update(minimized: next.filter(\.isMinimized).map(\.id))
        focusOrder.forget(except: Set(next.map(\.id)))
        windows = next
    }

    private func movingToFront(_ id: WindowID, at moment: Int, in list: [AppWindow]) -> [AppWindow] {
        let order = focusOrder.focus(id, at: moment, in: list.map(\.id))
        let byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { byID[$0] }
    }

    private func readAllApps() {
        let apps = currentRegularApps()
        let pids = Set(apps.map(\.processIdentifier))
        setWindows(windows.filter { pids.contains($0.processIdentifier) })
        for app in apps {
            follow(app)
            requestRead(of: app.processIdentifier, WindowReadRequest(isFull: true), .now)
        }
    }

    /// The windows known for `pid`. Also has them read again, because moving
    /// into full screen isn't always announced; `windows` is published if that
    /// finds a difference.
    func liveWindows(for pid: pid_t) -> [AppWindow] {
        requestRead(of: pid, WindowReadRequest(isFull: true), .soon)
        return windows.filter { $0.processIdentifier == pid }
    }

    private func removeWindows(for pid: pid_t) {
        readSchedules[pid]?.cancel()
        pendingReads[pid] = nil
        setWindows(windows.filter { $0.processIdentifier != pid })
    }

    // MARK: - ScreenCaptureKit reconciliation

    /// Debounced follow-up that compares the registry's on-screen windows
    /// against ScreenCaptureKit's view. When SCK reports more on-screen
    /// windows for a PID than the registry knows about, we re-enumerate
    /// AX for that PID — usually catching a window AX hadn't yet
    /// surfaced, with Phase 1's title/geometry fallback closing the gap
    /// for AX entries that lack a direct CGWindowID.
    ///
    /// The cancel/replace loop coalesces bursts of AX notifications into
    /// a single SCK round-trip, and the work itself is idempotent: if
    /// the second AX pass still falls short, we exit silently rather
    /// than scheduling another retry.
    private func scheduleScreenCaptureReconciliation() {
        guard PermissionsService.shared.screenCapture == .granted else { return }
        screenCaptureReconciliationTask?.cancel()
        screenCaptureReconciliationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard let self, !Task.isCancelled else { return }
            await self.reconcileWithScreenCapture()
        }
    }

    @MainActor
    private func reconcileWithScreenCapture() async {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
        } catch {
            return
        }
        guard observationsActive, !Task.isCancelled else { return }

        var scWindowsByPID: [pid_t: Int] = [:]
        for window in content.windows {
            guard let app = window.owningApplication else { continue }
            scWindowsByPID[pid_t(app.processID), default: 0] += 1
        }

        var registryOnScreenByPID: [pid_t: Int] = [:]
        for window in windows where !window.isMinimized {
            registryOnScreenByPID[window.processIdentifier, default: 0] += 1
        }

        for (pid, scCount) in scWindowsByPID {
            let registryCount = registryOnScreenByPID[pid, default: 0]
            guard scCount > registryCount,
                  let app = NSRunningApplication(processIdentifier: pid), shouldTrack(app) else { continue }
            // Without `checksForMissingWindows`, to avoid looping on a PID whose
            // AX layer truly doesn't expose the window SCK sees.
            requestRead(of: pid, WindowReadRequest(isFull: true), .soon)
        }
    }
}

/// One step of a change to a window. `AXUIElement` and the values are
/// immutable, so any thread may send it.
private nonisolated struct AttributeChange: @unchecked Sendable {
    let element: AXUIElement
    let attribute: CFString
    let value: CFTypeRef

    func send() -> AXError {
        AXUIElementSetAttributeValue(element, attribute, value)
    }
}

// MARK: - Background reader

private nonisolated struct WindowReadRequest: Sendable {
    struct Focus: Sendable {
        enum Target: Sendable {
            case ask
            case window(WindowID)
        }

        var target: Target
        var moment: Int
    }

    /// Read every window of the app, not only the ones in `changed`.
    var isFull = false
    /// Compare with ScreenCaptureKit afterwards.
    var checksForMissingWindows = false
    /// Windows that moved, resized or changed title.
    var changed: Set<WindowID> = []
    var focus: Focus?

    mutating func add(_ newer: WindowReadRequest) {
        isFull = isFull || newer.isFull
        checksForMissingWindows = checksForMissingWindows || newer.checksForMissingWindows
        changed.formUnion(newer.changed)
        focus = newer.focus ?? focus
    }
}

/// Everything a read needs, so it never touches the registry.
private nonisolated struct WindowReadJob: Sendable {
    let processIdentifier: pid_t
    let bundleIdentifier: String
    let displayName: String
    let request: WindowReadRequest
    let changedWindows: [AppWindow]

    init(app: NSRunningApplication, request: WindowReadRequest, changedWindows: [AppWindow] = []) {
        processIdentifier = app.processIdentifier
        bundleIdentifier = app.bundleIdentifier ?? "pid:\(app.processIdentifier)"
        displayName = app.localizedName ?? bundleIdentifier
        self.request = request
        self.changedWindows = changedWindows
    }
}

private nonisolated struct WindowReadResult: Sendable {
    /// Every window of the app, or nil when only some were read.
    var windows: [AppWindow]?
    var changedWindows: [AppWindow] = []
    var focused: (id: WindowID, cgWindowID: CGWindowID?)?
}

/// `AXObserver` may be used from any thread; only its run loop source is tied
/// to the main one.
private nonisolated struct ObserverRegistration: @unchecked Sendable {
    let observer: AXObserver
    let pid: pid_t
    let context: UnsafeMutableRawPointer

    /// False when the app didn't answer. Safe to repeat.
    func register() -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        let notifications = [
            kAXWindowCreatedNotification,
            kAXUIElementDestroyedNotification,
            kAXWindowMovedNotification,
            kAXWindowResizedNotification,
            kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification,
            kAXTitleChangedNotification,
            kAXFocusedWindowChangedNotification,
            kAXMainWindowChangedNotification,
            kAXApplicationActivatedNotification,
            kAXApplicationHiddenNotification,
            kAXApplicationShownNotification,
        ]
        for name in notifications
        where AXObserverAddNotification(observer, appElement, name as CFString, context) == .cannotComplete {
            return false
        }
        return true
    }
}

private nonisolated extension AppPatience {
    mutating func call(_ body: () -> AXError) -> AXError {
        ask(isIncomplete: { $0 == .cannotComplete }, body) ?? .cannotComplete
    }
}

/// Reads windows through Accessibility, blocking until the app answers or a
/// call times out.
private nonisolated struct AXWindowReader {
    private var patience = AppPatience(timeout: TimeInterval(WindowRegistry.messagingTimeout))
    private var serverWindows: [[String: Any]]?

    /// Nil when the app didn't answer, which is not the same as no windows.
    static func read(_ job: WindowReadJob) -> WindowReadResult? {
        var reader = AXWindowReader()
        let result = reader.run(job)
        return reader.patience.isExhausted ? nil : result
    }

    private mutating func run(_ job: WindowReadJob) -> WindowReadResult? {
        let appElement = AXUIElementCreateApplication(job.processIdentifier)
        var result = WindowReadResult()
        var readsAllWindows = job.request.isFull

        switch job.request.focus?.target {
        case .ask:
            if let focused = elementAttribute(kAXFocusedWindowAttribute as CFString, of: appElement) {
                result.focused = (WindowID(element: focused), systemWindowID(of: focused))
            } else {
                // No focused window reported — refresh in place so we at least
                // pick up state changes (hide/unhide, fresh windows).
                readsAllWindows = true
            }
        case .window(let id):
            result.focused = (id, systemWindowID(of: id.element))
        case nil:
            break
        }

        if readsAllWindows {
            guard let windows = allWindows(of: appElement, job: job) else { return nil }
            result.windows = windows
        } else {
            for window in job.changedWindows {
                if let updated = updatedDetails(of: window) { result.changedWindows.append(updated) }
            }
        }
        return result
    }

    private mutating func allWindows(of appElement: AXUIElement, job: WindowReadJob) -> [AppWindow]? {
        var rawWindows: CFArray?
        let status = patience.call {
            AXUIElementCopyAttributeValues(appElement, kAXWindowsAttribute as CFString, 0, 256, &rawWindows)
        }
        switch status {
        case .success: break
        case .cannotComplete, .failure, .apiDisabled, .invalidUIElement: return nil
        default: return []
        }

        var seen = Set<WindowID>()
        var result: [AppWindow] = []
        for element in rawWindows as? [AXUIElement] ?? []
        where stringAttribute(kAXRoleAttribute as CFString, of: element) == kAXWindowRole as String {
            guard seen.insert(WindowID(element: element)).inserted else { continue }
            let window = makeAppWindow(
                element: element,
                bundleIdentifier: job.bundleIdentifier,
                processIdentifier: job.processIdentifier,
                appDisplayName: job.displayName
            )
            guard passesAppDiscriminator(window: window, element: element) else { continue }
            result.append(window)
        }
        return result
    }

    /// Title and frame only. Nil when the window is gone.
    private mutating func updatedDetails(of window: AppWindow) -> AppWindow? {
        let title = stringAttribute(kAXTitleAttribute as CFString, of: window.element)
        let frame = frameAttribute(of: window.element)
        guard title != nil || frame != nil else { return nil }
        return window.with(title: title, frame: frame)
    }

    /// Per-bundle filters that strip AX entries known to be false
    /// positives for specific apps — menu-bar shadows, scratch popups,
    /// invisible launcher panels. The whitelist is kept narrow on
    /// purpose: each rule should be backed by a real, repeatable bug.
    /// Returns `true` when the candidate looks legit for that app.
    private mutating func passesAppDiscriminator(window: AppWindow, element: AXUIElement) -> Bool {
        let trimmedTitle = window.windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let bundleID = window.bundleIdentifier
        let frame = window.frame

        // Steam emits AX "windows" for its in-app overlay shadows that
        // carry no title and dwarf the actual game window. The real
        // game/library windows always have a title.
        if bundleID == "com.valvesoftware.steam" {
            if trimmedTitle.isEmpty || trimmedTitle == window.appDisplayName {
                return false
            }
        }

        // Firefox briefly exposes a thin AX panel under the main window
        // when popovers open; height is the easiest reliable signal.
        if bundleID == "org.mozilla.firefox" || bundleID.hasPrefix("org.mozilla.") {
            if let frame, frame.height < 300 {
                return false
            }
        }

        // JetBrains IDEs back floating helper panels with AX windows
        // (find-in-files, scratch tool windows). The main editor window
        // has no AX subrole; helpers carry `AXFloatingWindow` or
        // `AXSystemFloatingWindow`. Drop those so the switcher only
        // shows real editor frames.
        if bundleID.hasPrefix("com.jetbrains.") {
            if let subrole = stringAttribute(kAXSubroleAttribute as CFString, of: element),
               subrole == kAXFloatingWindowSubrole as String
                || subrole == kAXSystemFloatingWindowSubrole as String {
                return false
            }
        }

        return true
    }

    private mutating func makeAppWindow(
        element: AXUIElement,
        bundleIdentifier: String,
        processIdentifier: pid_t,
        appDisplayName: String
    ) -> AppWindow {
        let title = stringAttribute(kAXTitleAttribute as CFString, of: element)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = (title?.isEmpty ?? true) ? appDisplayName : (title ?? appDisplayName)
        let isMinimized = boolAttribute(kAXMinimizedAttribute as CFString, of: element) ?? false
        let windowNumber = intAttribute(axWindowNumberAttribute, of: element)
        let frame = frameAttribute(of: element)
        let cgWindowID = cgWindowID(
            of: element,
            processIdentifier: processIdentifier,
            title: resolvedTitle,
            frame: frame
        )

        return AppWindow(
            element: element,
            bundleIdentifier: bundleIdentifier,
            processIdentifier: processIdentifier,
            appDisplayName: appDisplayName,
            windowTitle: resolvedTitle,
            isMinimized: isMinimized,
            windowNumber: windowNumber,
            cgWindowID: cgWindowID,
            frame: frame
        )
    }

    // MARK: - AX attribute helpers

    private mutating func systemWindowID(of element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard patience.call({ _AXUIElementGetWindow(element, &id) }) == .success, id != 0 else { return nil }
        return id
    }

    private mutating func elementAttribute(_ attribute: CFString, of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard patience.call({ AXUIElementCopyAttributeValue(element, attribute, &value) }) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private mutating func stringAttribute(_ attribute: CFString, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard patience.call({ AXUIElementCopyAttributeValue(element, attribute, &value) }) == .success else {
            return nil
        }
        return value as? String
    }

    private mutating func boolAttribute(_ attribute: CFString, of element: AXUIElement) -> Bool? {
        var value: CFTypeRef?
        guard patience.call({ AXUIElementCopyAttributeValue(element, attribute, &value) }) == .success else {
            return nil
        }
        return (value as? NSNumber)?.boolValue
    }

    private mutating func intAttribute(_ attribute: CFString, of element: AXUIElement) -> Int? {
        var value: CFTypeRef?
        guard patience.call({ AXUIElementCopyAttributeValue(element, attribute, &value) }) == .success else {
            return nil
        }
        return (value as? NSNumber)?.intValue
    }

    /// Resolves an AX window's CGWindowID. The private `_AXUIElementGetWindow`
    /// is the fast path. When that fails (Adobe, Electron helpers, some
    /// JetBrains windows) we walk the WindowServer's window list for the
    /// owning PID and match heuristically. Three tiers, most-confident
    /// first, so we never elevate a guess over a known good answer:
    ///
    ///  1. Exact title equality.
    ///  2. Geometry tolerance — same origin and size within 2pt. Catches
    ///     untitled documents/popovers that the AX layer reports without
    ///     a name.
    ///  3. Case-insensitive substring overlap on the title, either
    ///     direction. Last resort because Chrome's "Page Title - Google
    ///     Chrome" vs CG's "Page Title" pattern depends on app behavior.
    ///
    /// Geometry comparison happens against `frame` (the AX-reported frame)
    /// so callers must pass the trimmed value, not the raw AX read.
    private mutating func cgWindowID(
        of element: AXUIElement,
        processIdentifier: pid_t,
        title: String,
        frame: CGRect?
    ) -> CGWindowID? {
        if let id = systemWindowID(of: element) { return id }
        return cgWindowIDByHeuristic(
            processIdentifier: processIdentifier,
            title: title,
            frame: frame
        )
    }

    private mutating func cgWindowIDByHeuristic(
        processIdentifier: pid_t,
        title: String,
        frame: CGRect?
    ) -> CGWindowID? {
        let listOptions: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let descriptions = serverWindows
            ?? CGWindowListCopyWindowInfo(listOptions, kCGNullWindowID) as? [[String: Any]] ?? []
        serverWindows = descriptions
        let appEntries = descriptions.filter { entry in
            (entry[kCGWindowOwnerPID as String] as? pid_t) == processIdentifier
        }
        guard !appEntries.isEmpty else { return nil }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty,
           let match = appEntries.first(where: {
               ($0[kCGWindowName as String] as? String) == trimmedTitle
           }),
           let id = match[kCGWindowNumber as String] as? CGWindowID {
            return id
        }

        if let frame {
            for entry in appEntries {
                guard let boundsDict = entry[kCGWindowBounds as String] as? [String: Any] else { continue }
                let cgFrame = CGRect(
                    x: (boundsDict["X"] as? CGFloat) ?? 0,
                    y: (boundsDict["Y"] as? CGFloat) ?? 0,
                    width: (boundsDict["Width"] as? CGFloat) ?? 0,
                    height: (boundsDict["Height"] as? CGFloat) ?? 0
                )
                if abs(cgFrame.origin.x - frame.origin.x) < 2,
                   abs(cgFrame.origin.y - frame.origin.y) < 2,
                   abs(cgFrame.size.width - frame.size.width) < 2,
                   abs(cgFrame.size.height - frame.size.height) < 2,
                   let id = entry[kCGWindowNumber as String] as? CGWindowID {
                    return id
                }
            }
        }

        if !trimmedTitle.isEmpty {
            let lowered = trimmedTitle.lowercased()
            for entry in appEntries {
                guard let cgTitle = entry[kCGWindowName as String] as? String,
                      !cgTitle.isEmpty else { continue }
                let loweredCG = cgTitle.lowercased()
                if loweredCG.contains(lowered) || lowered.contains(loweredCG),
                   let id = entry[kCGWindowNumber as String] as? CGWindowID {
                    return id
                }
            }
        }

        return nil
    }

    private mutating func frameAttribute(of element: AXUIElement) -> CGRect? {
        guard let position = pointAttribute(kAXPositionAttribute as CFString, of: element),
              let size = sizeAttribute(kAXSizeAttribute as CFString, of: element) else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }

    private mutating func pointAttribute(_ attribute: CFString, of element: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard patience.call({ AXUIElementCopyAttributeValue(element, attribute, &value) }) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }

        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgPoint else { return nil }

        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else { return nil }
        return point
    }

    private mutating func sizeAttribute(_ attribute: CFString, of element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard patience.call({ AXUIElementCopyAttributeValue(element, attribute, &value) }) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }

        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgSize else { return nil }

        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return size
    }
}

// AXObserver requires a free C function — bounce into the registry singleton.
private func axObserverCallback(
    observer: AXObserver,
    element: AXUIElement,
    notificationName: CFString,
    context: UnsafeMutableRawPointer?
) {
    guard let context else { return }
    let registry = Unmanaged<WindowRegistry>.fromOpaque(context).takeUnretainedValue()
    registry.handleNotification(
        observer: observer,
        element: element,
        notificationName: notificationName
    )
}
