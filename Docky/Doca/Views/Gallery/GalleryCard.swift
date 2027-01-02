//
//  GalleryCard.swift
//  Doca
//

import SwiftUI

/// A live preview with its name. Click adds it, drag places it, and widgets
/// offer their sizes underneath.
struct GalleryCard: View {
    let item: GalleryItem
    let model: GalleryModel

    @State private var isHovering = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isConfirmed: Bool { model.confirmedItemID == item.id }
    private var span: TileSpan { model.displayedSpan(for: item) }

    var body: some View {
        VStack(spacing: 0) {
            addArea
            if model.offersSizes(for: item) {
                GallerySizeControl(
                    title: item.entry.title,
                    spans: item.spans,
                    selection: span,
                    choose: choose
                )
            }
        }
        .onHover { hovering in
            isHovering = hovering
            highlight(hovering)
        }
        .onChange(of: isFocused) { _, focused in highlight(focused) }
    }

    // Not a Button: those take keyboard focus only when full keyboard access
    // is turned on in System Settings, and adding has to work without it.
    private var addArea: some View {
        VStack(spacing: 4) {
            GalleryItemPreview(item: item, span: span)
                .allowsHitTesting(false)
                .overlay(alignment: .topTrailing) { badge }
            Text(item.entry.title)
                .font(.callout)
                .lineLimit(1)
        }
        .frame(minWidth: 84)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(.primary.opacity(isHovering ? 0.08 : 0), in: cardShape)
        .overlay {
            if isFocused {
                cardShape.strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .contentShape(cardShape)
        .onTapGesture(perform: add)
        .onDrag {
            model.beginDrag(item)
        } preview: {
            GalleryItemPreview(item: item, span: span)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.return, .space]) { _ in
            add()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "123")) { press in
            guard let number = Int(press.characters), let span = TileSpan(rawValue: number) else { return .ignored }
            choose(span)
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(item.entry.title), \(item.entry.detail)"))
        .accessibilityHint("Adds it to the end of the dock")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, add)
        .accessibilityAction(named: "Add to Dock", add)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
    }

    @ViewBuilder
    private var badge: some View {
        if isConfirmed || isHovering || isFocused {
            Image(systemName: isConfirmed ? "checkmark" : "plus")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20, height: 20)
                .background(isConfirmed ? Color.green : Color.accentColor, in: .circle)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                .offset(x: 8, y: -4)
                .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
        }
    }

    private func add() {
        withAnimation(.snappy(duration: 0.2)) { model.add(item) }
    }

    private func choose(_ span: TileSpan) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { model.choose(span, for: item) }
    }

    private func highlight(_ isOn: Bool) {
        if isOn {
            model.highlightedItemID = item.id
        } else if model.highlightedItemID == item.id {
            model.highlightedItemID = nil
        }
    }
}

/// Picks how many tiles wide a widget is.
private struct GallerySizeControl: View {
    let title: String
    let spans: [TileSpan]
    let selection: TileSpan
    let choose: (TileSpan) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(spans) { span in
                Button {
                    choose(span)
                } label: {
                    Text(verbatim: "\(span.rawValue)")
                        .font(.caption.weight(span == selection ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(span == selection ? .primary : .secondary)
                        .frame(width: 22, height: 18)
                        .background(.primary.opacity(span == selection ? 0.14 : 0), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .help(Self.label(for: span))
                .accessibilityLabel(Self.label(for: span))
                .accessibilityAddTraits(span == selection ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.primary.opacity(0.05), in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Size of \(title)")
    }

    private static func label(for span: TileSpan) -> String {
        span == .one
            ? String(localized: "1 tile wide")
            : String(localized: "\(span.rawValue) tiles wide")
    }
}
