# Doca First Release Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship Doca's first release: own identity, glass look, new layouts, twelve widgets and a categorized gallery.

**Architecture:** New code lives in `Docky/Doca/`. Pure logic sits in `Docky/Doca/Core/`, is compiled by the app target and also by a root Swift package, so `swift test` covers it without launching the dock. Existing files get small hooks only.

**Tech Stack:** Swift 5 mode, SwiftUI, AppKit, Observation, Swift Testing, Xcode 27.

**Spec:** `docs/superpowers/specs/2027-01-01-doca-first-release-design.md`

## Global Constraints

- macOS 14.0 deployment target. APIs from macOS 26 go behind `#available` and `FeatureGate`.
- Bundle ID `io.github.marioaulima.doca`. Target, module and scheme stay `Docky`.
- No CoolDock name, icon, image or text anywhere in the repo.
- Files in `Core/` import only Foundation and CoreGraphics. Their types are `nonisolated`.
- Every file imports the modules it uses (member import visibility is on).
- Build: `xcodebuild -project Docky.xcodeproj -scheme Docky -configuration Debug -derivedDataPath <dir> CODE_SIGNING_ALLOWED=NO build`
- Tests: `swift test`
- Commits follow `type(scope): summary`.

## Review Focus

1. The Mac sleeps while a timer or Pomodoro runs: on wake it shows the true remaining time, and a phase that ended is reported once.
2. A display is unplugged while the floating dock is on it: the dock comes back on a display that exists, fully visible.
3. A password manager copies a password: it never appears in the clipboard widget.
4. A saved dock contains a widget this version does not know: the other items still load.
5. The dock is at the top with the menu bar hidden or a notch present: the dock is not covered by the menu bar.

---

### Task 1: Identity and updater

**Files:** Modify `Docky.xcodeproj/project.pbxproj`, `Config/Info.plist`, `Docky/Services/AppUpdateService.swift`, `Docky/AppDelegate.swift`, `UpdatesSettingsView.swift`, `FeedbackSettingsView.swift`, `README.md`, and visible "Docky" strings.

- [ ] Product name, bundle IDs, URL scheme, support folder and usage strings become Doca's.
- [ ] `AppUpdateService.isConfigured` is false without `SUFeedURL` and `SUPublicEDKey` in Info.plist; the updater then never starts and its settings pane is hidden.
- [ ] Feedback points to the fork's issues.
- [ ] Build passes; the built Info.plist has no `getdocky.com`.

### Task 2: Foundation

**Files:** Create `Package.swift`, `Tests/DocaCoreTests/NativeWidgetTests.swift`, `Docky/Doca/Core/NativeWidget.swift`, `Docky/Doca/Core/DockAppearance.swift`, `Docky/Doca/Services/DocaPreferences.swift`, `Docky/Doca/Views/WidgetSurface.swift`, `Docky/Doca/Views/Widgets/NativeWidgetTileView.swift`. Modify `Tile.swift`, `WidgetCatalog.swift` and every switch over `WidgetKind`.

**Produces:**
- `enum NativeWidget: String, CaseIterable` with `title`, `subtitle`, `symbolName`, `category: WidgetCategory`, `supportedSpanCounts: [Int]`, `defaultSpanCount: Int`
- `enum WidgetCategory: String, CaseIterable` with `title`, `symbolName`
- `WidgetKind.native(NativeWidget)`, raw value `doca:<widget>`
- `DocaPreferences.shared`: `dockStyle`, `dockTone`, `widgetColorMode`, `showsWidgetTileBackgrounds`, `dockAlignment`, `dockEdgeDistance`, `isFloating`, `isFloatingPositionLocked`, `floatingPositions`, `showsOnAllDisplays`
- `WidgetSurface(cornerRadius:tint:)`, `View.docaWidgetTint(_:)`

- [ ] Tests: every widget round-trips through its raw value, offers its default span, and has text and an icon.
- [ ] Build and `swift test` pass.

### Task 3: Look

**Files:** Modify `MainWindowView.swift` and the opaque backgrounds of the calendar, reminders, batteries, system status and now-playing widgets. Create `Docky/Doca/Views/Settings/DockStyleSettingsView.swift`.

- [ ] Glass, solid and transparent dock; clear, light, dark and automatic tone; colorful and monochrome widgets; tile backgrounds on or off.
- [ ] A theme that sets its own background still wins.

### Task 4: Layouts

**Files:** Create `Docky/Doca/Core/DockPlacement.swift`, `Tests/DocaCoreTests/DockPlacementTests.swift`, `Docky/Doca/Views/Settings/DockLayoutSettingsView.swift`. Modify `MainWindow.swift`, `DockyPreferences.swift` (`DockWindowPosition.top`), `SettingsRootView.swift`.

**Produces:** `DockPlacement.origin(size:screen:visible:edge:alignment:edgeDistance:) -> CGPoint`, `DockPlacement.clamp(_:size:to:) -> CGPoint`

- [ ] Tests: each edge with each alignment; top stays under `visible.maxY`; clamp returns a fully visible origin for a dock saved off screen.
- [ ] Floating: drag by the dock's background, position saved per display, lock.

### Task 5: Every display

**Files:** Modify `AppDelegate.swift`, `MainWindow.swift`, and the users of `DockLayoutService.shared` and of "first MainWindow".

- [ ] One dock per screen, added and removed as displays change, each with its own layout state.
- [ ] Popovers and previews open from the dock that was clicked.

### Task 6: Widgets

**Files:** Create in `Core/`: `CountdownTimer.swift`, `StopwatchState.swift`, `PomodoroSession.swift`, `WaterLog.swift`, `PeriodProgress.swift`, `ClipboardHistory.swift`, `MetricHistory.swift`, with a test file each. Create the services and one view per widget in `Docky/Doca/Views/Widgets/`.

- [ ] Tests cover Review Focus 1 and 3, pause and resume, the day rollover of the water log, and leap years.
- [ ] Each widget works at each of its sizes and has a click action and an expanded panel where it helps.

### Task 7: Gallery

**Files:** Create `Docky/Doca/Views/Gallery/`. Modify `DockEditorOverlayWindowController.swift`.

- [ ] Category sidebar with counts, search, live previews at real size, click to add, drag to place.
- [ ] A red remove badge on each tile while editing.

### Task 8: Run it

- [ ] Local signing certificate, run on this Mac, take screenshots, fix what looks wrong, and confirm the system Dock comes back after quitting.
- [ ] Push and open the PR on the fork.
