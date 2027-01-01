//
//  DockEditorOverlayWindowController.swift
//  Docky
//

import AppKit
import Combine
import SwiftUI

/// Shows the widget gallery next to the dock while the dock is being edited.
final class DockEditorOverlayWindowController: NSWindowController {
    private weak var mainWindow: MainWindow?
    private var cancellables: Set<AnyCancellable> = []
    private let gallery = GalleryModel()
    private var panelScreenFrame: CGRect?

    init(mainWindow: MainWindow) {
        self.mainWindow = mainWindow

        let overlayWindow = DockEditorOverlayWindow()
        let hostingController = NSHostingController(rootView: GalleryOverlayView(model: gallery))
        // The window covers the screen. Its size must not follow the content.
        hostingController.sizingOptions = []
        overlayWindow.contentViewController = hostingController

        super.init(window: overlayWindow)

        observeEditMode()
        observeMainWindow()
        observeSpaceBehavior()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    private func observeEditMode() {
        DockEditModeService.shared.$isActive
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isActive in
                guard let self else { return }
                if isActive {
                    self.presentOverlay()
                } else {
                    self.window?.orderOut(nil)
                }
            }
            .store(in: &cancellables)
    }

    private func observeMainWindow() {
        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: mainWindow)
            .merge(with: NotificationCenter.default.publisher(for: NSWindow.didResizeNotification, object: mainWindow))
            .merge(with: NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification, object: mainWindow))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateFrame()
            }
            .store(in: &cancellables)
    }

    private func observeSpaceBehavior() {
        observeChanges { [weak self] in
            let behavior = DockyPreferences.shared.windowSpaceBehavior
            self?.window?.collectionBehavior = behavior.collectionBehavior(includesFullScreenAuxiliary: false)
        }
        .store(in: &cancellables)
    }

    private func presentOverlay() {
        guard let window, let mainWindow, isDockBeingEdited(mainWindow) else {
            return
        }

        gallery.open()
        // The panel matches a dock that is always light or always dark.
        window.appearance = switch DocaPreferences.shared.dockTone {
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        case .automatic, .clear: nil
        }
        updateFrame()
        window.makeKeyAndOrderFront(nil)
        mainWindow.orderFrontRegardless()
    }

    /// With a dock on every display, only the one under the pointer, where
    /// editing was started, opens a gallery.
    private func isDockBeingEdited(_ dock: MainWindow) -> Bool {
        let docks = NSApp.windows.filter { $0 is MainWindow && $0.isVisible }
        guard docks.count > 1 else { return true }
        let pointer = NSEvent.mouseLocation
        let target = docks.first { $0.screen?.frame.contains(pointer) == true } ?? docks.first
        return target === dock
    }

    private func updateFrame() {
        guard let window, let screen = mainWindow?.screen ?? NSScreen.main else {
            return
        }

        let overlay = screen.frame
        let dock = mainWindow?.frame.intersection(overlay) ?? .null
        let panel = GalleryPanelPlacement.frame(
            dock: dock,
            visible: screen.visibleFrame,
            current: window.isVisible ? panelScreenFrame : nil
        )
        panelScreenFrame = panel
        gallery.panelFrame = Self.flip(panel, in: overlay)
        gallery.dockFrame = dock.isNull ? .zero : Self.flip(dock, in: overlay)
        window.setFrame(overlay, display: true)
    }

    /// Turns a screen rect into the overlay's own space, whose origin is at
    /// the top left.
    private static func flip(_ rect: CGRect, in overlay: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - overlay.minX,
            y: overlay.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}

/// A nonactivating panel, so the search field can take the keyboard while the
/// person's app stays in front.
private final class DockEditorOverlayWindow: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = .floating
        // Set on purpose: a clear window otherwise lets clicks through, and a
        // click outside the gallery has to end editing.
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Escape, when no view inside handled it.
    override func cancelOperation(_ sender: Any?) {
        DockEditModeService.shared.exit()
    }
}
