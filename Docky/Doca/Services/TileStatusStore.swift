//
//  TileStatusStore.swift
//  Doca
//

import Combine
import Foundation
import Observation

/// What the dock shows about one app.
@Observable
final class AppTileStatus {
    fileprivate(set) var isRunning = false
    fileprivate(set) var isLaunching = false
    fileprivate(set) var isFrontmost = false
    fileprivate(set) var isHidden = false
    fileprivate(set) var hasWindows = false
    fileprivate(set) var badge: String?
}

/// What is happening to one tile on one dock.
@Observable
final class TileActivity {
    fileprivate(set) var isPressed = false
    fileprivate(set) var showsWindowPreview = false
    fileprivate(set) var showsExpandedWidget = false
    fileprivate(set) var isSpringLoaded = false
    /// Set by the drag, from the first move until the icon has landed.
    var isDragged = false
}

/// Splits app-wide state into one small object per app and per tile.
///
/// Tiles used to observe the services themselves, so one click, one app switch
/// or one new window thumbnail redrew every tile in the dock. Each tile now
/// reads only its own objects, and redraws only when its own values change.
@Observable
final class TileStatusStore {
    static let shared = TileStatusStore()

    private(set) var isEditing = false
    /// Without it, `hasWindows` is false for every app.
    private(set) var isAccessibilityGranted = false

    @ObservationIgnored private var apps: [String: AppTileStatus] = [:]
    @ObservationIgnored private var activities: [String: TileActivity] = [:]
    @ObservationIgnored private var cancellables: Set<AnyCancellable> = []

    private init() {
        WorkspaceService.shared.$runningApps.sink { [weak self] running in
            let byID = Dictionary(running.map { ($0.bundleIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
            self?.updateApps { id, status in
                set(status, \.isRunning, byID[id] != nil)
                set(status, \.isHidden, byID[id]?.isHidden == true)
            }
        }
        .store(in: &cancellables)
        AppLaunchService.shared.$launching.sink { [weak self] launching in
            self?.updateApps { id, status in set(status, \.isLaunching, launching.contains(id)) }
        }
        .store(in: &cancellables)
        WorkspaceService.shared.$frontmostBundleIdentifier.sink { [weak self] frontmost in
            self?.updateApps { id, status in set(status, \.isFrontmost, id == frontmost) }
        }
        .store(in: &cancellables)
        WindowRegistry.shared.$windows.sink { [weak self] windows in
            let owners = Set(windows.map(\.bundleIdentifier))
            self?.updateApps { id, status in set(status, \.hasWindows, owners.contains(id)) }
        }
        .store(in: &cancellables)
        DockBadgeService.shared.$badgesByBundleID.sink { [weak self] badges in
            self?.updateApps { id, status in set(status, \.badge, badges[id]) }
        }
        .store(in: &cancellables)

        TilePressService.shared.$pressedTileID.sink { [weak self] source in
            self?.updateActivities { id, activity in set(activity, \.isPressed, id == source) }
        }
        .store(in: &cancellables)
        WindowPreviewWindowController.shared.$activeSourceTileID.sink { [weak self] source in
            self?.updateActivities { id, activity in set(activity, \.showsWindowPreview, id == source) }
        }
        .store(in: &cancellables)
        WidgetExpansionWindowController.shared.$activeSourceTileID.sink { [weak self] source in
            self?.updateActivities { id, activity in set(activity, \.showsExpandedWidget, id == source) }
        }
        .store(in: &cancellables)
        DockDragService.shared.$springLoadedTileID.sink { [weak self] tileID in
            let source = tileID.flatMap { DockDragService.shared.targetLayout?.sourceID(for: $0) }
            self?.updateActivities { id, activity in set(activity, \.isSpringLoaded, id == source) }
        }
        .store(in: &cancellables)

        PermissionsService.shared.$accessibility.removeDuplicates().sink { [weak self] status in
            self?.isAccessibilityGranted = status == .granted
        }
        .store(in: &cancellables)
        DockEditModeService.shared.$isActive.removeDuplicates().sink { [weak self] isActive in
            self?.isEditing = isActive
        }
        .store(in: &cancellables)
    }

    func app(_ bundleIdentifier: String) -> AppTileStatus {
        if let status = apps[bundleIdentifier] { return status }
        let workspace = WorkspaceService.shared
        let status = AppTileStatus()
        status.isRunning = workspace.isRunning(bundleIdentifier: bundleIdentifier)
        status.isLaunching = AppLaunchService.shared.launching.contains(bundleIdentifier)
        status.isFrontmost = workspace.isFrontmost(bundleIdentifier: bundleIdentifier)
        status.isHidden = workspace.isHidden(bundleIdentifier: bundleIdentifier)
        status.hasWindows = !WindowRegistry.shared.windows(forBundleIdentifier: bundleIdentifier).isEmpty
        status.badge = DockBadgeService.shared.badge(forBundleIdentifier: bundleIdentifier)
        apps[bundleIdentifier] = status
        return status
    }

    func activity(_ sourceID: String) -> TileActivity {
        if let activity = activities[sourceID] { return activity }
        let activity = TileActivity()
        activity.isPressed = TilePressService.shared.pressedTileID == sourceID
        activity.showsWindowPreview = WindowPreviewWindowController.shared.activeSourceTileID == sourceID
        activity.showsExpandedWidget = WidgetExpansionWindowController.shared.activeSourceTileID == sourceID
        activities[sourceID] = activity
        return activity
    }

    private func updateApps(_ update: (String, AppTileStatus) -> Void) {
        for (id, status) in apps { update(id, status) }
    }

    private func updateActivities(_ update: (String, TileActivity) -> Void) {
        for (id, activity) in activities { update(id, activity) }
    }
}

/// Writes only real changes: every write redraws whoever reads the value.
private func set<Root: AnyObject, Value: Equatable>(
    _ object: Root,
    _ keyPath: ReferenceWritableKeyPath<Root, Value>,
    _ value: Value
) {
    if object[keyPath: keyPath] != value {
        object[keyPath: keyPath] = value
    }
}
