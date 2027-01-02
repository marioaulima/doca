//
//  TileTooltip.swift
//  Doca
//

import AppKit
import Combine
import SwiftUI

/// The one label panel every dock tile shares.
///
/// Each tile used to own an `NSPopover` with its own hosting controller, so a
/// dock of 24 tiles kept 24 of them and opened a new window on every hover.
final class TileTooltipController {
    static let shared = TileTooltipController()

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private let host = NSHostingController(rootView: TileTooltipLabel(title: ""))
    private let panel: Panel
    private weak var anchor: NSView?
    private var edge = DockEdge.bottom
    private var title = ""
    private var size = CGSize.zero
    /// The anchor's window moving, which the anchor itself does not notice.
    private var windowMoves: AnyCancellable?

    private init() {
        panel = Panel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.contentViewController = host
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        host.sizingOptions = []
    }

    /// Shows the label beside `anchor`, or moves it there from another tile.
    /// From then on it follows the anchor.
    func show(_ newTitle: String, beside anchor: NSView, edge: DockEdge) {
        guard let window = anchor.window else { return }
        if self.anchor?.window !== window {
            windowMoves = NotificationCenter.default
                .publisher(for: NSWindow.didMoveNotification, object: window)
                .sink { [weak self] _ in self?.update() }
        }
        self.anchor = anchor
        self.edge = edge
        if newTitle != title {
            title = newTitle
            host.rootView = TileTooltipLabel(title: newTitle)
            size = host.sizeThatFits(in: CGSize(width: TooltipPlacement.maximumWidth, height: 100))
        }
        update()
    }

    /// Puts the label beside its tile as the tile is on screen right now. Takes
    /// it away while there is no tile to point at: one that opens or closes, or
    /// a dock that is on its way in or out.
    func update() {
        guard let anchor, let window = anchor.window else { return }
        let tile = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        guard (window as? MainWindow)?.isInPlace != false,
              TooltipPlacement.isFullSize(tile, of: anchor.bounds.size),
              let screen = window.screen ?? NSScreen.main else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        let frame = TooltipPlacement.frame(size: size, tile: tile, edge: edge, screen: screen.frame)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        if !panel.isVisible {
            panel.level = NSWindow.Level(window.level.rawValue + 1)
            panel.orderFrontRegardless()
        }
    }

    /// The tile under the label has a new frame. SwiftUI says so before it
    /// moves the view there, and lays the view out after that.
    func tileDidMove() {
        anchor?.needsLayout = true
    }

    fileprivate func didLayOut(_ view: NSView) {
        if view === anchor { update() }
    }

    /// Hides the label unless another tile took it over in the same pass, so
    /// it glides from tile to tile without blinking.
    func hide(from anchor: NSView) {
        guard self.anchor === anchor else { return }
        self.anchor = nil
        windowMoves = nil
        DispatchQueue.main.async { [self] in
            if self.anchor == nil { panel.orderOut(nil) }
        }
    }
}

private struct TileTooltipLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule(style: .circular))
            .overlay { Capsule(style: .circular).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5) }
    }
}

/// Reports where its tile is, and whether the tile wants its label shown.
struct TileTooltipPresenter: NSViewRepresentable {
    let title: String
    let isPresented: Bool
    let edge: DockEdge

    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            TileTooltipController.shared.didLayOut(self)
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil { TileTooltipController.shared.hide(from: self) }
        }
    }

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        if isPresented {
            TileTooltipController.shared.show(title, beside: view, edge: edge)
        } else {
            TileTooltipController.shared.hide(from: view)
        }
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: ()) {
        TileTooltipController.shared.hide(from: view)
    }
}
