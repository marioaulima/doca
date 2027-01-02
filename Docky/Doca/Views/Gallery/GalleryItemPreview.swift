//
//  GalleryItemPreview.swift
//  Doca
//

import SwiftUI

/// Draws an item the way the dock does, at the dock's own size.
struct GalleryItemPreview: View {
    let item: GalleryItem
    let span: TileSpan

    private let preferences = DockyPreferences.shared

    var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .frame(height: tileSize)
    }

    @ViewBuilder
    private var content: some View {
        switch item.paletteItem {
        case .widget(_, .native(let widget)):
            NativeWidgetTileView(
                context: NativeWidgetContext(
                    widget: widget,
                    span: span.rawValue,
                    isExpanded: false,
                    isWithinStack: false,
                    settings: [:],
                    // Never the person's own clipboard.
                    isSample: true
                ),
                cornerRadius: cornerRadius
            )
        case .widget(let owner, let kind):
            WidgetTileView(
                tile: WidgetTile(
                    identifier: "gallery:\(item.id)",
                    title: item.entry.title,
                    kind: kind,
                    ownerBundleIdentifier: owner,
                    span: span
                ),
                cornerRadius: cornerRadius,
                renderedSpan: span,
                isWithinStack: false
            )
        case .smartStack:
            SmartStackTileView(
                tile: SmartStackTile(
                    identifier: "gallery:\(item.id)",
                    title: item.entry.title,
                    // The widgets a new stack starts with.
                    widgets: WidgetCatalog.smartStackRegistrations
                        .filter {
                            WidgetCatalog.defaultVisibleSmartStackOwnerBundleIdentifiers.contains($0.ownerBundleIdentifier)
                        }
                        .map { $0.makeTile() },
                    span: span
                ),
                cornerRadius: cornerRadius,
                renderedSpan: span
            )
        case .launchpad:
            appIcon(
                LaunchpadTile.spotlightBundleIdentifier,
                override: preferences.effectiveLaunchpadIconOverrideURL,
                padding: preferences.launchpadIconPaddingFraction
            )
        case .startMenu:
            appIcon(
                StartMenuTile.iconBundleIdentifier,
                override: preferences.effectiveStartMenuIconOverrideURL,
                padding: preferences.effectiveStartMenuIconOverridePadding
            )
        case .spacer, .flexibleSpacer, .divider:
            GalleryGapPreview(item: item.paletteItem, tileSize: tileSize)
        }
    }

    private func appIcon(_ bundleIdentifier: String, override: URL?, padding: CGFloat?) -> some View {
        AppTileView(
            tile: AppTile(bundleIdentifier: bundleIdentifier, displayName: item.entry.title),
            clipShape: preferences.effectiveTileClipShape,
            transparencyCompensationInset: 0,
            iconOverrideURL: override,
            iconOverridePaddingFraction: padding
        )
    }

    // MARK: Size

    /// The dock's tile size, kept within what fits the panel.
    private var tileSize: CGFloat {
        min(max(DockSettingsService.shared.displayTileSize, 40), 96)
    }

    /// Margin the dock leaves around a widget inside its tile.
    private var inset: CGFloat {
        preferences.effectiveWidgetContentPadding(for: span) ?? floor(tileSize * 3 / 32)
    }

    private var size: CGSize {
        switch item.paletteItem {
        case .widget, .smartStack:
            let count = CGFloat(span.rawValue)
            let width = tileSize * count + preferences.effectiveTileSpacing * (count - 1)
            return CGSize(width: width - inset * 2, height: tileSize - inset * 2)
        case .launchpad, .startMenu:
            return CGSize(width: tileSize, height: tileSize)
        case .spacer, .divider:
            return CGSize(width: tileSize * 2.1, height: tileSize)
        case .flexibleSpacer:
            return CGSize(width: tileSize * 2.8, height: tileSize)
        }
    }

    private var cornerRadius: CGFloat {
        let maximum = max(0, tileSize / 2 - inset)
        if let override = preferences.effectiveWidgetCornerRadius(for: span) {
            return min(override, maximum)
        }
        return preferences.effectiveTileClipShape.resolvedCornerRadius(base: tileSize * 0.225, maximum: maximum)
    }
}

/// Spacers and dividers are invisible on their own, so they are shown between
/// two blank tiles.
private struct GalleryGapPreview: View {
    let item: DockEditPaletteItem
    let tileSize: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            neighbor
            gap
                .frame(maxWidth: .infinity)
            neighbor
        }
    }

    @ViewBuilder
    private var gap: some View {
        switch item {
        case .divider:
            Capsule()
                .fill(.primary.opacity(0.45))
                .frame(width: 2, height: tileSize * 0.62)
        case .flexibleSpacer:
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: tileSize * 0.3, weight: .medium))
                .foregroundStyle(.secondary)
        default:
            RoundedRectangle(cornerRadius: tileSize * 0.18, style: .continuous)
                .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .frame(height: tileSize * 0.62)
        }
    }

    private var neighbor: some View {
        RoundedRectangle(cornerRadius: tileSize * 0.18, style: .continuous)
            .fill(.primary.opacity(0.14))
            .frame(width: tileSize * 0.62, height: tileSize * 0.62)
    }
}
