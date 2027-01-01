//
//  TileMagnificationState.swift
//  Docky
//
//  Resolved magnification for the dock, kept outside the view tree.
//
//  The tile canvas used to read the pointer while building its views, so
//  every pointer move rebuilt and diffed every tile in the dock even though
//  only the few under the cursor change size. Now the canvas hands its
//  layout inputs here once (when they change), pointer moves resolve sizes
//  here, and each tile observes only its own size. A pointer move then
//  re-renders just the tiles whose size changed, plus the anchor offset.
//

import CoreGraphics
import Foundation
import Observation

/// Magnified icon side for one tile. Observed per tile so a size change
/// re-renders only that tile.
@Observable
final class TileMagnificationSlot {
    /// Nil while the tile sits at its resting size.
    fileprivate(set) var iconSize: CGFloat?
}

@Observable
final class TileMagnificationState {
    /// Inputs for resolving magnification that don't depend on the pointer.
    /// Built by the tile canvas whenever its layout changes.
    struct Context {
        var canvasOrigin: CGPoint
        var canvasAxisLength: CGFloat
        /// How the stack grows, which also says where the canvas aligns it.
        /// Nil for a dock that is shrunk to fit and has no room to grow. The
        /// canvas centers that one: it is shorter while a tile is dragged out.
        /// Must match the alignment the canvas actually renders with, or the
        /// cursor maps onto the wrong tiles.
        var growth: MagnificationGrowth?
        var isVertical: Bool
        var items: [DockMagnificationLayout.Item]
        var spacing: CGFloat
        var edgePadding: CGFloat
        var restIconSize: CGFloat
        var maxIconSize: CGFloat
        /// Along-axis extent of the item at an index once its icon side is
        /// magnified to the given size.
        var magnifiedExtent: (Int, CGFloat) -> CGFloat

        /// Length of the resting stack, with tiles that are opening or
        /// closing at their current size.
        var contentAxisLength: CGFloat {
            items.reduce(edgePadding * 2 - spacing) { $0 + ($1.restExtent + spacing) * $1.presence }
        }
    }

    /// Shift applied to the whole tile stack so the icon under the cursor
    /// stays put as its neighbors grow.
    private(set) var anchorOffset: CGFloat = 0

    @ObservationIgnored private var slots: [String: TileMagnificationSlot] = [:]
    @ObservationIgnored private var context: Context?
    @ObservationIgnored private var isResolveScheduled = false
    @ObservationIgnored private let pointer: DockMagnificationService
    @ObservationIgnored private let motion: TileMotionState

    init(pointer: DockMagnificationService, motion: TileMotionState) {
        self.pointer = pointer
        self.motion = motion
        pointer.onUpdate = { [weak self] in
            self?.resolve()
        }
    }

    func slot(for tileID: String) -> TileMagnificationSlot {
        if let slot = slots[tileID] {
            return slot
        }
        let slot = TileMagnificationSlot()
        slots[tileID] = slot
        return slot
    }

    /// Starts the gap a tile leaves at the tile's own size, or it would show at
    /// its resting size until the next resolve.
    func copySize(of tileID: String, to gapID: String) {
        slot(for: gapID).iconSize = slot(for: tileID).iconSize
    }

    /// Called while the canvas builds its views, so the resolve is deferred
    /// rather than mutating observed state in the middle of a view update.
    /// Nil means magnification is suppressed.
    func setContext(_ context: Context?) {
        self.context = context
        guard !isResolveScheduled else { return }
        isResolveScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isResolveScheduled = false
            resolve()
        }
    }

    func resolve() {
        guard var context, let location = pointer.pointerLocation else {
            apply(iconSizes: [:], anchorOffset: 0)
            return
        }
        for index in context.items.indices {
            context.items[index].presence = motion.presence(of: context.items[index].id)
        }

        // Pointer projected onto the dock axis, relative to the leading edge
        // of the tile stack so it compares directly with the tiles' rest
        // centers. The free space before the stack is removed from the
        // cursor first.
        let local = CGPoint(x: location.x - context.canvasOrigin.x, y: location.y - context.canvasOrigin.y)
        let cursorInCanvas = context.isVertical ? local.y : local.x
        // Negative for a moment while a tile leaves a canvas that is only as
        // long as the dock. The stack then sticks out evenly.
        let freeSpace = context.canvasAxisLength - context.contentAxisLength
        let leadingGap: CGFloat = switch context.growth {
        case .centered, .bounded, nil: freeSpace / 2
        case .fromTrailing: freeSpace
        case .fromLeading: 0
        }
        let cursor = cursorInCanvas - leadingGap

        if let growth = context.growth, growth != .centered {
            resolve(context, growth: growth, pointer: cursor)
            return
        }

        let resolved = magnifiedLayout(context, around: cursor)

        // Centered mode skips the anchor shift: the stack's own centering
        // already splits growth across both sides. A stack that fills the
        // canvas is shifted so the icon under the cursor stays put.
        apply(
            iconSizes: resolved.iconSizes.filter { $0.value > context.restIconSize },
            anchorOffset: context.growth == .centered
                ? 0
                : cursor - resolved.anchoredMag + resolved.totalGrowth / 2
        )
    }

    /// Resolves a dock that cannot grow evenly to both ends. The fixed end
    /// decides where the stack goes, so the magnified position is looked up
    /// instead of taken from the pointer.
    private func resolve(_ context: Context, growth: MagnificationGrowth, pointer: CGFloat) {
        let rest = MagnificationGrowth.restPosition(
            pointer: pointer,
            restLength: context.contentAxisLength
        ) { position in
            let candidate = magnifiedLayout(context, around: position)
            return candidate.anchoredMag + growth.leadingShift(growth: candidate.totalGrowth)
        }
        let resolved = magnifiedLayout(context, around: rest)

        // The canvas already aligns the stack to the fixed end. Only a bounded
        // dock, which the canvas centers, needs a shift.
        let offset: CGFloat = if case .bounded = growth {
            growth.leadingShift(growth: resolved.totalGrowth) + resolved.totalGrowth / 2
        } else {
            0
        }
        apply(
            iconSizes: resolved.iconSizes.filter { $0.value > context.restIconSize },
            anchorOffset: offset
        )
    }

    private func magnifiedLayout(_ context: Context, around cursor: CGFloat) -> DockMagnificationLayout {
        DockMagnificationLayout(
            items: context.items,
            spacing: context.spacing,
            edgePadding: context.edgePadding,
            restIconSize: context.restIconSize,
            model: DockMagnificationModel(
                baseSize: context.restIconSize,
                maxSize: context.maxIconSize,
                influenceRadius: context.restIconSize * 2.5,
                strength: pointer.strength,
                cursorAxisLocation: cursor
            ),
            cursor: cursor,
            magnifiedExtent: context.magnifiedExtent
        )
    }

    private func apply(iconSizes: [String: CGFloat], anchorOffset: CGFloat) {
        for (tileID, slot) in slots {
            let iconSize = iconSizes[tileID]
            if slot.iconSize != iconSize {
                slot.iconSize = iconSize
            }
        }
        if self.anchorOffset != anchorOffset {
            self.anchorOffset = anchorOffset
        }
    }
}
