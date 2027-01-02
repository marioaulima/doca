//
//  DockStyleSettingsView.swift
//  Doca
//

import SwiftUI

struct DockStyleSettingsView: View {
    @Bindable private var preferences = DocaPreferences.shared

    var body: some View {
        Form {
            Section("Dock Background") {
                HStack(spacing: 16) {
                    ForEach(DockStyle.allCases) { style in
                        StyleCard(
                            title: style.title,
                            isSelected: preferences.dockStyle == style,
                            action: { preferences.dockStyle = style }
                        ) {
                            MiniDock(style: style, tone: preferences.dockTone, mode: preferences.widgetColorMode)
                        }
                    }
                }
                .padding(.vertical, 6)

                Picker("Tone", selection: $preferences.dockTone) {
                    ForEach(DockTone.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                Text("Automatic follows your Mac's light or dark mode. Clear leaves the glass untinted. A theme with its own background keeps it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Widgets") {
                HStack(spacing: 16) {
                    ForEach(WidgetColorMode.allCases) { mode in
                        StyleCard(
                            title: mode.title,
                            isSelected: preferences.widgetColorMode == mode,
                            action: { preferences.widgetColorMode = mode }
                        ) {
                            MiniDock(style: .glass, tone: preferences.dockTone, mode: mode)
                        }
                    }
                }
                .padding(.vertical, 6)

                Toggle("Show a background behind each widget", isOn: $preferences.showsWidgetTileBackgrounds)
            }
        }
        .formStyle(.grouped)
    }
}

private struct StyleCard<Preview: View>: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let preview: Preview

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                preview
                    .frame(height: 74)
                    .frame(maxWidth: .infinity)
                    .background {
                        LinearGradient(
                            colors: [.indigo, .purple, .orange],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : .primary.opacity(0.15), lineWidth: isSelected ? 3 : 1)
                    }
                Text(title)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A tiny dock drawn with plain shapes, to show a style before choosing it.
private struct MiniDock: View {
    let style: DockStyle
    let tone: DockTone
    let mode: WidgetColorMode

    @Environment(\.colorScheme) private var systemScheme

    private var isDark: Bool {
        switch tone {
        case .dark: true
        case .light: false
        case .automatic, .clear: systemScheme == .dark
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            tile(width: 20, color: .blue, symbol: "drop.fill")
            tile(width: 34, color: .orange, symbol: "timer")
            tile(width: 20, color: .green, symbol: "cpu")
        }
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(background)
        }
    }

    private var background: Color {
        switch style {
        case .transparent: .clear
        case .solid: isDark ? Color(white: 0.16) : Color(white: 0.94)
        case .glass:
            switch tone {
            case .clear: .white.opacity(0.18)
            default: isDark ? .black.opacity(0.42) : .white.opacity(0.55)
            }
        }
    }

    private func tile(width: CGFloat, color: Color, symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(isDark ? Color(white: 0.3).opacity(0.8) : Color.white.opacity(0.85))
            .frame(width: width, height: 20)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(mode == .colorful ? color : (isDark ? .white : .black))
            }
    }
}
