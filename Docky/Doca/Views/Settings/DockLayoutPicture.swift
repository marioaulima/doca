//
//  DockLayoutPicture.swift
//  Doca
//

import SwiftUI

/// The places a dock can be, as offered in Settings.
enum DockScenario: String, CaseIterable, Identifiable {
    case bottom
    case top
    case left
    case right
    case floating

    var id: String { rawValue }

    init(edge: DockEdge) {
        self = switch edge {
        case .top: .top
        case .left: .left
        case .right: .right
        case .bottom: .bottom
        }
    }

    /// Nil for the floating dock, which belongs to no edge.
    var windowPosition: DockWindowPosition? {
        switch self {
        case .bottom: .bottom
        case .top: .top
        case .left: .left
        case .right: .right
        case .floating: nil
        }
    }

    var title: String {
        switch self {
        case .bottom: String(localized: "Bottom")
        case .top: String(localized: "Top")
        case .left: String(localized: "Left")
        case .right: String(localized: "Right")
        case .floating: String(localized: "Floating")
        }
    }

    var summary: String {
        switch self {
        case .bottom: String(localized: "Along the bottom of the screen")
        case .top: String(localized: "Under the menu bar")
        case .left: String(localized: "Down the left side")
        case .right: String(localized: "Down the right side")
        case .floating: String(localized: "Anywhere you drag it")
        }
    }
}

/// A small desktop with the dock where the scenario puts it.
struct DockLayoutPicture: View {
    let scenario: DockScenario
    var isVerticalFloating = false

    private static let tileColors: [Color] = [.blue, .green, .orange, .pink, .purple]

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.30, green: 0.47, blue: 0.72), Color(red: 0.62, green: 0.55, blue: 0.76)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                window
                    .frame(width: proxy.size.width * 0.46, height: proxy.size.height * 0.42)
                    .position(windowCenter(in: proxy.size))
                menuBar
                dock
                    .padding(edgePadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: dockAlignment)
                    .offset(scenario == .floating ? floatingOffset(in: proxy.size) : .zero)
            }
        }
        .aspectRatio(16 / 10, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .accessibilityHidden(true)
    }

    private var menuBar: some View {
        HStack(spacing: 3) {
            Circle().frame(width: 3, height: 3)
            Capsule().frame(width: 9, height: 2)
            Capsule().frame(width: 7, height: 2)
            Spacer(minLength: 0)
            Capsule().frame(width: 11, height: 2)
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 4)
        .frame(height: 6)
        .background(.black.opacity(0.28))
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var window: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(.white.opacity(0.82))
            .overlay(alignment: .topLeading) {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().fill(.black.opacity(0.22)).frame(width: 2.5, height: 2.5)
                    }
                }
                .padding(3)
            }
    }

    private var dock: some View {
        let layout = isVertical
            ? AnyLayout(VStackLayout(spacing: 2))
            : AnyLayout(HStackLayout(spacing: 2))
        return layout {
            ForEach(Array(Self.tileColors.enumerated()), id: \.offset) { _, color in
                RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                    .fill(color.gradient)
                    .frame(width: 7, height: 7)
            }
        }
        .padding(2.5)
        .background(.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .strokeBorder(.white.opacity(0.7), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(scenario == .floating ? 0.4 : 0), radius: 3, y: 1.5)
    }

    private var isVertical: Bool {
        switch scenario {
        case .left, .right: true
        case .top, .bottom: false
        case .floating: isVerticalFloating
        }
    }

    private var dockAlignment: Alignment {
        switch scenario {
        case .bottom: .bottom
        case .top: .top
        case .left: .leading
        case .right: .trailing
        case .floating: .center
        }
    }

    private var edgePadding: EdgeInsets {
        // The menu bar is 6 points tall.
        scenario == .top
            ? EdgeInsets(top: 8, leading: 2, bottom: 2, trailing: 2)
            : EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)
    }

    private func floatingOffset(in size: CGSize) -> CGSize {
        isVerticalFloating
            ? CGSize(width: size.width * 0.27, height: size.height * 0.04)
            : CGSize(width: size.width * 0.12, height: size.height * 0.2)
    }

    private func windowCenter(in size: CGSize) -> CGPoint {
        let center: CGPoint = switch scenario {
        case .bottom: CGPoint(x: 0.5, y: 0.42)
        case .top: CGPoint(x: 0.5, y: 0.68)
        case .left: CGPoint(x: 0.56, y: 0.52)
        case .right: CGPoint(x: 0.44, y: 0.52)
        case .floating: CGPoint(x: 0.36, y: 0.4)
        }
        return CGPoint(x: size.width * center.x, y: size.height * center.y)
    }
}
