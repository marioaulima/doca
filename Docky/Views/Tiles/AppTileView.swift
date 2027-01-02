//
//  AppTileView.swift
//  Docky
//

import AppKit
import SwiftUI

struct AppTileView: View {
    let tile: AppTile
    let clipShape: DockClipShape
    let transparencyCompensationInset: CGFloat
    var iconOverrideURL: URL? = nil
    /// Optional padding fraction to use when `iconOverrideURL` is set —
    /// callers that supply a non-app override (e.g. the Launchpad tile)
    /// pass their own padding here, since per-bundle override padding
    /// only applies to real app overrides.
    var iconOverridePaddingFraction: CGFloat? = nil
    @Bindable private var preferences = DockyPreferences.shared

    private var status: AppTileStatus {
        TileStatusStore.shared.app(tile.bundleIdentifier)
    }

    private var isRunning: Bool {
        status.isRunning
    }

    private var isHidden: Bool {
        status.isHidden
    }

    /// Idle = running with no windows left open. Only trustworthy with
    /// Accessibility granted — without it the registry is empty and every
    /// running app would read as windowless.
    private var isIdle: Bool {
        guard isRunning, TileStatusStore.shared.isAccessibilityGranted else { return false }
        return !status.hasWindows
    }

    private var isDimmed: Bool {
        preferences.dimsIdleAppIcons && (isHidden || isIdle)
    }

    var body: some View {
        GeometryReader { proxy in
            iconView(in: proxy.size)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// How large an app's icon comes out in a tile of this size. Follows
    /// `baseIconView`.
    static func iconExtent(
        of bundleIdentifier: String,
        in size: CGFloat,
        clipShape: DockClipShape,
        transparencyCompensationInset inset: CGFloat
    ) -> CGFloat {
        let preferences = DockyPreferences.shared
        if preferences.effectiveAppIconOverrideURL(forBundleIdentifier: bundleIdentifier) != nil {
            let padding = preferences.appIconOverridePadding(forBundleIdentifier: bundleIdentifier)
            return padding > 0 ? size * (1 - 2 * padding) : size - 2 * inset
        }
        return clipShape == .circle ? size - 2 * (inset + 2) : size
    }

    @ViewBuilder
    private func iconView(in size: CGSize) -> some View {
        if shouldApplyCircleClip {
            ZStack {
                baseIconView(in: size)
                    .clipShape(Circle())
            }
            .dockyGlass()
            .padding(transparencyCompensationInset)
        } else {
            baseIconView(in: size)
        }
    }

    @ViewBuilder
    private func baseIconView(in size: CGSize) -> some View {
        let hasAppOverride = preferences.effectiveAppIconOverrideURL(forBundleIdentifier: tile.bundleIdentifier) != nil
        let hasOverride = iconOverrideURL != nil || hasAppOverride
        // Caller-supplied padding wins (used by the Launchpad tile);
        // otherwise fall back to the per-bundle override padding.
        let overridePaddingFraction: CGFloat = {
            if let explicit = iconOverridePaddingFraction { return explicit }
            return hasAppOverride
                ? preferences.appIconOverridePadding(forBundleIdentifier: tile.bundleIdentifier)
                : 0
        }()

        if overridePaddingFraction > 0 {
            // User-configured padding bypasses the transparent-edge
            // overshoot used for un-padded overrides: the user has
            // explicitly chosen how much breathing room they want, so
            // render the icon to fit `size` minus that inset.
            let pad = overridePaddingFraction * min(size.width, size.height)
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: shouldApplyCircleClip ? .fill : .fit)
                .padding(pad)
                .opacity(isDimmed ? 0.5 : 1)
        } else {
            let inset = shouldApplyCircleClip ? transparencyCompensationInset + 2 : 0
            let edgeInsets: CGFloat = hasOverride ? -transparencyCompensationInset * 4 : inset

            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: shouldApplyCircleClip ? .fill : .fit)
                .frame(width: size.width + edgeInsets / 2, height: size.height + edgeInsets / 2)
                .frame(width: size.width - edgeInsets * 2, height: size.height - edgeInsets * 2)
                .opacity(isDimmed ? 0.5 : 1)
        }
    }

    private var shouldApplyCircleClip: Bool {
        clipShape == .circle
    }

    private var icon: NSImage {
        if let iconOverrideURL,
           let image = IconCacheService.shared.image(forImageFileURL: iconOverrideURL) {
            return image
        }

        if let overrideURL = preferences.effectiveAppIconOverrideURL(forBundleIdentifier: tile.bundleIdentifier),
           let overrideImage = IconCacheService.shared.image(forImageFileURL: overrideURL) {
            return overrideImage
        }

        return IconCacheService.shared.icon(forBundleIdentifier: tile.bundleIdentifier)
    }
}
