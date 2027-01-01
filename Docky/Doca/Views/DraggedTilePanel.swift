//
//  DraggedTilePanel.swift
//  Doca
//

import AppKit
import SwiftUI

/// Carries the dragged icon. The dock's window is barely larger than the dock,
/// so an icon drawn inside it is cut off as soon as it leaves the row.
final class DraggedTilePanel {
    static let shared = DraggedTilePanel()

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private let panel: Panel
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    /// The icon's own frame, without the margin around it. The label sits
    /// beside this.
    private let iconArea = NSView()
    private var center = CGPoint.zero
    private var motion: Timer?
    private var onMotionEnd: (() -> Void)?

    private init() {
        panel = Panel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        host.sizingOptions = []
        host.wantsLayer = true
        host.autoresizingMask = [.width, .height]
        let container = NSView()
        container.addSubview(host)
        container.addSubview(iconArea)
        panel.contentView = container
    }

    func show(_ icon: some View, size: CGSize, center: CGPoint, above window: NSWindow?) {
        finishMotion()
        // Room for a badge, a shadow and the fanned icons of a group.
        let margin = max(size.width, size.height) * 0.5
        let panelSize = CGSize(width: size.width + margin * 2, height: size.height + margin * 2)
        panel.setContentSize(panelSize)
        host.frame = CGRect(origin: .zero, size: panelSize)
        iconArea.frame = CGRect(x: margin, y: margin, width: size.width, height: size.height)
        setIcon(icon)
        panel.alphaValue = 1
        panel.level = NSWindow.Level((window?.level ?? .mainMenu).rawValue + 1)
        move(to: center)
        host.layoutSubtreeIfNeeded()
        panel.orderFrontRegardless()
    }

    /// Changes what the panel carries, without moving it.
    func setIcon(_ icon: some View) {
        host.rootView = AnyView(icon.frame(width: host.frame.width, height: host.frame.height))
    }

    func move(to center: CGPoint) {
        self.center = center
        panel.setFrameOrigin(CGPoint(
            x: center.x - panel.frame.width / 2,
            y: center.y - panel.frame.height / 2
        ))
    }

    /// Uses the label every tile shares, which takes it from the tile under
    /// the pointer: that tile still counts as hovered during the drag.
    func setLabel(_ title: String?, edge: DockEdge) {
        if let title {
            TileTooltipController.shared.show(title, beside: iconArea, edge: edge)
        } else {
            TileTooltipController.shared.hide(from: iconArea)
        }
    }

    /// Flies the icon to its place in the dock. `target` is read on every step
    /// because the place is still moving while the other tiles make room. A
    /// tile that is new to the dock has none until the next layout.
    func land(at target: @escaping () -> CGPoint?, completion: @escaping () -> Void) {
        let start = center
        animate(completion: completion) { [weak self] progress in
            guard let self, let end = target() else { return }
            self.move(to: CGPoint(
                x: start.x + (end.x - start.x) * progress,
                y: start.y + (end.y - start.y) * progress
            ))
        }
    }

    /// Shrinks and fades the icon where it is.
    func dismiss() {
        animate { [weak self] progress in
            guard let self else { return }
            panel.alphaValue = 1 - progress
            let scale = 1 - progress * 0.6
            host.layer?.setAffineTransform(
                CGAffineTransform(translationX: host.bounds.midX * (1 - scale), y: host.bounds.midY * (1 - scale))
                    .scaledBy(x: scale, y: scale)
            )
        }
    }

    private func animate(
        completion: (() -> Void)? = nil,
        step: @escaping (CGFloat) -> Void
    ) {
        finishMotion()
        guard panel.isVisible else {
            completion?()
            return
        }
        TileTooltipController.shared.hide(from: iconArea)
        onMotionEnd = completion
        let start = CACurrentMediaTime()
        let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.2
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let linear = duration > 0 ? min(1, (CACurrentMediaTime() - start) / duration) : 1
                step(1 - pow(1 - linear, 3))
                if linear >= 1 { self?.finishMotion() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        motion = timer
    }

    /// Ends a landing or a fade, at once if a new drag interrupts it.
    private func finishMotion() {
        guard let motion else { return }
        motion.invalidate()
        self.motion = nil
        let completion = onMotionEnd
        onMotionEnd = nil
        completion?()
        panel.orderOut(nil)
        host.rootView = AnyView(EmptyView())
        host.layer?.setAffineTransform(.identity)
    }
}

/// Converts the tile canvas's SwiftUI frames to screen coordinates.
final class TileCanvasAnchor {
    fileprivate weak var view: NSView?

    /// - Parameters:
    ///   - point: In the same space as `origin`, the canvas's top left corner.
    func screenPoint(_ point: CGPoint, canvasOrigin origin: CGPoint) -> CGPoint? {
        guard let view, let window = view.window else { return nil }
        let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        return window.convertPoint(toScreen: view.convert(local, to: nil))
    }
}

struct TileCanvasAnchorView: NSViewRepresentable {
    let anchor: TileCanvasAnchor

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSView {
        let view = FlippedView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
    }
}
