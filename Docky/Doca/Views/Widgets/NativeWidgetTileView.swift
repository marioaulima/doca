//
//  NativeWidgetTileView.swift
//  Doca
//

import SwiftUI

/// What a widget needs to know to draw itself.
struct NativeWidgetContext {
    let widget: NativeWidget
    /// Width in dock tiles: 1, 2 or 3.
    let span: Int
    /// True in the larger panel that opens on hover.
    let isExpanded: Bool
    let isWithinStack: Bool
    let settings: WidgetSettings
    /// Shows made-up content instead of the person's own data. The gallery and
    /// the snapshot renderer use it.
    var isSample = false
}

/// Draws the shared surface and picks the view for one of Doca's widgets.
struct NativeWidgetTileView: View {
    let context: NativeWidgetContext
    let cornerRadius: CGFloat

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { WidgetSurface(cornerRadius: cornerRadius, isDetached: context.isExpanded) }
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
    }

    @ViewBuilder
    private var content: some View {
        switch context.widget {
        default:
            Image(systemName: context.widget.symbolName)
                .font(.title2.weight(.semibold))
        }
    }
}
