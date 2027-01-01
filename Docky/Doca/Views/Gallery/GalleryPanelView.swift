//
//  GalleryPanelView.swift
//  Doca
//

import SwiftUI

/// The gallery itself: categories on the left, live previews on the right.
struct GalleryPanelView: View {
    let model: GalleryModel
    var backgroundStyle: GalleryPanelBackground.Style = .glass

    var body: some View {
        HStack(spacing: 0) {
            GallerySidebar(model: model)
                .frame(width: 200)
                .background(.primary.opacity(0.035))
            Divider()
                .opacity(0.6)
            VStack(spacing: 0) {
                header
                content
                footer
            }
            .frame(maxWidth: .infinity)
        }
        .clipShape(GalleryPanelBackground.shape)
        .background { GalleryPanelBackground(style: backgroundStyle) }
        .onExitCommand(perform: leave)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Widget Gallery")
    }

    private var header: some View {
        HStack {
            Text(title)
                .font(.title2.weight(.semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            Button("Done") { DockEditModeService.shared.exit() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private var title: String {
        if model.isSearching { return String(localized: "Results") }
        return model.section?.title ?? String(localized: "All")
    }

    @ViewBuilder
    private var content: some View {
        let groups = model.visibleGroups
        if groups.isEmpty {
            emptyState
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 2) {
                            if showsGroupTitles {
                                Text(group.section.title)
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 12)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            GalleryFlowLayout(spacing: 6, rowSpacing: 12) {
                                ForEach(group.entries) { entry in
                                    if let item = model.items[entry.id] {
                                        GalleryCard(item: item, model: model)
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.bottom, 20)
            }
            // A new category or search starts at the top.
            .id(model.isSearching ? "search" : model.section?.id ?? "all")
        }
    }

    private var showsGroupTitles: Bool {
        model.isSearching || model.section == nil
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Nothing matches “\(model.searchText)”")
                .font(.headline)
            Text("Try a shorter word, or browse a category.")
                .foregroundStyle(.secondary)
            Button("Clear Search") { model.searchText = "" }
                .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        Group {
            if let id = model.highlightedItemID, let item = model.items[id] {
                Text(item.entry.detail)
            } else {
                Text("Click to add, or drag to choose the spot.")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .frame(height: 38)
        .overlay(alignment: .top) { Divider().opacity(0.6) }
        // VoiceOver already reads the description with each item.
        .accessibilityHidden(true)
    }

    /// Escape clears the search first and closes the gallery after that.
    private func leave() {
        if model.searchText.isEmpty {
            DockEditModeService.shared.exit()
        } else {
            model.searchText = ""
        }
    }
}
