//
//  MainWindow.swift
//  Docky
//
//  Created by Jose Quintero on 17/04/26.
//

import AppKit
import Combine
import SwiftUI

final class MainWindowContainerView: NSView {
    private let layout: DockLayoutService
    private let contentView: ClickThroughHostingView
    private var trackingArea: NSTrackingArea?
    private var pointerDisplayLink: CADisplayLink?
    private var lastPolledPointerLocation: NSPoint?
    private var lastPointerMoveTime: CFTimeInterval = 0
    private static let pointerRestDuration: CFTimeInterval = 0.5

    init(layout: DockLayoutService) {
        self.layout = layout
        contentView = ClickThroughHostingView(rootView: MainWindowView(layout: layout))
        super.init(frame: .zero)
        setup()
    }

    /// Loaded from the nib, which only holds the primary dock.
    required init?(coder: NSCoder) {
        layout = .shared
        contentView = ClickThroughHostingView(rootView: MainWindowView(layout: .shared))
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        contentView.translatesAutoresizingMaskIntoConstraints = false
        // The window frame is set explicitly by `MainWindow`. Without this,
        // a chrome grown by magnification raises the hosting view's minimum
        // size and Auto Layout stretches the window to fit it.
        contentView.sizingOptions = []
        addSubview(contentView)

        NSLayoutConstraint.activate([
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentView.bottomAnchor.constraint(equalTo: bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let trackingArea = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        self.trackingArea = trackingArea
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        (window as? MainWindow)?.pointerDidMove()
        forwardMagnificationPointer(atWindowPoint: event.locationInWindow)
        updateHoveredTile(for: event)
        startPointerPolling()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        (window as? MainWindow)?.pointerDidMove()
        forwardMagnificationPointer(atWindowPoint: event.locationInWindow)
        updateHoveredTile(for: event)
        startPointerPolling()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        pointerDidLeave()
    }

    private func pointerDidLeave() {
        stopPointerPolling()
        (window as? MainWindow)?.pointerDidMove()
        layout.magnification.clearPointer()
        setHoveredTile(nil)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopPointerPolling()
        }
    }

    /// An inactive app gets far fewer mouse-moved events, with gaps of up to
    /// 200 ms, and the dock panel never activates Docky. So the dock also reads
    /// the pointer once per display frame. The poll stops while the pointer
    /// rests, and starts again with the next mouse-moved event or when the
    /// tiles move under the pointer.
    func startPointerPolling() {
        guard pointerDisplayLink == nil else { return }
        let link = displayLink(target: self, selector: #selector(pollPointer(_:)))
        // Not `.common`: the dock must hold still while a context menu tracks.
        link.add(to: .main, forMode: .default)
        pointerDisplayLink = link
        lastPolledPointerLocation = nil
    }

    /// For when a menu closes. A poll that is on stood still meanwhile, and
    /// would end before it looks at what is under the pointer now.
    func restartPointerPolling() {
        stopPointerPolling()
        startPointerPolling()
    }

    private func stopPointerPolling() {
        pointerDisplayLink?.invalidate()
        pointerDisplayLink = nil
    }

    @objc private func pollPointer(_ link: CADisplayLink) {
        guard let window else {
            stopPointerPolling()
            return
        }
        let mouseLocation = NSEvent.mouseLocation
        if mouseLocation != lastPolledPointerLocation {
            lastPolledPointerLocation = mouseLocation
            lastPointerMoveTime = link.timestamp
        } else if link.timestamp - lastPointerMoveTime > Self.pointerRestDuration {
            stopPointerPolling()
            return
        }
        let pointInWindow = window.convertPoint(fromScreen: mouseLocation)
        // An inactive app can get the exit event late.
        guard isMousePoint(convert(pointInWindow, from: nil), in: bounds) else {
            pointerDidLeave()
            return
        }
        (window as? MainWindow)?.pointerDidMove()
        if DockSettingsService.shared.magnification {
            forwardMagnificationPointer(atWindowPoint: pointInWindow)
        }
        updateHoveredTile()
    }

    /// Tells the tiles which one is under the pointer. Every part of the dock
    /// that notices the pointer asks here, and for where it is now: an event
    /// can be older than what the poll has already seen.
    ///
    /// - Parameter event: The move or the press that was noticed, if any. It
    ///   can have waited until the button was down. Then it is what tells
    ///   which tile is pressed.
    func updateHoveredTile(for event: NSEvent? = nil) {
        guard let window else { return }
        var location = NSEvent.mouseLocation
        if NSEvent.pressedMouseButtons & 1 != 0 {
            // A tile stays hovered while it is pressed or dragged.
            guard let event else { return }
            location = window.convertPoint(toScreen: event.locationInWindow)
        }
        guard let tile = tile(atScreenPoint: location) else {
            setHoveredTile(nil)
            return
        }
        guard tile != layout.hoveredTileID.value else { return }
        // A popover or a panel of ours can lie over the tiles.
        let front = NSWindow.windowNumber(at: location, belowWindowWithWindowNumber: 0)
        let isCovered = front != window.windowNumber && NSApp.window(withWindowNumber: front) != nil
        setHoveredTile(isCovered ? nil : tile)
    }

    func setHoveredTile(_ tileID: String?) {
        let previous = layout.hoveredTileID.value
        guard tileID != previous else { return }
        if let previous { TilePressService.shared.release(layout.sourceID(for: previous)) }
        layout.hoveredTileID.send(tileID)
    }

    /// The tile at a point of the screen, by the rule that hover, clicks and
    /// drags share.
    func tile(atScreenPoint location: NSPoint) -> String? {
        guard let window else { return nil }
        let point = window.convertPoint(fromScreen: location)
        guard isMousePoint(convert(point, from: nil), in: bounds) else { return nil }
        return layout.tileRow.tile(at: dockPoint(fromWindowPoint: point))
    }

    /// What a scroll between the tiles and the edge of the display is meant
    /// for. Nil anywhere else.
    func scrollTarget(atWindowPoint point: NSPoint) -> NSView? {
        let moved = pointOnTiles(fromWindowPoint: point)
        guard moved != point else { return nil }
        // In the middle of the tile: what scrolls in it ends before its sides.
        var target = moved
        let inDock = dockPoint(fromWindowPoint: moved)
        if let tile = layout.tileRow.tile(at: inDock).flatMap({ layout.tileRow.tiles[$0] }) {
            target.x += tile.midX - inDock.x
            target.y -= tile.midY - inDock.y
        }
        return hitTest(superview?.convert(target, from: nil) ?? target)
    }

    /// The point itself, unless it is between the tiles and the edge of the
    /// display. Then it is the closest one on the tiles.
    func pointOnTiles(fromWindowPoint point: NSPoint) -> NSPoint {
        guard isMousePoint(convert(point, from: nil), in: bounds) else { return point }
        let inDock = dockPoint(fromWindowPoint: point)
        let moved = layout.tileRow.movedOntoTiles(inDock)
        // Exactly the same point, which the sum below could miss by a hair.
        guard moved != inDock else { return point }
        return NSPoint(x: point.x + moved.x - inDock.x, y: point.y - moved.y + inDock.y)
    }

    /// A point of the window in the dock view's coordinates, whose origin is
    /// at the top left: the ones SwiftUI reports frames in.
    func dockPoint(fromWindowPoint point: NSPoint) -> CGPoint {
        let inHosting = contentView.convert(point, from: nil)
        return contentView.isFlipped
            ? inHosting
            : CGPoint(x: inHosting.x, y: contentView.bounds.height - inHosting.y)
    }

    /// Whether a point of the window is on the dock as it is drawn right now,
    /// and not in the empty room around it.
    ///
    /// - Parameters:
    ///   - edgeReach: Space between the window and the display edge that
    ///     counts as well.
    ///   - awayReach: How far past the window's other side it goes on.
    func isOverDock(windowPoint: NSPoint, edgeReach: CGFloat, awayReach: CGFloat?) -> Bool {
        let (edge, alignment, size) = layout.snapshot
        let canvas = layout.tileCanvasFrame
        // Nothing is drawn before the first layout.
        guard !canvas.isEmpty, size.width > 0, size.height > 0 else { return false }

        let isFullAxis = DockyPreferences.shared.effectiveWindowAxisSizing == .fullAxis
        let dock = DockHoverArea.dockFrame(
            canvas: canvas,
            size: size,
            edge: edge,
            alignment: alignment,
            growth: isFullAxis ? 0 : layout.chromeMetrics.alongAxisGrowth,
            offset: isFullAxis ? 0 : layout.chromeMetrics.alongAxisOffset
        )
        let insets = layout.windowInsets
        let (awayInset, room): (CGFloat, CGFloat) = switch edge {
        case .top: (insets.bottom, canvas.maxY - dock.maxY)
        case .bottom: (insets.top, dock.minY - canvas.minY)
        case .left: (insets.trailing, canvas.maxX - dock.maxX)
        case .right: (insets.leading, dock.minX - canvas.minX)
        }
        return DockHoverArea(
            edge: edge,
            dock: dock,
            tiles: Array(layout.tileFrames.values),
            edgeReach: edgeReach + layout.edgeInset,
            awayReach: awayReach.map { $0 + awayInset + room } ?? 0
        )
        .contains(dockPoint(fromWindowPoint: windowPoint))
    }

    /// Pushes the live pointer position into the magnification service in
    /// the hosting view's top-left origin coordinate space, same as what
    /// SwiftUI sees via `GeometryProxy.frame(in: .global)`.
    ///
    /// We only forward when the cursor is within the chrome's cross-axis
    /// strip. The window is taller (or wider, for side docks) than the
    /// chrome to make room for magnified icons, so a window-wide tracking
    /// area would magnify tiles as soon as the pointer entered the empty
    /// headroom above the chrome, well before it ever touched a tile. An icon
    /// that is already magnified reaches into the headroom, and stays large
    /// while the pointer is on that part of it.
    private func forwardMagnificationPointer(atWindowPoint pointInWindow: NSPoint) {
        let topLeft = dockPoint(fromWindowPoint: pointInWindow)
        guard cursorIsAtChromeFringe(topLeft)
            || layout.tileFrames.values.contains(where: { $0.contains(topLeft) }) else {
            layout.magnification.clearPointer()
            return
        }
        layout.magnification.updatePointer(at: topLeft)
    }

    /// Whether a click here lands on the dock's own background: on the
    /// chrome's empty areas, a divider or a spacer, but not on a tile.
    func isBackground(atWindowPoint pointInWindow: NSPoint) -> Bool {
        let point = dockPoint(fromWindowPoint: pointInWindow)
        // While the dock is being edited, dividers and spacers are tiles the
        // user can move and remove.
        let handles = DockEditModeService.shared.isActive ? [] : layout.structuralTileIDs
        return !layout.tileFrames.contains { id, frame in
            !handles.contains(id) && frame.contains(point)
        }
    }

    /// Cross-axis bounds check against the resting chrome. We don't gate
    /// on the along-axis (proximity to dock edge in that direction is the
    /// whole point of the cosine falloff), only the cross-axis fringe.
    private func cursorIsAtChromeFringe(_ point: CGPoint) -> Bool {
        let chromeSize = layout.chromeSize
        let canvas = layout.tileCanvasFrame
        guard chromeSize.width > 0, chromeSize.height > 0 else { return true }
        switch layout.position {
        case .bottom:
            return point.y >= canvas.maxY - chromeSize.height
        case .top:
            return point.y <= canvas.minY + chromeSize.height
        case .left:
            return point.x <= canvas.minX + chromeSize.width
        case .right:
            return point.x >= canvas.maxX - chromeSize.width
        }
    }
}

/// NSPanel (not NSWindow) so the `.nonactivatingPanel` style mask actually
/// takes effect, that's the only way to keep clicks on the dock from
/// activating Docky as a foreground app, which would otherwise break
/// frontmost-tracked behaviors (cycle windows on tile click, hide-on-second-click).
final class MainWindow: NSPanel {
    /// We default to `false` so tile clicks don't bring Docky to the
    /// foreground (frontmost-tracked behaviors like cycle-on-click rely
    /// on the previously-frontmost app staying key). Embedded controls
    /// that need keyboard input, currently only the Search widget's
    /// 2x/3x text field, set `allowsKeyWindow` to `true` while focused
    /// so SwiftUI can route keystrokes into them, then flip it back off
    /// on resign.
    static var allowsKeyWindow: Bool = false
    override var canBecomeKey: Bool { Self.allowsKeyWindow }
    override var canBecomeMain: Bool { false }

    override var level: NSWindow.Level { get { .mainMenu } set {} }

    private nonisolated enum VisibilityState {
        case visible
        case hidden
    }

    private let backgroundBlurRadius = 10
    private let revealTriggerThickness: CGFloat = 2
    private let tileMutationAnimationDuration: TimeInterval = 0.18
    private let dockSettings = DockSettingsService.shared
    private let preferences = DockyPreferences.shared
    private let doca = DocaPreferences.shared
    let layout: DockLayoutService
    /// The display this dock is tied to when it is one of several. Nil for
    /// the primary dock.
    private let mirroredDisplay: String?
    private let tileStore = TileStore.shared
    private let editMode = DockEditModeService.shared
    private let minimumWidth: CGFloat = 120
    /// How far from its edge a dock starts out the first time it floats.
    private let defaultFloatingDistance: CGFloat = 64
    private var cancellables: Set<AnyCancellable> = []
    private var hideWorkItem: DispatchWorkItem?
    private var fullscreenRecheckWorkItem: DispatchWorkItem?
    private var fullscreenRevealWorkItem: DispatchWorkItem?
    private var globalPointerMonitor: Any?
    private var localPointerMonitor: Any?
    private var globalDragRevealMonitor: Any?
    private var localDragRevealMonitor: Any?
    private var revealTriggerZone: CGRect = .zero
    private var isPointerOnDock = false
    /// Whether the mouse button went down on this dock. It can be let go
    /// without an event, by a drag session that takes over.
    private var wasPressed = false
    private var isMenuOpen = false
    /// A window beside the dock that the pointer has to be able to reach, such
    /// as the profile switcher.
    weak var hoverCompanion: NSWindow?
    private var activeInteractionCount = 0
    private var visibilityState: VisibilityState {
        didSet { visibility.isShown = visibilityState == .visible }
    }
    let visibility = DockVisibility()
    /// Whether the dock is coming in and not there yet.
    private var isArriving = false
    private var hasCompletedSetup = false
    private var hasResolvedInitialFrame = false
    private var lastPointerScreenFrame: CGRect?
    private var isFullscreenActiveOnTargetScreen = false
    private var isMaximizedActiveOnTargetScreen = false
    /// Gap between the dock's window and the display edge it hangs from: the
    /// menu bar.
    private var edgeGap: CGFloat = 0
    /// How far the dock hangs off the edge. Its window covers that distance.
    private var edgeDistance: CGFloat = 0
    private var headroom = DockHeadroom(tileSize: 0, magnifiedSize: nil)
    /// The visible part of a floating dock. Nil while it is docked.
    private var floatingChromeFrame: CGRect?
    private var isDraggingFloatingDock = false
    /// Whether the hidden dock fades out instead of only sliding away: a
    /// floating dock has no edge to slide past, and a docked one would slide
    /// onto a neighboring display.
    private var fadesWhenHidden = false
    private var isParked = false
    /// Whether the dock is hidden and done moving.
    private var isOutOfSight = false
    private lazy var slide = DockSlideAnimator(window: self)
    private weak var scrolledFromEdge: NSView?
    private var lastAnchors: [CGRect?] = []

    /// Posted when the visible part of a dock moves or changes size, which
    /// can happen without its window changing.
    static let chromeDidChangeNotification = Notification.Name("DocaDockChromeDidChange")

    private var fullscreenHidingActive: Bool {
        isFullscreenActiveOnTargetScreen && preferences.hidesDuringFullscreen
    }

    /// A floating dock has no edge to hide behind, so only a fullscreen app
    /// hides it.
    fileprivate var effectivelyAutohides: Bool {
        (preferences.autohidesWindow && !doca.isFloating) || isContentOverlapActive
    }

    private var isContentOverlapActive: Bool {
        fullscreenHidingActive
            || (isMaximizedActiveOnTargetScreen
                && preferences.maximizedWindowBehavior == .hideDocky
                && !doca.isFloating)
    }

    /// Window room added past the dock's resting frame along its axis, in
    /// top-left terms (leading is the top edge on a vertical dock and the
    /// left edge on a horizontal one).
    private var restFrameInsets: (leading: CGFloat, trailing: CGFloat, isVertical: Bool) = (0, 0, false)

    /// The window frame without the along-axis magnification room, i.e.
    /// where the dock itself sits.
    private var restFrame: CGRect {
        var f = frame
        let insets = restFrameInsets
        if insets.isVertical {
            f.origin.y += insets.trailing
            f.size.height = max(0, f.height - insets.leading - insets.trailing)
        } else {
            f.origin.x += insets.leading
            f.size.width = max(0, f.width - insets.leading - insets.trailing)
        }
        return f
    }

    /// The strip Docky claims for content reservation, or nil when Docky is
    /// hidden / off-screen / not currently rendering, or floating. Used by
    /// services that keep other apps' windows out of Docky's way. It runs
    /// from the display edge to just past the chrome, so the magnification
    /// headroom does not push windows away.
    var currentReservation: (frame: CGRect, edge: DockEdge)? {
        guard visibilityState == .visible, !doca.isFloating else { return nil }
        let frame = restFrame
        let chrome = chromeScreenFrame() ?? frame
        // A window edge must not land on the chrome's border.
        let gap: CGFloat = 4
        let strip: CGRect
        switch layout.snapshot.position {
        case .bottom:
            let minY = frame.minY - edgeGap
            strip = CGRect(x: frame.minX, y: minY, width: frame.width, height: chrome.minY + chrome.height.rounded(.up) + gap - minY)
        case .top:
            // Up to where other windows stop, which is higher than the dock
            // when the menu bar hides itself.
            let maxY = screen?.visibleFrame.maxY ?? frame.maxY
            let minY = chrome.maxY - chrome.height.rounded(.up) - gap
            strip = CGRect(x: frame.minX, y: minY, width: frame.width, height: max(maxY, frame.maxY) - minY)
        case .left:
            let minX = frame.minX - edgeGap
            strip = CGRect(x: minX, y: frame.minY, width: chrome.minX + chrome.width.rounded(.up) + gap - minX, height: frame.height)
        case .right:
            let minX = chrome.maxX - chrome.width.rounded(.up) - gap
            strip = CGRect(x: minX, y: frame.minY, width: frame.maxX + edgeGap - minX, height: frame.height)
        }
        return (strip, layout.snapshot.position)
    }

    var position: DockEdge { layout.snapshot.position }

    /// Every dock whose window or visible part moved, resized or changed
    /// display.
    static var geometryChanges: AnyPublisher<MainWindow, Never> {
        let center = NotificationCenter.default
        return Publishers.MergeMany(
            [
                NSWindow.didMoveNotification,
                NSWindow.didResizeNotification,
                NSWindow.didChangeScreenNotification,
                chromeDidChangeNotification
            ].map { center.publisher(for: $0) }
        )
        .compactMap { $0.object as? MainWindow }
        .receive(on: DispatchQueue.main)
        .eraseToAnyPublisher()
    }

    /// The window's frame without the room for icons that hop.
    var frameWithoutHop: CGRect {
        headroom.withoutHop(frame, edge: layout.snapshot.position)
    }

    /// Anchor for windows that sit beside the dock. Deep enough to clear
    /// magnified icons, and only as long as the dock itself when it is not
    /// centered on its edge.
    var companionFrame: CGRect {
        let frame = frameWithoutHop
        guard layout.snapshot.alignment != .center || doca.isFloating, let chrome = chromeScreenFrame() else {
            return frame
        }
        return layout.snapshot.position.isVertical
            ? CGRect(x: frame.minX, y: chrome.minY, width: frame.width, height: chrome.height)
            : CGRect(x: chrome.minX, y: frame.minY, width: chrome.width, height: frame.height)
    }

    /// Whether the tiles are where they stay, and not still sliding in or
    /// already on their way out.
    var isInPlace: Bool {
        guard visibilityState == .visible else { return false }
        guard isArriving else { return true }
        // Without a target it has only been put where the slide will start.
        guard let target = slide.target else { return false }
        return DockSlideMotion.hasArrived(frame, at: target)
    }

    /// How far the dock's window reaches into the display from its edge,
    /// whether it is currently shown or hidden.
    var depthFromScreenEdge: CGFloat {
        let size = layout.snapshot.position.isVertical ? frame.width : frame.height
        guard doca.isFloating, let screenFrame = screen?.frame else { return size + edgeGap }
        return switch layout.snapshot.position {
        case .bottom: frame.maxY - screenFrame.minY
        case .top: screenFrame.maxY - frame.minY
        case .left: frame.maxX - screenFrame.minX
        case .right: screenFrame.maxX - frame.minX
        }
    }

    /// Screen-coordinate rect of the visible chrome (the dock pill itself,
    /// not the magnification headroom around it). Built from `chromeSize`
    /// rather than crossing the SwiftUI/AppKit coord boundary, since the
    /// chrome follows the dock's alignment along-axis within the window (in
    /// full-axis mode it just happens to span edge-to-edge), and is pinned
    /// to the inward cross-axis edge with magnification headroom on the
    /// other side. Overlays that need to align to chrome edges read this.
    func chromeScreenFrame() -> CGRect? {
        if let floatingChromeFrame { return floatingChromeFrame }
        let chromeSize = layout.snapshot.chromeSize
        guard chromeSize.width > 0, chromeSize.height > 0 else { return nil }
        let edge = layout.snapshot.position
        let bounds = DockPlacement.reachingEdge(restFrame, edge: edge, distance: -edgeDistance)
        let size = CGSize(
            width: min(chromeSize.width, bounds.width),
            height: min(chromeSize.height, bounds.height)
        )
        let origin = DockPlacement.origin(
            size: size,
            screen: bounds,
            visible: bounds,
            edge: edge,
            alignment: layout.snapshot.alignment,
            edgeDistance: 0
        )
        return CGRect(origin: origin, size: size)
    }

    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        layout = .shared
        mirroredDisplay = nil
        visibilityState = DockyPreferences.shared.autohidesWindow ? .hidden : .visible
        // Force `.nonactivatingPanel` regardless of what the XIB hands us so
        // tile clicks never bring Docky to the foreground. Other bits stay
        // intact (the XIB-supplied mask covers titled/resizable/etc.).
        super.init(
            contentRect: contentRect,
            styleMask: style.union(.nonactivatingPanel),
            backing: backingStoreType,
            defer: flag
        )
        performSetupIfNeeded()
    }

    /// An additional dock, showing the same tiles on another display. Set up
    /// the way MainWindow.xib sets up the primary one.
    init(mirroring display: String) {
        layout = DockLayoutService(mirroredDisplay: display)
        mirroredDisplay = display
        visibilityState = DockyPreferences.shared.autohidesWindow ? .hidden : .visible
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 480, height: 270),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isRestorable = false
        hidesOnDeactivate = false
        hasShadow = false
        tabbingMode = .disallowed
        performSetupIfNeeded()

        let container = MainWindowContainerView(layout: layout)
        container.wantsLayer = true
        contentView = container
        applyCurrentFrame(animated: false)
    }

    /// Takes an additional dock off screen for good.
    func tearDown() {
        cancellables.removeAll()
        hideWorkItem?.cancel()
        fullscreenRecheckWorkItem?.cancel()
        fullscreenRevealWorkItem?.cancel()
        removePointerMonitors()
        slide.cancel()
        contentView = nil
        close()
    }

    override func awakeFromNib() {
        super.awakeFromNib()
        applyCurrentFrame(animated: false)
    }

    private func performSetupIfNeeded() {
        guard !hasCompletedSetup else { return }
        hasCompletedSetup = true
        layout.window = self

        backgroundColor = .clear
        isOpaque = false
        isMovableByWindowBackground = false
        alphaValue = 0
        // Magnification tracking lives on the content view's NSTrackingArea
        // (.mouseMoved + .activeAlways). Enabling mouseMoved on the window
        // itself ensures AppKit routes those events through the responder
        // chain even though this panel never becomes key.
        acceptsMouseMovedEvents = true
        applyCollectionBehavior()
        observeFrameInputs()
        observeScreenAndSpaceInputs()
        observeWindowPlacementInputs()
        observeVisibilityInputs()
        observeMenus()
        updatePointerScreenMonitoring()
        let initialOverlap = computeContentOverlapStateOnTargetScreen()
        isFullscreenActiveOnTargetScreen = initialOverlap.isFullscreen
        isMaximizedActiveOnTargetScreen = initialOverlap.isMaximized
        if isContentOverlapActive {
            visibilityState = shouldRemainVisible ? .visible : .hidden
        }
        visibility.isShown = visibilityState == .visible
        // After the overlap state is known: launching hidden behind a
        // maximized or fullscreen window needs the reveal monitor even
        // with autohide off.
        updateRevealMonitoring()
    }

    deinit {
        fullscreenRecheckWorkItem?.cancel()
        fullscreenRevealWorkItem?.cancel()
        removePointerMonitors()
    }

    private func removePointerMonitors() {
        for monitor in [globalPointerMonitor, localPointerMonitor, globalDragRevealMonitor, localDragRevealMonitor] {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
        globalPointerMonitor = nil
        localPointerMonitor = nil
        globalDragRevealMonitor = nil
        localDragRevealMonitor = nil
    }

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        super.order(place, relativeTo: otherWin)
        applyBackgroundBlur()
    }

    private func applyBackgroundBlur() {
        guard windowNumber > 0 else { return }
        _ = CGSSetWindowBackgroundBlurRadius(
            CGSMainConnectionID(),
            windowNumber,
            backgroundBlurRadius
        )
    }

    private func observeFrameInputs() {
        // DockyPreferences is now `@Observable` so we read its
        // properties through `observeChanges` (Observation framework
        // auto-tracks). DockSettingsService / DockDragService /
        // DockEditModeService are still ObservableObject; their
        // `@Published` projections are merged via Combine below.
        let layoutSignals: [AnyPublisher<Void, Never>] = [
            editMode.$paletteDrag.map { _ in () }.eraseToAnyPublisher(),
            editMode.$paletteDropDestination.map { _ in () }.eraseToAnyPublisher(),
            DockDragService.shared.$kind.map { _ in () }.eraseToAnyPublisher(),
            DockDragService.shared.$documentTargetTileID.map { _ in () }.eraseToAnyPublisher(),
            DockDragService.shared.$destinationIndex.map { _ in () }.eraseToAnyPublisher(),
            DockDragService.shared.$destinationSection.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(layoutSignals)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyCurrentFrame(animated: true, duration: self?.tileMutationAnimationDuration) }
            .store(in: &cancellables)

        observeChanges { [weak self] in
            guard let self else { return }
            // Touch every preference and dock-setting that drives frame
            // layout. The Observation framework tracks these reads and
            // re-runs the closure on any change.
            _ = preferences.effectiveTileVerticalPadding
            _ = preferences.effectiveTileSpacing
            _ = preferences.overflowBehavior
            _ = preferences.effectiveWindowAxisSizing
            _ = preferences.windowPosition
            _ = preferences.windowDisplayTarget
            _ = doca.dockAlignment
            _ = doca.dockEdgeDistance
            _ = doca.isFloating
            _ = doca.floatingPositions
            _ = doca.showsOnAllDisplays
            _ = dockSettings.orientation
            _ = dockSettings.tileSize
            _ = dockSettings.largeSize
            _ = dockSettings.magnification
            self.applyCurrentFrame(animated: true, duration: self.tileMutationAnimationDuration)
        }
        .store(in: &cancellables)

        tileStore.$tiles
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyCurrentFrame(animated: true, duration: self?.tileMutationAnimationDuration) }
            .store(in: &cancellables)

        editMode.$isActive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isActive in
                guard let self else { return }
                if isActive {
                    self.cancelHide()
                    self.setVisibility(.visible, animated: true)
                } else {
                    self.scheduleHideIfNeeded()
                }
            }
            .store(in: &cancellables)

        // Bring the dock out for a drag (Finder→dock, palette, or
        // icon-out-of-folder), and let it go again at the end.
        DockDragService.shared.$kind
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] hasDrag in
                guard let self else { return }
                if hasDrag {
                    self.cancelHide()
                    self.setVisibility(.visible, animated: true)
                } else {
                    self.scheduleHideIfNeeded()
                }
            }
            .store(in: &cancellables)

    }

    /// A menu opened from the dock holds it, even one that SwiftUI opens
    /// without telling anybody.
    private func observeMenus() {
        NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)
            .sink { [weak self] _ in
                guard let self, self.isPointerOnDock else { return }
                self.isMenuOpen = true
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)
            .sink { [weak self] _ in
                guard let self, self.isMenuOpen else { return }
                self.isMenuOpen = false
                self.scheduleHideIfNeeded()
                self.container?.restartPointerPolling()
            }
            .store(in: &cancellables)
    }

    private func observeScreenAndSpaceInputs() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.applyCurrentFrame(animated: false)
                self?.updateFullscreenStateAndApply(animated: false)
            }
            .store(in: &cancellables)

        let workspaceCenter = NSWorkspace.shared.notificationCenter

        workspaceCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // A dock that is sliding goes on, it does not snap into place.
                self?.applyCurrentFrame(animated: self?.slide.isRunning == true)
                self?.updateFullscreenStateAndApply(animated: true)
                // The space change fires during the fullscreen exit animation
                // while the fullscreen window is still on-screen. Re-check once
                // the animation has had time to complete.
                self?.scheduleFullscreenRecheck()
            }
            .store(in: &cancellables)

        workspaceCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateFullscreenStateAndApply(animated: true)
                self?.scheduleFullscreenRecheck()
            }
            .store(in: &cancellables)
    }

    private func observeWindowPlacementInputs() {
        observeChanges { [weak self] in
            _ = DockyPreferences.shared.windowSpaceBehavior
            self?.applyCollectionBehavior()
        }
        .store(in: &cancellables)

        observeChanges { [weak self] in
            _ = DockyPreferences.shared.windowDisplayTarget
            _ = DocaPreferences.shared.showsOnAllDisplays
            self?.lastPointerScreenFrame = nil
            self?.updatePointerScreenMonitoring()
            self?.updateFullscreenStateAndApply(animated: true)
        }
        .store(in: &cancellables)

        PermissionsService.shared.$accessibility
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.lastPointerScreenFrame = nil
                self?.updatePointerScreenMonitoring()
            }
            .store(in: &cancellables)

        // App-level activate/space changes don't fire when a window in the
        // foreground app gets maximized or fullscreened, so piggy-back on the
        // registry's AX resize/move signal. Debounce so a drag-resize doesn't
        // hammer the overlap recomputation.
        WindowRegistry.shared.$windows
            .map { $0.map(\.placement) }
            .removeDuplicates()
            .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateFullscreenStateAndApply(animated: true)
            }
            .store(in: &cancellables)
    }

    private func observeVisibilityInputs() {
        observeChanges { [weak self] in
            _ = DockyPreferences.shared.autohidesWindow
            _ = DocaPreferences.shared.isFloating
            self?.applyEffectiveVisibility(animated: true)
        }
        .store(in: &cancellables)

        observeChanges { [weak self] in
            _ = DockyPreferences.shared.maximizedWindowBehavior
            _ = DockyPreferences.shared.hidesDuringFullscreen
            self?.updateFullscreenStateAndApply(animated: true)
        }
        .store(in: &cancellables)
    }

    private func applyCollectionBehavior() {
        collectionBehavior = preferences.windowSpaceBehavior.collectionBehavior(includesFullScreenAuxiliary: true)
    }

    private func updatePointerScreenMonitoring() {
        if let globalPointerMonitor {
            NSEvent.removeMonitor(globalPointerMonitor)
            self.globalPointerMonitor = nil
        }
        if let localPointerMonitor {
            NSEvent.removeMonitor(localPointerMonitor)
            self.localPointerMonitor = nil
        }

        guard followsPointer else { return }

        let pointerEvents: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel]
        if PermissionsService.shared.accessibility == .granted {
            globalPointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: pointerEvents) { [weak self] _ in
                self?.handlePointerScreenChangeIfNeeded()
            }
        }
        localPointerMonitor = NSEvent.addLocalMonitorForEvents(matching: pointerEvents) { [weak self] event in
            self?.handlePointerScreenChangeIfNeeded()
            return event
        }
    }

    /// A hidden panel sits off-screen, where its tracking area can't fire, so
    /// the reveal runs off monitored pointer movement instead. When autohide
    /// is inactive the panel is always visible and nothing depends on where
    /// the pointer is, so a global `.mouseMoved` monitor would wake Docky on
    /// every system-wide pointer move for nothing — only keep it installed
    /// while autohide can actually hide us. Re-synced from
    /// `applyEffectiveVisibility` whenever that condition changes.
    private func updateRevealMonitoring() {
        let shouldMonitor = effectivelyAutohides
        let isMonitoring = globalDragRevealMonitor != nil || localDragRevealMonitor != nil
        guard shouldMonitor != isMonitoring else { return }

        if let globalDragRevealMonitor {
            NSEvent.removeMonitor(globalDragRevealMonitor)
            self.globalDragRevealMonitor = nil
        }
        if let localDragRevealMonitor {
            NSEvent.removeMonitor(localDragRevealMonitor)
            self.localDragRevealMonitor = nil
        }

        guard shouldMonitor else { return }

        let revealEvents: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        ]
        globalDragRevealMonitor = NSEvent.addGlobalMonitorForEvents(matching: revealEvents) { [weak self] _ in
            self?.pointerDidMove()
        }
        localDragRevealMonitor = NSEvent.addLocalMonitorForEvents(matching: revealEvents) { [weak self] event in
            self?.pointerDidMove()
            return event
        }
    }

    private func handlePointerScreenChangeIfNeeded() {
        guard followsPointer else { return }
        let nextScreenFrame = targetScreen()?.frame
        guard nextScreenFrame != lastPointerScreenFrame else { return }
        lastPointerScreenFrame = nextScreenFrame
        DispatchQueue.main.async { [weak self] in
            self?.applyCurrentFrame(animated: false)
            self?.updateFullscreenStateAndApply(animated: true)
        }
    }

    /// Checks where the pointer is after it moved, whoever noticed: a monitor,
    /// the window's tracking area or the poll. They all ask the same question,
    /// so they cannot contradict each other.
    func pointerDidMove() {
        let isOnDock = isPointerOverDock
        if isOnDock != isPointerOnDock {
            if isOnDock {
                pointerDidEnterDock()
            } else {
                pointerDidLeaveDock()
            }
        } else if !isOnDock, hideWorkItem == nil {
            // Something that held the dock can have ended without a word.
            scheduleHideIfNeeded()
        }
    }

    private func pointerDidEnterDock() {
        isPointerOnDock = true
        cancelHide()

        guard effectivelyAutohides else { return }

        if shouldDwellBeforeReveal {
            scheduleFullscreenReveal()
            return
        }

        setVisibility(.visible, animated: true)
    }

    private func pointerDidLeaveDock() {
        isPointerOnDock = false
        fullscreenRevealWorkItem?.cancel()
        fullscreenRevealWorkItem = nil
        // The view hears of it later. Until then the tile would take the closed
        // preview as a reason to show its label.
        container?.updateHoveredTile()
        WindowPreviewWindowController.shared.pointerDidLeave(self)
        scheduleHideIfNeeded()
    }

    private var shouldDwellBeforeReveal: Bool {
        isContentOverlapActive
            && visibilityState == .hidden
            && preferences.fullscreenRevealDelay > 0
    }

    private func scheduleFullscreenReveal() {
        fullscreenRevealWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // A dock that was still leaving may have moved out from under it.
            self.isPointerOnDock = self.isPointerOverDock
            guard self.isPointerOnDock, self.effectivelyAutohides else { return }
            self.setVisibility(.visible, animated: true)
        }
        fullscreenRevealWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + preferences.fullscreenRevealDelay, execute: workItem)
    }

    /// Whether the pointer is on the dock itself, or on the strip along the
    /// display edge that brings it back. The rest of the window is empty.
    private var isPointerOverDock: Bool {
        let location = NSEvent.mouseLocation
        if revealTriggerZone.contains(location) { return true }
        // A faded-out dock still has its frame on a display, where the pointer
        // can cross it. Only its edge brings it back.
        guard visibilityState == .visible || !(fadesWhenHidden || isOutOfSight),
              let container else {
            return false
        }
        // A dock that is coming in counts as there already, or a pointer that
        // is faster would have left it. One that is leaving counts where it is.
        let isVisible = visibilityState == .visible
        let origin = isVisible ? slide.target?.origin ?? frame.origin : frame.origin
        return container.isOverDock(
            windowPoint: CGPoint(x: location.x - origin.x, y: location.y - origin.y),
            edgeReach: isVisible ? distanceToDisplayEdge : 0,
            awayReach: isVisible ? companionReach : nil
        )
    }

    /// The space between a revealed dock and its display edge. The pointer
    /// crosses it on the way from the edge to the dock, which must not count
    /// as leaving.
    private var distanceToDisplayEdge: CGFloat {
        guard doca.isFloating else { return edgeGap }
        guard let chrome = floatingChromeFrame, let display = targetScreen()?.frame else { return 0 }
        let distance = switch layout.snapshot.position {
        case .bottom: chrome.minY - display.minY
        case .top: display.maxY - chrome.maxY
        case .left: chrome.minX - display.minX
        case .right: display.maxX - chrome.maxX
        }
        return max(0, distance)
    }

    /// How far `hoverCompanion` extends past this window, away from the edge.
    private var companionReach: CGFloat? {
        guard let hoverCompanion, hoverCompanion.isVisible else { return nil }
        let companion = hoverCompanion.frame
        return switch layout.snapshot.position {
        case .bottom: companion.maxY - frame.maxY
        case .top: frame.minY - companion.minY
        case .left: companion.maxX - frame.maxX
        case .right: frame.minX - companion.minX
        }
    }

    func beginInteraction() {
        activeInteractionCount += 1
        cancelHide()

        guard effectivelyAutohides else { return }
        setVisibility(.visible, animated: true)
    }

    func endInteraction() {
        activeInteractionCount = max(0, activeInteractionCount - 1)
        scheduleHideIfNeeded()
    }

    private func applyEffectiveVisibility(animated: Bool) {
        cancelHide()
        // `effectivelyAutohides` may have just flipped (autohide pref,
        // fullscreen, or maximized state) — keep the reveal monitor in sync.
        updateRevealMonitoring()

        if effectivelyAutohides {
            let nextState: VisibilityState = shouldRemainVisible ? .visible : .hidden
            setVisibility(nextState, animated: animated)
            return
        }

        setVisibility(.visible, animated: animated)
    }

    private func scheduleHideIfNeeded() {
        cancelHide()

        guard effectivelyAutohides, visibilityState == .visible else { return }
        // The pointer can have gone anywhere while a menu or a panel was open.
        isPointerOnDock = isPointerOverDock
        guard !shouldRemainVisible else { return }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hideWorkItem = nil
            // It may be back already, without an event so far.
            self.isPointerOnDock = self.isPointerOverDock
            guard !self.shouldRemainVisible else { return }
            // Let a tile that was just removed from its menu finish leaving.
            guard !self.layout.tileMotion.isMoving else {
                self.scheduleHideIfNeeded()
                return
            }
            self.setVisibility(.hidden, animated: true)
        }
        hideWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + preferences.autohideWindowDelay, execute: workItem)
    }

    private func cancelHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    private var shouldRemainVisible: Bool {
        isPointerOnDock
            || activeInteractionCount > 0
            || isMenuOpen
            || (wasPressed && NSEvent.pressedMouseButtons & 1 != 0)
            || editMode.isActive
            || isDragHoldingDock
            // The Search widget is being typed in.
            || (isKeyWindow && Self.allowsKeyWindow)
    }

    /// A drag over the dock keeps it, and so does one that came out of a
    /// folder of the dock or that opened one. A drag that only passed by does
    /// not, even though it goes on.
    private var isDragHoldingDock: Bool {
        let drag = DockDragService.shared
        return drag.kind != nil
            && (drag.cursorLocation != nil || drag.springLoadedTileID != nil || drag.sourceFolderTileID != nil)
    }

    override func resignKey() {
        super.resignKey()
        scheduleHideIfNeeded()
    }

    private func setVisibility(_ state: VisibilityState, animated: Bool) {
        if state == .visible {
            fullscreenRevealWorkItem?.cancel()
            fullscreenRevealWorkItem = nil
        }

        // Re-requesting the current state must not touch the frame. During a
        // reveal the panel slides under the cursor, the content view's
        // tracking area fires `mouseEntered`, and `pointerDidEnterDock`
        // asks for `.visible` again while the slide is still in flight. A
        // non-animated request would cut that slide short. Layout-input
        // changes already re-apply the frame through their own observers, so
        // nothing is lost by returning early.
        guard visibilityState != state else { return }

        visibilityState = state
        isArriving = state == .visible
        applyCurrentFrame(animated: animated)
        TileTooltipController.shared.update()
    }

    private func applyCurrentFrame(animated: Bool) {
        applyCurrentFrame(animated: animated, duration: nil)
    }

    private func applyCurrentFrame(animated: Bool, duration: TimeInterval?) {
        // The pointer owns the frame during a drag; it is applied at the end.
        guard !isDraggingFloatingDock else { return }
        // Its display is gone, and the coordinator is about to remove it.
        // Falling back to another display would put two docks there.
        if mirroredDisplay != nil, targetScreen() == nil { return }

        let resolvedScreen = targetScreen() ?? screen ?? NSScreen.main
        let screenBounds = resolvedScreen?.frame ?? .zero
        lastPointerScreenFrame = screenBounds
        // Vertical full-axis used to span `screen.frame` and slipped
        // behind the menu bar (and the system Dock, when shown). Use
        // `visibleFrame` for vertical positions so axis length and
        // origin centering are computed against the same clamped
        // rect — the dock then sits exactly between the menu bar
        // and the system Dock without any per-edge offset math.
        // Horizontal positions stay anchored to `screen.frame` so a
        // top dock keeps anchoring to the top edge, etc.
        let usableBounds = resolvedScreen?.dockUsableFrame ?? screenBounds
        // Window-frame math needs the *total* horizontal and vertical
        // padding the chrome view leaves around itself inside the panel.
        // Per-edge insets live in `DockyPreferences`; full-axis mode
        // forces them to zero so the chrome bleeds to the panel border.
        let fullAxis = preferences.effectiveWindowAxisSizing == .fullAxis
        var windowInsets = fullAxis ? EdgeInsets() : EdgeInsets(
            top: preferences.effectiveWindowContentInsetTop,
            leading: preferences.effectiveWindowContentInsetLeading,
            bottom: preferences.effectiveWindowContentInsetBottom,
            trailing: preferences.effectiveWindowContentInsetTrailing
        )
        let horizontalContentPadding = windowInsets.leading + windowInsets.trailing
        let verticalContentPadding = windowInsets.top + windowInsets.bottom
        let isFloating = doca.isFloating
        let position = preferences.windowPosition.resolved(systemOrientation: dockSettings.orientation)
        // A centered side dock keeps the system's own idea of the free area.
        // Anything that can reach the top has to clear a hidden menu bar too.
        let visibleBounds = isFloating || position == .top || doca.dockAlignment != .center
            ? usableBounds
            : resolvedScreen?.visibleFrame ?? screenBounds
        let baseTileSize = dockSettings.displayTileSize
        let baseTileHeight = baseTileSize + preferences.effectiveTileVerticalPadding * 2
        let externalAppDropPreview: AppTile? = {
            if case let .app(_, tile) = DockDragService.shared.kind { return tile }
            return nil
        }()
        let externalFolderDropPreview: FolderTile? = {
            // Only grow the chrome when there's an actual placement: cursor in the
            // trailing drop region with a resolved insertion index. Open-with mode
            // (over an app tile) and idle hovering both leave chrome unchanged.
            guard DockDragService.shared.documentTargetTileID == nil,
                  DockDragService.shared.destinationSection == .trailing,
                  DockDragService.shared.destinationIndex != nil,
                  case let .folder(_, tile) = DockDragService.shared.kind else {
                return nil
            }
            return tile
        }()
        let sizingTiles = TileContainerView.previewedTiles(
            from: tileStore.tiles,
            paletteDrag: editMode.paletteDrag,
            paletteDropDestination: editMode.paletteDropDestination,
            externalAppDropPreview: externalAppDropPreview,
            externalFolderDropPreview: externalFolderDropPreview
        )
        let naturalContentSize = TileContainerView.contentSize(
            tiles: sizingTiles,
            tileSize: baseTileSize,
            tileHeight: baseTileHeight,
            tileSpacing: preferences.effectiveTileSpacing,
            position: position
        )
        let alongAxisContentPadding = position.isVertical ? verticalContentPadding : horizontalContentPadding
        let layoutBounds = position.isVertical || isFloating ? visibleBounds : screenBounds
        let fullAvailableAxisLength = max(
            0,
            axisLength(of: layoutBounds.size, position: position) - alongAxisContentPadding
        )
        edgeDistance = isFloating ? 0 : CGFloat(doca.dockEdgeDistance)
        switch position {
        case .top: windowInsets.top += edgeDistance
        case .bottom: windowInsets.bottom += edgeDistance
        case .left: windowInsets.leading += edgeDistance
        case .right: windowInsets.trailing += edgeDistance
        }
        layout.setWindowInsets(windowInsets)
        // A dock that fills its edge has nothing left to align.
        let alignment: DockAlignment = isFloating
            || fullAxis
            || axisLength(of: naturalContentSize, position: position) > fullAvailableAxisLength - edgeDistance
            ? .center
            : doca.dockAlignment
        // An aligned dock keeps its distance from the corner as well.
        let unreservedAvailableAxisLength = alignment == .center
            ? fullAvailableAxisLength
            : fullAvailableAxisLength - edgeDistance
        let contentAvailableAxisLength = max(
            0,
            unreservedAvailableAxisLength
                - (shouldReserveStatusBarLength(
                    for: naturalContentSize,
                    availableAxisLength: unreservedAvailableAxisLength,
                    position: position
                ) ? reservedStatusBarLength : 0)
        )
        let availableAxisLength = preferences.effectiveWindowAxisSizing == .fullAxis
            ? unreservedAvailableAxisLength
            : contentAvailableAxisLength
        let compactsWidgetsForOverflow = shouldCompactWidgetsForOverflow(
            contentSize: naturalContentSize,
            availableAxisLength: availableAxisLength,
            position: position
        )
        let baseContentSize = TileContainerView.contentSize(
            tiles: sizingTiles,
            tileSize: baseTileSize,
            tileHeight: baseTileHeight,
            tileSpacing: preferences.effectiveTileSpacing,
            position: position,
            compactWidgets: compactsWidgetsForOverflow
        )
        let contentScale = overflowContentScale(
            for: baseContentSize,
            availableAxisLength: availableAxisLength,
            position: position
        )
        layout.setContentScale(contentScale)
        layout.setCompactsWidgetsForOverflow(compactsWidgetsForOverflow)

        let scaledTileSize = baseTileSize * contentScale
        let scaledTileHeight = scaledTileSize + (preferences.effectiveTileVerticalPadding * contentScale * 2)
        let scaledTileSpacing = preferences.effectiveTileSpacing * contentScale
        let displayedContentSize = TileContainerView.contentSize(
            tiles: sizingTiles,
            tileSize: scaledTileSize,
            tileHeight: scaledTileHeight,
            tileSpacing: scaledTileSpacing,
            position: position,
            compactWidgets: compactsWidgetsForOverflow,
            edgePadding: TileContainerView.edgePadding * contentScale
        )
        let displayedChromeAxisLength = preferences.effectiveWindowAxisSizing == .fullAxis
            ? availableAxisLength
            : min(axisLength(of: displayedContentSize, position: position), availableAxisLength)
        layout.setChromeSize(displayedChromeSize(
            for: displayedContentSize,
            displayedAxisLength: displayedChromeAxisLength,
            position: position
        ))
        // Keep the chrome stretched across the current dock axis even when the
        // tile layout itself remains content-sized.
        let displayedAxisLength = availableAxisLength
        // Magnified icons render beyond the chrome's natural cross-axis
        // extent. We grow only the window, not the chrome rect, so the
        // chrome itself keeps its resting shape and the icons spill into
        // the headroom above (or beside, on a vertical dock) it. Peak
        // size is the UNscaled `largeSize` even when overflow has shrunk
        // the resting tiles, so headroom is measured from the scaled
        // chrome height up to that fixed peak.
        headroom = DockHeadroom(
            tileSize: scaledTileSize,
            magnifiedSize: dockSettings.magnification ? dockSettings.largeSize : nil
        )
        let windowContentSize = position.isVertical
            ? CGSize(width: displayedContentSize.width + headroom.depth, height: displayedContentSize.height)
            : CGSize(width: displayedContentSize.width, height: displayedContentSize.height + headroom.depth)
        let width = displayedWindowWidth(
            for: windowContentSize,
            displayedAxisLength: displayedAxisLength,
            availableAxisLength: availableAxisLength,
            horizontalContentPadding: horizontalContentPadding,
            position: position
        )
        let height = displayedWindowHeight(
            for: windowContentSize,
            displayedAxisLength: displayedAxisLength,
            verticalContentPadding: verticalContentPadding,
            position: position
        )
        if isFloating {
            applyFloatingFrame(
                chromeSize: layout.snapshot.chromeSize,
                preferredEdge: position,
                screen: resolvedScreen,
                usableBounds: usableBounds
            )
            return
        }
        floatingChromeFrame = nil

        let dockSize = CGSize(width: width, height: height)
        let dockOrigin = DockPlacement.origin(
            size: dockSize,
            screen: screenBounds,
            visible: visibleBounds,
            edge: position,
            alignment: alignment,
            edgeDistance: edgeDistance
        )
        let shownFrame = DockPlacement.reachingEdge(
            CGRect(origin: dockOrigin, size: dockSize),
            edge: position,
            distance: edgeDistance
        )
        let size = shownFrame.size
        edgeGap = position == .top ? screenBounds.maxY - visibleBounds.maxY : 0
        let hiddenOrigin = DockPlacement.hiddenOrigin(
            shown: shownFrame.origin,
            size: size,
            screen: screenBounds,
            edge: position
        )
        fadesWhenHidden = NSScreen.screens.contains {
            $0 != resolvedScreen && $0.frame.intersects(CGRect(origin: hiddenOrigin, size: size))
        }

        let restFrame = CGRect(origin: visibilityState == .hidden ? hiddenOrigin : shownFrame.origin, size: size)
        revealTriggerZone = DockPlacement.revealZone(
            edge: position,
            screen: screenBounds,
            dock: restFrame,
            thickness: revealTriggerThickness
        )
        let growth: MagnificationGrowth = switch alignment {
        case .start: .fromLeading
        case .center: .centered
        case .end: .fromTrailing
        }
        layout.setArrangement(position: position, alignment: alignment, magnificationGrowth: growth)

        // The window can stop short of the screen edge along the dock's
        // axis: a vertical window is only as long as the dock, and a
        // horizontal one gives up `reservedStatusBarLength` once the dock
        // overflows. Magnified icons near the ends would then be cut off by
        // the window. Stretch the window to the whole edge and let the view
        // pad itself back to the resting spot.
        let extendsAlongAxis = headroom.magnification > 0 && !fullAxis
        let frame: CGRect
        if !extendsAlongAxis {
            frame = restFrame
        } else if position.isVertical {
            frame = CGRect(x: restFrame.minX, y: layoutBounds.minY, width: restFrame.width, height: layoutBounds.height)
        } else {
            frame = CGRect(x: layoutBounds.minX, y: restFrame.minY, width: layoutBounds.width, height: restFrame.height)
        }
        let outOfSightOrigin = DockPlacement.outOfSightOrigin(
            hidden: position.isVertical
                ? CGPoint(x: hiddenOrigin.x, y: frame.minY)
                : CGPoint(x: frame.minX, y: hiddenOrigin.y),
            edge: position,
            emptyDepth: headroom.depth
        )
        applyFrame(
            frame,
            outOfSight: CGRect(origin: outOfSightOrigin, size: frame.size),
            rest: restFrame,
            position: position,
            animated: animated,
            duration: duration
        )
    }

    /// Lays out a dock that is not attached to an edge. Its window hugs the
    /// dock instead of spanning the display, with room on the sides and on
    /// the inward edge for magnified icons.
    private func applyFloatingFrame(
        chromeSize: CGSize,
        preferredEdge: DockEdge,
        screen: NSScreen?,
        usableBounds: CGRect
    ) {
        let screenBounds = screen?.frame ?? usableBounds
        let savedCenter = screen
            .flatMap { doca.floatingPositions[$0.displayUUID] }
            .map { DockPlacement.absolute($0, in: screenBounds) }
        let wantedOrigin = savedCenter.map {
            CGPoint(x: $0.x - chromeSize.width / 2, y: $0.y - chromeSize.height / 2)
        } ?? DockPlacement.origin(
            size: chromeSize,
            screen: usableBounds,
            visible: usableBounds,
            edge: preferredEdge,
            alignment: .center,
            edgeDistance: defaultFloatingDistance
        )
        let chrome = CGRect(
            origin: DockPlacement.clamp(wantedOrigin, size: chromeSize, to: usableBounds),
            size: chromeSize
        )
        let position = DockPlacement.growthEdge(
            center: CGPoint(x: chrome.midX, y: chrome.midY),
            isVertical: preferredEdge.isVertical,
            in: usableBounds
        )
        // The influence radius is 2.5 tiles, so magnified icons add up to about
        // 2.3 times what the largest one gains. Wide widgets grow by their
        // whole width, so leave room for one of those too.
        let maximumGrowth = headroom.magnification * 4.5
        layout.setArrangement(
            position: position,
            alignment: .center,
            magnificationGrowth: .floating(
                leadingRoom: position.isVertical ? usableBounds.maxY - chrome.maxY : chrome.minX - usableBounds.minX,
                trailingRoom: position.isVertical ? chrome.minY - usableBounds.minY : usableBounds.maxX - chrome.maxX,
                maximumGrowth: maximumGrowth
            )
        )

        let fullAxis = preferences.effectiveWindowAxisSizing == .fullAxis
        var rest = chrome
        if !fullAxis {
            rest.origin.x -= preferences.effectiveWindowContentInsetLeading
            rest.origin.y -= preferences.effectiveWindowContentInsetBottom
            rest.size.width += preferences.effectiveWindowContentInsetLeading + preferences.effectiveWindowContentInsetTrailing
            rest.size.height += preferences.effectiveWindowContentInsetTop + preferences.effectiveWindowContentInsetBottom
        }
        switch position {
        case .bottom: rest.size.height += headroom.depth
        case .top:
            rest.origin.y -= headroom.depth
            rest.size.height += headroom.depth
        case .left: rest.size.width += headroom.depth
        case .right:
            rest.origin.x -= headroom.depth
            rest.size.width += headroom.depth
        }

        edgeGap = 0
        fadesWhenHidden = true
        floatingChromeFrame = chrome
        revealTriggerZone = DockPlacement.revealZone(
            edge: position,
            screen: screenBounds,
            dock: chrome,
            thickness: revealTriggerThickness
        )
        // Not animated: the dock grows around its center, and the tiles
        // animate themselves into the new length.
        // A tile that is leaving still takes some of its room after the dock's
        // own length has changed, so the window is longer even when nothing
        // can be magnified.
        let sideRoom = max(maximumGrowth, 120)
        let frame = position.isVertical
            ? rest.insetBy(dx: 0, dy: -sideRoom)
            : rest.insetBy(dx: -sideRoom, dy: 0)
        applyFrame(
            frame,
            outOfSight: frame,
            rest: rest,
            position: position,
            animated: false,
            duration: nil
        )
    }

    /// Applies a window frame that may be longer than the dock. The dock view
    /// pads itself by the difference to stay at `restFrame`.
    ///
    /// - Parameter outOfSight: Where the dock slides to and from while it
    ///   hides, just past the edge. Its final hidden `frame` can be farther.
    private func applyFrame(
        _ frame: CGRect,
        outOfSight: CGRect,
        rest restFrame: CGRect,
        position: DockEdge,
        animated: Bool,
        duration: TimeInterval?
    ) {
        // Top-left origin, like the SwiftUI view that applies them.
        restFrameInsets = position.isVertical
            ? (
                leading: max(0, frame.maxY - restFrame.maxY),
                trailing: max(0, restFrame.minY - frame.minY),
                isVertical: true
            )
            : (
                leading: max(0, restFrame.minX - frame.minX),
                trailing: max(0, frame.maxX - restFrame.maxX),
                isVertical: false
            )
        layout.setAlongAxisInsets(
            leading: restFrameInsets.leading,
            trailing: restFrameInsets.trailing
        )
        applyFrame(
            DockPlacement.windowFrame(frame),
            outOfSight: DockPlacement.windowFrame(outOfSight),
            animated: animated,
            duration: duration
        )
        notifyIfChromeChanged()
    }

    private func notifyIfChromeChanged() {
        let anchors = [companionFrame, chromeScreenFrame()]
        guard anchors != lastAnchors else { return }
        lastAnchors = anchors
        NotificationCenter.default.post(name: Self.chromeDidChangeNotification, object: self)
    }

    private func applyFrame(_ frame: CGRect, outOfSight: CGRect, animated: Bool, duration: TimeInterval?) {
        let isHidden = visibilityState == .hidden
        let targetAlpha: CGFloat = isHidden && fadesWhenHidden ? 0 : 1
        let slideDuration = duration ?? autohideAnimationDuration

        // Nobody sees a hidden dock change, so it does not take the time.
        guard animated, hasResolvedInitialFrame, slideDuration > 0, !(isHidden && isOutOfSight),
              let slideScreen = targetScreen() ?? screen ?? NSScreen.main else {
            hasResolvedInitialFrame = true
            settle(at: frame, alpha: targetAlpha)
            return
        }

        if isOutOfSight {
            isOutOfSight = false
            // Coming back from the parking spot: fade in at the final place
            // instead of sliding across the displays.
            place(isParked ? frame : outOfSight)
            isParked = false
        }

        var target = isHidden ? outOfSight : frame
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // Only the fade is left, and a dock that does not fade just
            // comes and goes.
            guard targetAlpha != alphaValue else {
                settle(at: frame, alpha: targetAlpha)
                return
            }
            if isHidden { target = self.frame } else { place(frame) }
        }

        guard slide.isRunning || self.frame != target || alphaValue != targetAlpha else {
            settle(at: frame, alpha: targetAlpha)
            return
        }

        slide.slide(
            to: target,
            alpha: targetAlpha,
            duration: slideDuration,
            // A duration of its own means the dock changes shape in place.
            curve: duration != nil ? .resize : isHidden ? .hide : .reveal,
            on: slideScreen
        ) { [weak self] in
            self?.settle(at: frame, alpha: targetAlpha)
        }
    }

    /// Puts the dock where it belongs right away, and ends any slide.
    private func settle(at frame: CGRect, alpha: CGFloat) {
        slide.cancel()
        isArriving = false
        place(frame)
        if alphaValue != alpha { alphaValue = alpha }
        isOutOfSight = visibilityState == .hidden
        isParked = false
        if isOutOfSight, fadesWhenHidden { park() }
        // No event tells that the dock came in under a pointer that rests, or
        // went away from it.
        if isOutOfSight { container?.setHoveredTile(nil) } else { container?.startPointerPolling() }
        // The last step of a slide can be a jump. The label heard of that move
        // while the dock was still arriving, and hears of no other.
        TileTooltipController.shared.update()
    }

    /// Moves a faded-out dock past every display. Left where it is, the
    /// invisible window could still take clicks meant for what is under it.
    private func park() {
        isParked = true
        let leftEdge = NSScreen.screens.map(\.frame.minX).min() ?? 0
        setFrameOrigin(CGPoint(x: leftEdge - frame.width - 100, y: frame.minY))
    }

    private var container: MainWindowContainerView? {
        contentView as? MainWindowContainerView
    }

    /// Tiles can come, go or grow under a pointer that rests.
    func tilesDidMove() {
        guard isPointerOnDock else { return }
        container?.startPointerPolling()
    }

    /// The tile under the pointer right now. `hoveredTileID` can be older, and
    /// does not change while the button is down.
    var tileUnderPointer: String? {
        container?.tile(atScreenPoint: NSEvent.mouseLocation)
    }

    /// The pointer in the coordinates of the tiles' frames. Between the tiles
    /// and the edge of the display it is the closest point on them.
    var pointerOnTiles: CGPoint? {
        container.map {
            layout.tileRow.movedOntoTiles($0.dockPoint(fromWindowPoint: convertPoint(fromScreen: NSEvent.mouseLocation)))
        }
    }

    /// For a click that is about to be used: it can come without a move that
    /// led to it.
    func updateHoveredTile(for event: NSEvent) {
        container?.updateHoveredTile(for: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            container?.updateHoveredTile(for: event)
            TilePressService.shared.press(layout.hoveredTileID.value.map(layout.sourceID(for:)))
        }
        if event.type == .scrollWheel, let target = edgeScrollTarget(for: event) {
            target.scrollWheel(with: event)
            return
        }
        if let event = movedOntoTiles(event) {
            // From the start, so the event monitors of the tiles see it too.
            NSApp.sendEvent(event)
            return
        }
        if event.type == .leftMouseDown, canDragFloatingDock(with: event) {
            trackFloatingDrag(from: event)
            return
        }
        // Dragging an icon out of the dock keeps the dock open.
        if event.type == .leftMouseDown { wasPressed = true }
        super.sendEvent(event)
        if event.type == .leftMouseUp, wasPressed {
            wasPressed = false
            pointerDidMove()
            container?.startPointerPolling()
        }
    }

    /// The view for a scroll between the tiles and the edge of the display. A
    /// gesture stays with the view it began on.
    private func edgeScrollTarget(for event: NSEvent) -> NSView? {
        let goesOn = !event.phase.isDisjoint(with: [.changed, .stationary, .ended, .cancelled]) || !event.momentumPhase.isEmpty
        if !goesOn { scrolledFromEdge = container?.scrollTarget(atWindowPoint: event.locationInWindow) }
        return scrolledFromEdge
    }

    /// A click or a drag between the tiles and the edge of the display, as if
    /// it was on the tile. Nil for every other event.
    private func movedOntoTiles(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseDragged, .rightMouseUp: break
        default: return nil
        }
        guard let location = container?.pointOnTiles(fromWindowPoint: event.locationInWindow),
              location != event.locationInWindow else { return nil }
        return NSEvent.mouseEvent(
            with: event.type,
            location: location,
            modifierFlags: event.modifierFlags,
            timestamp: event.timestamp,
            windowNumber: windowNumber,
            context: nil,
            eventNumber: event.eventNumber,
            clickCount: event.clickCount,
            pressure: event.pressure
        )
    }

    // MARK: Floating drag

    private func canDragFloatingDock(with event: NSEvent) -> Bool {
        guard doca.isFloating,
              !doca.isFloatingPositionLocked,
              visibilityState == .visible,
              // Control-click opens the context menu.
              !event.modifierFlags.contains(.control),
              let chrome = floatingChromeFrame,
              chrome.contains(convertPoint(toScreen: event.locationInWindow)) else {
            return false
        }
        return container?.isBackground(atWindowPoint: event.locationInWindow) == true
    }

    /// Follows the pointer until the button is released. `performDrag` would
    /// do this too, but it works on the window, which is larger than the dock,
    /// and lets the dock leave the display.
    private func trackFloatingDrag(from mouseDown: NSEvent) {
        guard let startFrame = floatingChromeFrame else { return }
        let startPointer = NSEvent.mouseLocation
        var display = targetScreen()
        var mouseUp: NSEvent?

        beginInteraction()
        while let event = nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp],
            until: .distantFuture,
            inMode: .eventTracking,
            dequeue: true
        ) {
            if event.type == .leftMouseUp {
                mouseUp = event
                break
            }
            let pointer = NSEvent.mouseLocation
            let offset = CGPoint(x: pointer.x - startPointer.x, y: pointer.y - startPointer.y)
            if !isDraggingFloatingDock {
                guard hypot(offset.x, offset.y) >= 3 else { continue }
                isDraggingFloatingDock = true
                layout.magnification.clearPointer()
            }

            display = targetScreen()
            guard let bounds = display?.dockUsableFrame, let chrome = floatingChromeFrame else { continue }
            let origin = DockPlacement.clamp(
                CGPoint(x: startFrame.minX + offset.x, y: startFrame.minY + offset.y),
                size: chrome.size,
                to: bounds
            )
            setFrameOrigin(CGPoint(
                x: frame.minX + origin.x - chrome.minX,
                y: frame.minY + origin.y - chrome.minY
            ))
            floatingChromeFrame = CGRect(origin: origin, size: chrome.size)
            notifyIfChromeChanged()
        }
        endInteraction()

        guard isDraggingFloatingDock else {
            // It was a click after all.
            super.sendEvent(mouseDown)
            if let mouseUp { super.sendEvent(mouseUp) }
            return
        }
        isDraggingFloatingDock = false
        if let display, let chrome = floatingChromeFrame {
            doca.floatingPositions[display.displayUUID] = DockPlacement.relative(
                CGPoint(x: chrome.midX, y: chrome.midY),
                to: display.frame
            )
        }
        applyCurrentFrame(animated: false)
    }

    private var autohideAnimationDuration: TimeInterval {
        min(max(0, preferences.autohideAnimationDuration), 1)
    }

    private func overflowContentScale(
        for contentSize: CGSize,
        availableAxisLength: CGFloat,
        position: ResolvedDockWindowPosition
    ) -> CGFloat {
        guard preferences.overflowBehavior == .rescale, availableAxisLength > 0 else {
            return 1
        }

        let contentAxisLength = axisLength(of: contentSize, position: position)
        guard contentAxisLength > 0 else { return 1 }
        return min(1, availableAxisLength / contentAxisLength)
    }

    private func shouldCompactWidgetsForOverflow(
        contentSize: CGSize,
        availableAxisLength: CGFloat,
        position: ResolvedDockWindowPosition
    ) -> Bool {
        guard preferences.overflowBehavior == .rescale, availableAxisLength > 0 else {
            return false
        }

        return axisLength(of: contentSize, position: position) > availableAxisLength
    }

    private func axisLength(of size: CGSize, position: ResolvedDockWindowPosition) -> CGFloat {
        position.isVertical ? size.height : size.width
    }

    private func shouldReserveStatusBarLength(
        for contentSize: CGSize,
        availableAxisLength: CGFloat,
        position: ResolvedDockWindowPosition
    ) -> Bool {
        axisLength(of: contentSize, position: position) > availableAxisLength
    }

    private var reservedStatusBarLength: CGFloat {
        NSStatusBar.system.thickness * 4
    }

    private func displayedWindowWidth(
        for contentSize: CGSize,
        displayedAxisLength: CGFloat,
        availableAxisLength: CGFloat,
        horizontalContentPadding: CGFloat,
        position: ResolvedDockWindowPosition
    ) -> CGFloat {
        if position.isVertical {
            return contentSize.width + horizontalContentPadding
        }

        let visibleAxisLength = availableAxisLength > 0
            ? min(max(minimumWidth, displayedAxisLength), availableAxisLength)
            : max(minimumWidth, displayedAxisLength)
        return visibleAxisLength + horizontalContentPadding
    }

    private func displayedWindowHeight(
        for contentSize: CGSize,
        displayedAxisLength: CGFloat,
        verticalContentPadding: CGFloat,
        position: ResolvedDockWindowPosition
    ) -> CGFloat {
        if position.isVertical {
            return displayedAxisLength + verticalContentPadding
        }

        return contentSize.height + verticalContentPadding
    }

    private func displayedChromeSize(
        for contentSize: CGSize,
        displayedAxisLength: CGFloat,
        position: ResolvedDockWindowPosition
    ) -> CGSize {
        if position.isVertical {
            return CGSize(width: contentSize.width, height: displayedAxisLength)
        }

        return CGSize(width: displayedAxisLength, height: contentSize.height)
    }

    /// With a dock on every display there is nothing to follow.
    private var followsPointer: Bool {
        mirroredDisplay == nil
            && !doca.showsOnAllDisplays
            && preferences.windowDisplayTarget == .displayContainingPointer
    }

    private func targetScreen() -> NSScreen? {
        if let mirroredDisplay {
            return NSScreen.screens.first { $0.displayUUID == mirroredDisplay }
        }
        if doca.showsOnAllDisplays {
            return NSScreen.screens.first ?? NSScreen.main
        }
        switch preferences.windowDisplayTarget {
        case .primaryDisplay:
            return NSScreen.screens.first ?? NSScreen.main
        case .displayContainingPointer:
            return NSScreen.containing(NSEvent.mouseLocation)
                ?? screen
                ?? NSScreen.main
                ?? NSScreen.screens.first
        }
    }

    private func updateFullscreenStateAndApply(animated: Bool) {
        let observation = computeContentOverlapStateOnTargetScreen()
        let fullscreenChanged = observation.isFullscreen != isFullscreenActiveOnTargetScreen
        let maximizedChanged = observation.isMaximized != isMaximizedActiveOnTargetScreen
        guard fullscreenChanged || maximizedChanged else { return }
        isFullscreenActiveOnTargetScreen = observation.isFullscreen
        isMaximizedActiveOnTargetScreen = observation.isMaximized
        applyEffectiveVisibility(animated: animated)
    }

    private func scheduleFullscreenRecheck() {
        fullscreenRecheckWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.updateFullscreenStateAndApply(animated: true)
        }
        fullscreenRecheckWorkItem = workItem
        // Long enough to cover the macOS fullscreen exit animation, which can
        // run up to ~750 ms with reduce-motion off.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: workItem)
    }

    private struct ContentOverlapObservation {
        let isFullscreen: Bool
        let isMaximized: Bool
    }

    private func computeContentOverlapStateOnTargetScreen() -> ContentOverlapObservation {
        guard let screen = targetScreen(),
              let primaryScreenHeight = NSScreen.screens.first?.frame.height
        else {
            return ContentOverlapObservation(isFullscreen: false, isMaximized: false)
        }

        let listOptions: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(listOptions, kCGNullWindowID) as? [[String: Any]] else {
            return ContentOverlapObservation(isFullscreen: false, isMaximized: false)
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frame = screen.frame
        let visibleFrame = screen.visibleFrame
        let dockSide = layout.snapshot.position
        var fullscreenCandidate = false
        var foundMaximized = false
        var fullscreenCandidatePIDs = Set<pid_t>()

        for info in windows {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }

            let ownerPID = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            if ownerPID == ownPID {
                continue
            }

            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cgBounds = CGRect(dictionaryRepresentation: boundsDict)
            else { continue }

            // CGWindow uses a flipped Y axis with origin at the top-left of the
            // primary display; convert back to NSScreen space before comparing.
            let nsBounds = CGRect(
                x: cgBounds.minX,
                y: primaryScreenHeight - cgBounds.maxY,
                width: cgBounds.width,
                height: cgBounds.height
            )

            // Fullscreen: window covers the entire NSScreen.frame (including
            // the menubar area). Maximized: window fills a full axis of the
            // visibleFrame flush against Docky's edge, so it falls behind
            // Docky. This catches a true maximize (all four edges flush) as
            // well as a half tile that spans the full axis touching Docky
            // (e.g. tiled right with Docky on the right, or tiled top with
            // Docky on either side), which a strict visibleFrame match misses.
            if Self.rect(nsBounds, matches: frame) {
                fullscreenCandidate = true
                if let ownerPID { fullscreenCandidatePIDs.insert(ownerPID) }
            } else if Self.fillsFullAxisBehindDock(nsBounds, visibleFrame: visibleFrame, dockSide: dockSide) {
                foundMaximized = true
            }
        }

        let foundFullscreen = fullscreenCandidate
            && registryReportsFullscreenWindow(
                candidatePIDs: fullscreenCandidatePIDs,
                matching: frame,
                primaryScreenHeight: primaryScreenHeight
            )

        return ContentOverlapObservation(isFullscreen: foundFullscreen, isMaximized: foundMaximized)
    }

    private func registryReportsFullscreenWindow(
        candidatePIDs: Set<pid_t>,
        matching frame: CGRect,
        primaryScreenHeight: CGFloat
    ) -> Bool {
        func fills(_ window: AppWindow) -> Bool {
            guard !window.isMinimized, let axFrame = window.frame else { return false }
            let nsFrame = CGRect(
                x: axFrame.minX,
                y: primaryScreenHeight - axFrame.maxY,
                width: axFrame.width,
                height: axFrame.height
            )
            return Self.rect(nsFrame, matches: frame, tolerance: 2)
        }

        for pid in candidatePIDs {
            if WindowRegistry.shared.liveWindows(for: pid).contains(where: fills) {
                return true
            }
        }

        return WindowRegistry.shared.windows.contains(where: fills)
    }

    private static func rect(_ a: CGRect, matches b: CGRect, tolerance: CGFloat = 1) -> Bool {
        abs(a.minX - b.minX) < tolerance
            && abs(a.minY - b.minY) < tolerance
            && abs(a.width - b.width) < tolerance
            && abs(a.height - b.height) < tolerance
    }

    /// True when `rect` fills a full axis of `visibleFrame` (at least three
    /// edges flush, i.e. a half tile or full maximize) AND is flush against
    /// the edge Docky occupies, meaning it extends into Docky's strip. A
    /// window with a non-flush edge on Docky's side (e.g. tiled to the
    /// opposite half) stays clear and returns false.
    private static func fillsFullAxisBehindDock(
        _ rect: CGRect,
        visibleFrame: CGRect,
        dockSide: ResolvedDockWindowPosition,
        tolerance: CGFloat = 2
    ) -> Bool {
        let flushLeft = abs(rect.minX - visibleFrame.minX) < tolerance
        let flushRight = abs(rect.maxX - visibleFrame.maxX) < tolerance
        let flushBottom = abs(rect.minY - visibleFrame.minY) < tolerance
        let flushTop = abs(rect.maxY - visibleFrame.maxY) < tolerance

        let flushCount = [flushLeft, flushRight, flushBottom, flushTop].filter { $0 }.count
        guard flushCount >= 3 else { return false }

        switch dockSide {
        case .left: return flushLeft
        case .right: return flushRight
        case .bottom: return flushBottom
        case .top: return flushTop
        }
    }
}
