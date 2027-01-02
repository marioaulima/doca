//
//  TilePressService.swift
//  Docky
//
//  Tracks which dock tile is currently being pressed (mouse-down before
//  release) using a single NSEvent local monitor instead of a SwiftUI
//  gesture. The previous gesture-based tracker conflicted with the parent
//  reorder gesture and prevented tile drag; observing at the AppKit event
//  layer side-steps SwiftUI's gesture-claim contest entirely — local
//  monitors return the event unchanged so normal dispatch still happens.
//
//  Which tile that is comes from the dock's window, which knows the tile under
//  the pointer. A hover kept here as well could disagree with it.
//

import AppKit
import Combine
import Foundation
import OSLog

@MainActor
final class TilePressService: ObservableObject {
    static let shared = TilePressService()
    private static let logger = Logger(subsystem: "gt.quintero.Docky", category: "TilePress")

    @Published private(set) var pressedTileID: String?

    private var monitor: Any?
    private var releaseCheck: Timer?

    private init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            self?.release()
            return event
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    /// The left button went down on this tile, or on none.
    func press(_ tileID: String?) {
        Self.logger.info("press tile=\(tileID ?? "nil", privacy: .public)")
        pressedTileID = tileID
        guard tileID != nil, releaseCheck == nil else { return }
        // The mouse-up goes elsewhere when a menu, a drag or another app takes
        // the pointer, and the tile used to stay dark until the next click.
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if NSEvent.pressedMouseButtons & 1 == 0 { self?.release() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        releaseCheck = timer
    }

    /// The pointer is not on this tile any more.
    func release(_ tileID: String) {
        if pressedTileID == tileID { release() }
    }

    private func release() {
        releaseCheck?.invalidate()
        releaseCheck = nil
        if pressedTileID != nil { pressedTileID = nil }
    }
}
