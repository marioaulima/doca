//
//  WindowPreviewService.swift
//  Docky
//
//  State backing the per-tile hover window preview popover.
//  WindowSwitcherService is the global Cmd-Tab-style switcher; this is the
//  smaller hover-driven counterpart anchored to a single app tile.
//  Visual layout choice is shared (`WindowSwitcherLayout`), and previews
//  are sourced from the same WorkspaceService cache so we don't double-pay
//  for capture.
//

import AppKit
import Combine

@MainActor
final class WindowPreviewService: ObservableObject {
    static let shared = WindowPreviewService()

    @Published private(set) var windows: [AppWindow] = []
    @Published private(set) var selectedWindowIdentifier: String?
    @Published private(set) var isContextMenuPresented = false
    @Published private(set) var presentedSourceTileID: String?
    @Published private(set) var presentedBundleIdentifier: String?

    @Published private(set) var windowPreviews: [String: NSImage] = [:]

    private var presentedBundleIdentifiers: [String] = []
    /// Alive only while presented.
    private var updates: Set<AnyCancellable> = []

    var resolvedLayout: WindowSwitcherLayout {
        let canCapture = PermissionsService.shared.screenCapture == .granted
        return DockyPreferences.shared.windowPreviewLayout
            .resolved(canCaptureThumbnails: canCapture)
    }

    private init() {}

    /// Returns true when the popover should present. It follows the window
    /// list and the thumbnails while it is open. Re-presenting for the same
    /// tile id keeps the selection, so cursor jitter doesn't reset it.
    @discardableResult
    func present(forBundleIdentifier bundleID: String, sourceTileID: String) -> Bool {
        present(forBundleIdentifiers: [bundleID], sourceTileID: sourceTileID)
    }

    /// Multi-bundle variant used by app-folder tiles to surface windows from
    /// every app inside the folder in a single preview popover.
    @discardableResult
    func present(forBundleIdentifiers bundleIDs: [String], sourceTileID: String) -> Bool {
        if presentedSourceTileID == sourceTileID, !windows.isEmpty {
            requestThumbnails(for: windows)
            return true
        }

        // Another tile's preview may still be on screen, so it isn't cleared
        // when there is nothing to replace it with.
        let current = currentWindows(ofBundleIdentifiers: bundleIDs)
        guard !current.isEmpty else { return false }

        windows = current
        windowPreviews = [:]
        updateThumbnails()
        selectedWindowIdentifier = current.first?.windowIdentifier
        presentedSourceTileID = sourceTileID
        presentedBundleIdentifier = bundleIDs.count == 1 ? bundleIDs.first : nil
        presentedBundleIdentifiers = bundleIDs
        followChanges()
        requestThumbnails(for: current)
        return true
    }

    private func currentWindows(ofBundleIdentifiers bundleIDs: [String]) -> [AppWindow] {
        var seen = Set<String>()
        let candidates = bundleIDs
            .filter { !$0.isEmpty }
            .flatMap { WorkspaceService.shared.appWindows(bundleIdentifier: $0) }
            .filter { seen.insert($0.windowIdentifier).inserted }
        return WindowRegistry.shared.switchable(
            candidates,
            includeMinimized: DockyPreferences.shared.includesMinimizedWindows
        )
    }

    // MARK: - Updates while open

    private func followChanges() {
        updates.removeAll()
        // `receive(on:)` because `@Published` sends before the value is set.
        WindowRegistry.shared.$windows
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateWindows() }
            .store(in: &updates)
        WorkspaceService.shared.$appWindowPreviews
            .merge(with: WorkspaceService.shared.$minimizedWindowPreviews)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateThumbnails() }
            .store(in: &updates)
    }

    private func updateWindows() {
        guard !windows.isEmpty else { return }
        let current = currentWindows(ofBundleIdentifiers: presentedBundleIdentifiers)
        guard !current.isEmpty else {
            // Keep the last cards on screen while the popover fades out.
            WindowPreviewWindowController.shared.dismissCurrent()
            return
        }

        // Cards keep their place, so none of them moves under the pointer when
        // the focus changes.
        let next = WindowListRules.merge(windows, read: current) { _ in true }
        guard next != windows else { return }
        let previous = windows
        windows = next
        if !next.contains(where: { $0.windowIdentifier == selectedWindowIdentifier }) {
            selectedWindowIdentifier = next.first?.windowIdentifier
        }
        updateThumbnails()
        requestThumbnails(for: next.filter { !previous.contains($0) })
    }

    /// Cards keep their current image until there is a newer one.
    private func updateThumbnails() {
        var next: [String: NSImage] = [:]
        for window in windows {
            let id = window.windowIdentifier
            next[id] = WorkspaceService.shared.appWindowPreview(for: window) ?? windowPreviews[id]
        }
        if next != windowPreviews { windowPreviews = next }
    }

    private func requestThumbnails(for windows: [AppWindow]) {
        guard resolvedLayout == .thumbnails else { return }
        WorkspaceService.shared.requestAppWindowPreviews(for: windows)
    }

    func dismiss() {
        updates.removeAll()
        presentedBundleIdentifiers = []
        windows = []
        windowPreviews = [:]
        selectedWindowIdentifier = nil
        presentedSourceTileID = nil
        presentedBundleIdentifier = nil
        isContextMenuPresented = false
    }

    func confirm(window: AppWindow) {
        _ = WorkspaceService.shared.focus(window: window)
        dismiss()
    }

    func selectWindow(withIdentifier identifier: String) {
        guard windows.contains(where: { $0.windowIdentifier == identifier }) else { return }
        selectedWindowIdentifier = identifier
    }

    func setContextMenuPresented(_ presented: Bool) {
        isContextMenuPresented = presented
    }

    func windowPreview(for window: AppWindow) -> NSImage? {
        windowPreviews[window.windowIdentifier]
    }

    func removeWindow(withIdentifier identifier: String) {
        guard let index = windows.firstIndex(where: { $0.windowIdentifier == identifier }) else { return }
        windows.remove(at: index)
        windowPreviews.removeValue(forKey: identifier)

        if windows.isEmpty {
            // Route through the controller so the NSWindow is torn down too;
            // calling self.dismiss() alone would leave an invisible empty
            // floating window behind.
            WindowPreviewWindowController.shared.dismissCurrent()
            return
        }

        if selectedWindowIdentifier == identifier {
            let nextIndex = min(index, windows.count - 1)
            selectedWindowIdentifier = windows[nextIndex].windowIdentifier
        }
    }
}
