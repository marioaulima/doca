//
//  PanelHostingView.swift
//  Doca
//

import SwiftUI

/// For a panel that never becomes the key window. Without this, a click would
/// only count as the one that brings the window to the front.
final class PanelHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
