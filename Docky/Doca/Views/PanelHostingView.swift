//
//  PanelHostingView.swift
//  Doca
//

import SwiftUI

/// For a panel that never becomes the key window. Without this, a click would
/// only count as the one that brings the window to the front.
final class PanelHostingView<Content: View>: NSHostingView<Content> {
    /// Written out for the optimizer's sake, see `ScrollHostingView`.
    deinit { }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
