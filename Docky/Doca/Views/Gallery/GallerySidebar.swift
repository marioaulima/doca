//
//  GallerySidebar.swift
//  Doca
//

import SwiftUI

/// Search field and categories.
struct GallerySidebar: View {
    @Bindable var model: GalleryModel

    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            searchField
            ScrollView {
                VStack(spacing: 2) {
                    row(title: String(localized: "All"), symbol: "square.grid.2x2", count: model.index.totalCount, section: nil)
                    ForEach(model.index.groups) { group in
                        row(
                            title: group.section.title,
                            symbol: group.section.symbolName,
                            count: group.entries.count,
                            section: group.section
                        )
                    }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(14)
        .onChange(of: model.openCount, initial: true) { isSearchFocused = true }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search", text: $model.searchText)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(.primary.opacity(0.07), in: .rect(cornerRadius: 10, style: .continuous))
    }

    private func row(title: String, symbol: String, count: Int, section: GallerySection?) -> some View {
        // A search looks in every category, so none of them is current.
        let isSelected = !model.isSearching && model.section == section
        return Button {
            model.show(section)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(width: 20)
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(count, format: .number)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.primary.opacity(isSelected ? 0.11 : 0), in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue("\(count) items")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
