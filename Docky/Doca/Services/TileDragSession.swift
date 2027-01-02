//
//  TileDragSession.swift
//  Doca
//

import AppKit
import Carbon

/// What a tile drag needs from outside SwiftUI: the dock held open, and ways
/// to end when the drag gesture never reports an end. There is one mouse, so
/// every dock shares it.
final class TileDragSession {
    static let shared = TileDragSession()

    /// True from a cancelled drag until the mouse goes down again. The button
    /// is still held after a cancel, and its next move would start a new drag.
    private(set) var isPressSpent = false

    private weak var heldWindow: MainWindow?
    private var onCancel: (() -> Void)?
    private var releaseCheck: Timer?
    private var releasedChecks = 0
    private var mouseDownMonitor: Any?
    private let escapeKey = EscapeHotKey()

    private init() {}

    /// - Parameter onCancel: Called when the drag has to stop without a drop.
    func begin(holding window: MainWindow?, onCancel: @escaping () -> Void) {
        cancel()
        clearSpentPress()
        self.onCancel = onCancel
        heldWindow = window
        window?.beginInteraction()
        startReleaseCheck()
        escapeKey.register { [weak self] in self?.cancel() }
    }

    /// Safe to call more than once: only the first call after `begin` counts.
    func end() {
        onCancel = nil
        releaseCheck?.invalidate()
        releaseCheck = nil
        escapeKey.unregister()
        // A dock that hides would leave while the icon is still on its way to
        // it and the tiles are closing up.
        let window = heldWindow
        heldWindow = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + TileListMotion.duration + 0.05) {
            window?.endInteraction()
        }
    }

    func cancel() {
        guard let onCancel else { return }
        spendPress()
        // `end` runs even if the view that started the drag is gone.
        end()
        onCancel()
    }

    /// The gesture of a cancelled drag reported its end.
    func clearSpentPress() {
        isPressSpent = false
        if let mouseDownMonitor {
            NSEvent.removeMonitor(mouseDownMonitor)
            self.mouseDownMonitor = nil
        }
    }

    private func spendPress() {
        isPressSpent = true
        guard mouseDownMonitor == nil else { return }
        mouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.clearSpentPress()
            return event
        }
    }

    /// SwiftUI reports no end for a gesture whose view went away, or when the
    /// mouse-up goes to another app.
    private func startReleaseCheck() {
        releasedChecks = 0
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkRelease() }
        }
        RunLoop.main.add(timer, forMode: .common)
        releaseCheck = timer
    }

    private func checkRelease() {
        guard NSEvent.pressedMouseButtons & 1 == 0 else {
            releasedChecks = 0
            return
        }
        // The button reads as up before a normal drop's mouse-up arrives, so
        // give the gesture a few checks to end by itself.
        releasedChecks += 1
        guard releasedChecks >= 3 else { return }
        let window = heldWindow
        cancel()
        if let window { sendMissedMouseUp(to: window) }
    }

    /// Without it the gesture keeps waiting for its end and ignores the next
    /// press on another tile.
    private func sendMissedMouseUp(to window: NSWindow) {
        guard let event = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: window.mouseLocationOutsideOfEventStream,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        ) else { return }
        window.sendEvent(event)
    }
}

/// Escape as a system-wide hot key, registered only while a tile is dragged.
/// The dock never becomes the active app, so the key would go to another one,
/// and watching that app's keys takes the Accessibility permission. A hot key
/// does not. If it cannot be registered, Escape does nothing.
private final class EscapeHotKey {
    private static let signature = OSType(0x44434553) // "DCES"

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var onPress: (() -> Void)?

    func register(onPress: @escaping () -> Void) {
        unregister()
        installHandlerIfNeeded()
        self.onPress = onPress
        RegisterEventHotKey(
            UInt32(kVK_Escape),
            0,
            EventHotKeyID(signature: Self.signature, id: 1),
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
    }

    func unregister() {
        onPress = nil
        guard let hotKey else { return }
        UnregisterEventHotKey(hotKey)
        self.hotKey = nil
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            let key = Unmanaged<EscapeHotKey>.fromOpaque(userData).takeUnretainedValue()
            guard status == noErr, hotKeyID.signature == EscapeHotKey.signature else {
                return OSStatus(eventNotHandledErr)
            }
            Task { @MainActor in key.onPress?() }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
    }
}
