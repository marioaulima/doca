//
//  GalleryOverlayView.swift
//  Doca
//

import SwiftUI

/// Covers the screen while the dock is being edited. A click outside the
/// gallery and the dock ends editing.
struct GalleryOverlayView: View {
    let model: GalleryModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(.rect)
                .onTapGesture { location in
                    // The dock's window lets clicks through where it is
                    // empty, such as between tiles.
                    guard !model.dockFrame.contains(location) else { return }
                    DockEditModeService.shared.exit()
                }
                .accessibilityHidden(true)

            GalleryPanelView(model: model)
                .frame(width: model.panelFrame.width, height: model.panelFrame.height)
                .offset(x: model.panelFrame.minX, y: model.panelFrame.minY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
    }
}
