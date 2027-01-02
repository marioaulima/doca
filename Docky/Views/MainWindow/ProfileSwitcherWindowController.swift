//
//  ProfileSwitcherWindowController.swift
//  Docky
//
//  Hosts the profile-switcher ball in its own borderless companion window
//  that floats just outside the dock chrome, on the chrome's interior
//  side. Modeled on `DockEditorHintWindowController` — same pattern of
//  observing the main window's frame and dock-position preference, then
//  re-positioning the panel each time either changes. Companion-window
//  approach (rather than growing the main dock window) keeps the dock's
//  size math untouched and lets the ball overflow the chrome cleanly.
//

import AppKit
import Combine
import SwiftUI

final class ProfileSwitcherWindowController: NSWindowController {
    private weak var mainWindow: MainWindow?
    private var cancellables: Set<AnyCancellable> = []
    private var alphaObservation: NSKeyValueObservation?
    private let preferences = DockyPreferences.shared
    private let profileService = ProfileService.shared
    private let hostingController: NSHostingController<ProfileSwitcherButtonView>
    private let chromeGap: CGFloat = 8
    /// Whether we've called `mainWindow.beginInteraction()` without a
    /// matching `endInteraction()` yet. Keeps the count balanced when
    /// the switcher's hover state flips repeatedly.
    private var isHoldingMainInteraction = false
    /// Tracks the last visibility decision so we don't redundantly
    /// orderFront/orderOut the companion window on every observation
    /// tick. Driven by `applyStripVisibility`.
    private var isStripVisible = true
    /// What the root view was last built for. The dock's slide moves this
    /// window on every frame, and a new root view each time is a full layout.
    private var builtLayout: (position: ResolvedDockWindowPosition, availableLength: CGFloat)?

    init(mainWindow: MainWindow) {
        self.mainWindow = mainWindow
        let position = mainWindow.position
        let rootView = ProfileSwitcherButtonView(
            layoutService: mainWindow.layout,
            dockPosition: position,
            availableLength: Self.availableLength(for: position, mainFrame: mainWindow.companionFrame),
            onActiveChange: { _ in }
        )
        let hosting = NSHostingController(rootView: rootView)
        self.hostingController = hosting

        let companion = ProfileSwitcherCompanionWindow()
        companion.contentViewController = hosting
        super.init(window: companion)

        // Wire the callback now that `self` exists.
        hosting.rootView = ProfileSwitcherButtonView(
            layoutService: mainWindow.layout,
            dockPosition: position,
            availableLength: Self.availableLength(for: position, mainFrame: mainWindow.companionFrame),
            onActiveChange: { [weak self] active in
                self?.applySwitcherActive(active)
            }
        )

        prepareWindow()
        observeMainWindow()
        observePositionChanges()
        observeSpaceBehavior()
        observeStripVisibility()
    }

    deinit {
        if isHoldingMainInteraction {
            mainWindow?.endInteraction()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    private func prepareWindow() {
        guard let window, let mainWindow else { return }
        window.collectionBehavior = preferences.windowSpaceBehavior
            .collectionBehavior(includesFullScreenAuxiliary: true)
        window.alphaValue = mainWindow.alphaValue
        updateRootViewAndFrame()
        applyStripVisibility(force: true)

        alphaObservation = mainWindow.observe(\.alphaValue, options: [.initial, .new]) { [weak self] _, change in
            guard let self, let newAlpha = change.newValue else { return }
            self.window?.alphaValue = newAlpha
            self.updateMouseHandling()
        }

        observeChanges { [weak self] in
            _ = self?.mainWindow?.visibility.isShown
            self?.updateMouseHandling()
        }
        .store(in: &cancellables)
    }

    /// Nobody can reach the switcher while the dock is hidden. The strip still
    /// sticks out past the display edge then, and a pointer on it would bring
    /// the dock out, lose the strip as it moves along, and hide the dock again.
    private func updateMouseHandling() {
        guard let window, let mainWindow else { return }
        window.ignoresMouseEvents = !isStripVisible
            || !mainWindow.visibility.isShown
            || mainWindow.alphaValue < 0.05
    }

    /// Recomputes whether the companion window should be on-screen at
    /// all. Hidden when the user has explicitly disabled the strip or
    /// when there's only a single profile (one-profile case mirrors
    /// macOS: nothing to switch to, so the affordance is noise).
    private func shouldShowStrip() -> Bool {
        guard !preferences.hidesProfileStrip else { return false }
        return profileService.profiles.count > 1
    }

    private func applyStripVisibility(force: Bool = false) {
        guard let window else { return }
        let visible = shouldShowStrip()
        guard force || visible != isStripVisible else { return }
        isStripVisible = visible
        // The dock must not leave while the pointer is on its way to the strip.
        mainWindow?.hoverCompanion = visible ? window : nil
        updateMouseHandling()
        if visible {
            updateRootViewAndFrame()
            window.orderFront(nil)
        } else {
            window.orderOut(nil)
            // Drop the interaction hold so the dock can autohide if the
            // strip was active when it disappeared.
            if isHoldingMainInteraction {
                mainWindow?.endInteraction()
                isHoldingMainInteraction = false
            }
        }
    }

    private func observeStripVisibility() {
        observeChanges { [weak self] in
            _ = DockyPreferences.shared.hidesProfileStrip
            _ = ProfileService.shared.profiles.count
            self?.applyStripVisibility()
        }
        .store(in: &cancellables)
    }

    private func applySwitcherActive(_ active: Bool) {
        guard let mainWindow else { return }
        if active, !isHoldingMainInteraction {
            mainWindow.beginInteraction()
            isHoldingMainInteraction = true
        } else if !active, isHoldingMainInteraction {
            mainWindow.endInteraction()
            isHoldingMainInteraction = false
        }
    }

    private func observeMainWindow() {
        MainWindow.geometryChanges
            .filter { [weak self] in $0 === self?.mainWindow }
            .sink { [weak self] _ in
                guard let self, self.isStripVisible else { return }
                self.updateRootViewAndFrame()
            }
            .store(in: &cancellables)
    }

    private func observePositionChanges() {
        observeChanges { [weak self] in
            _ = DockyPreferences.shared.windowPosition
            self?.updateRootViewAndFrame()
        }
        .store(in: &cancellables)
    }

    private func observeSpaceBehavior() {
        observeChanges { [weak self] in
            let behavior = DockyPreferences.shared.windowSpaceBehavior
            self?.window?.collectionBehavior = behavior.collectionBehavior(includesFullScreenAuxiliary: true)
        }
        .store(in: &cancellables)
    }

    private func updateRootViewAndFrame() {
        guard let window, let mainWindow else { return }
        let position = mainWindow.position
        let mainFrame = mainWindow.companionFrame
        let availableLength = Self.availableLength(for: position, mainFrame: mainFrame)
        if builtLayout?.position != position || builtLayout?.availableLength != availableLength {
            builtLayout = (position, availableLength)
            hostingController.rootView = ProfileSwitcherButtonView(
                layoutService: mainWindow.layout,
                dockPosition: position,
                availableLength: availableLength,
                onActiveChange: { [weak self] active in
                    self?.applySwitcherActive(active)
                }
            )
        }
        hostingController.view.layoutSubtreeIfNeeded()
        let size = hostingController.view.fittingSize
        guard size.width > 0, size.height > 0 else { return }

        let origin: CGPoint
        switch position {
        case .bottom:
            origin = CGPoint(
                x: mainFrame.midX - size.width / 2,
                y: mainFrame.maxY + chromeGap
            )
        case .top:
            origin = CGPoint(
                x: mainFrame.midX - size.width / 2,
                y: mainFrame.minY - size.height - chromeGap
            )
        case .left:
            origin = CGPoint(
                x: mainFrame.maxX + chromeGap,
                y: mainFrame.midY - size.height / 2
            )
        case .right:
            origin = CGPoint(
                x: mainFrame.minX - size.width - chromeGap,
                y: mainFrame.midY - size.height / 2
            )
        }

        window.place(CGRect(origin: origin, size: size).integral)
    }

    private static func availableLength(
        for position: ResolvedDockWindowPosition,
        mainFrame: CGRect
    ) -> CGFloat {
        position.isVertical ? mainFrame.height : mainFrame.width
    }
}

private final class ProfileSwitcherCompanionWindow: NSWindow {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .mainMenu
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
