//
//  TileTooltip.swift
//  Doca
//

import AppKit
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
    private var title = ""
    private var size = CGSize.zero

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
    func show(_ newTitle: String, beside anchor: NSView, edge: DockEdge) {
        guard let window = anchor.window, let screen = window.screen ?? NSScreen.main else { return }
        self.anchor = anchor
        if newTitle != title {
            title = newTitle
            host.rootView = TileTooltipLabel(title: newTitle)
            size = host.sizeThatFits(in: CGSize(width: TooltipPlacement.maximumWidth, height: 100))
        }
        let tile = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let frame = TooltipPlacement.frame(size: size, tile: tile, edge: edge, screen: screen.frame)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        if !panel.isVisible {
            panel.level = NSWindow.Level(window.level.rawValue + 1)
            panel.orderFrontRegardless()
        }
    }

    /// Hides the label unless another tile took it over in the same pass, so
    /// it glides from tile to tile without blinking.
    func hide(from anchor: NSView) {
        guard self.anchor === anchor else { return }
        self.anchor = nil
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
    /// Changes as magnification resizes the tile, so the label follows it.
    let tileSize: CGFloat

    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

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
