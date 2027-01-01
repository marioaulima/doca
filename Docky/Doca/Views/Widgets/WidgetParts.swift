//
//  WidgetParts.swift
//  Doca
//

import AppKit
import SwiftUI

// MARK: Sizing

/// Sizes that follow the tile. Everything is a fraction of one dock tile, so a
/// widget looks the same on a small dock and on a large one.
struct WidgetMetrics {
    let size: CGSize
    let isExpanded: Bool
    let textScale: CGFloat

    /// One dock tile. The expanded panel is about three tiles across.
    var unit: CGFloat { max(1, min(size.width, size.height) / (isExpanded ? 3.2 : 1)) }

    func length(_ fraction: CGFloat) -> CGFloat { unit * fraction }
    /// The font size of a label, which also follows the text size setting as
    /// far as a tile has room for it.
    func text(_ fraction: CGFloat) -> CGFloat { unit * fraction * min(textScale, 1.3) }
    /// The font size of the main number. It is large already, so it grows less
    /// and leaves room for the labels.
    func number(_ fraction: CGFloat) -> CGFloat { unit * fraction * (1 + (min(textScale, 1.3) - 1) * 0.4) }
}

/// Measures the tile and keeps the content inside its margins.
struct WidgetLayout<Content: View>: View {
    let context: NativeWidgetContext
    var horizontalInset: CGFloat = 0.16
    var verticalInset: CGFloat = 0.1
    @ViewBuilder let content: (WidgetMetrics) -> Content

    @Environment(\.widgetTextScale) private var textScale

    var body: some View {
        GeometryReader { proxy in
            let metrics = WidgetMetrics(size: proxy.size, isExpanded: context.isExpanded, textScale: textScale)
            content(metrics)
                .padding(.horizontal, metrics.length(context.isExpanded ? 0.2 : horizontalInset))
                .padding(.vertical, metrics.length(context.isExpanded ? 0.2 : verticalInset))
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

// MARK: Text

extension View {
    /// Numbers shrink before they are ever cut off. Digits share one width, so
    /// a number that changes every second does not jump around; turn that off
    /// for numbers that hold still. For a number with a unit, use
    /// `Text(number:unit:size:)` so that both shrink together.
    func widgetNumber(_ size: CGFloat, weight: Font.Weight = .semibold, isTicking: Bool = true) -> some View {
        let font = Font.system(size: size, weight: weight, design: .rounded)
        return self.font(isTicking ? font.monospacedDigit() : font)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
    }

    func widgetCaption(_ size: CGFloat, weight: Font.Weight = .medium) -> some View {
        font(.system(size: size, weight: weight, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

extension Text {
    /// A number with a smaller, dimmer unit, as one piece of text.
    init(number: String, unit: String, size: CGFloat, unitScale: CGFloat = 0.58) {
        self = Text(verbatim: number)
            + Text(verbatim: unit)
            .font(.system(size: size * unitScale, weight: .semibold, design: .rounded))
            .foregroundStyle(WidgetSecondaryStyle())
    }
}

// MARK: Time

enum WidgetRefreshRate {
    /// Nothing moves. Draws the given moment.
    case still(Date)
    case minute
    case second
    case tenth
}

/// Redraws only as often as the content needs, in step with `anchor`.
struct WidgetTimeline<Content: View>: View {
    let rate: WidgetRefreshRate
    /// A date on which the shown value changes, such as the end of a timer.
    var anchor: Date = .init(timeIntervalSinceReferenceDate: 0)
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        // Each tick reads the clock again: after sleep, the scheduled date can
        // be older than the real one.
        switch rate {
        case .still(let date):
            content(date)
        case .minute:
            TimelineView(.everyMinute) { _ in content(.now) }
        case .second:
            TimelineView(.periodic(from: aligned(to: 1), by: 1)) { _ in content(.now) }
        case .tenth:
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in content(.now) }
        }
    }

    private func aligned(to interval: TimeInterval) -> Date {
        let now = Date.now.timeIntervalSinceReferenceDate
        let offset = anchor.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: interval)
        // Slightly late, so the value has already changed when it is read.
        let start = (now / interval).rounded(.down) * interval + offset + 0.02
        return Date(timeIntervalSinceReferenceDate: start > now ? start - interval : start)
    }
}

// MARK: Shapes

struct ProgressRing: View {
    let fraction: Double
    let lineWidth: CGFloat
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: fraction)
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

struct ProgressBar: View {
    let fraction: Double
    let height: CGFloat
    let color: Color

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, proxy.size.width * min(1, max(0, fraction))))
                        .opacity(fraction > 0 ? 1 : 0)
                }
            }
            .accessibilityHidden(true)
    }
}

/// A filled line of readings from 0 to 1. The newest is at the right edge, and
/// a short history leaves the left side empty.
struct Sparkline: View {
    let values: [Double]
    let capacity: Int
    let color: Color
    var lineWidth: CGFloat = 1.5

    var body: some View {
        ZStack {
            SparklineShape(values: values, capacity: capacity, isFilled: true)
                .fill(LinearGradient(colors: [color.opacity(0.38), color.opacity(0.04)], startPoint: .top, endPoint: .bottom))
            SparklineShape(values: values, capacity: capacity, isFilled: false)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
        .padding(.vertical, lineWidth / 2)
        .accessibilityHidden(true)
    }
}

private struct SparklineShape: Shape {
    let values: [Double]
    let capacity: Int
    let isFilled: Bool

    func path(in rect: CGRect) -> Path {
        guard values.count > 1, capacity > 1 else { return Path() }
        let step = rect.width / CGFloat(capacity - 1)
        let points = values.enumerated().map { index, value in
            CGPoint(
                x: rect.maxX - CGFloat(values.count - 1 - index) * step,
                y: rect.maxY - CGFloat(value) * rect.height
            )
        }
        var path = Path()
        path.move(to: points[0])
        for (previous, point) in zip(points, points.dropFirst()) {
            let middle = (previous.x + point.x) / 2
            path.addCurve(
                to: point,
                control1: CGPoint(x: middle, y: previous.y),
                control2: CGPoint(x: middle, y: point.y)
            )
        }
        if isFilled {
            path.addLine(to: CGPoint(x: points[points.count - 1].x, y: rect.maxY))
            path.addLine(to: CGPoint(x: points[0].x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

// MARK: Panel pieces

/// The title line of an expanded panel.
struct PanelHeader<Trailing: View>: View {
    let title: String
    let symbolName: String
    let color: Color
    let metrics: WidgetMetrics
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: metrics.length(0.08)) {
            Image(systemName: symbolName)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(title)
            Spacer(minLength: 0)
            trailing()
        }
        .widgetCaption(metrics.text(0.18), weight: .semibold)
    }
}

extension PanelHeader where Trailing == EmptyView {
    init(title: String, symbolName: String, color: Color, metrics: WidgetMetrics) {
        self.init(title: title, symbolName: symbolName, color: color, metrics: metrics) { EmptyView() }
    }
}

/// A round button for expanded panels.
struct WidgetIconButton: View {
    let title: String
    let symbolName: String
    let diameter: CGFloat
    /// Fills the button. Plain buttons use a light wash of the text color.
    var fill: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: diameter * 0.4, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: diameter, height: diameter)
        }
        .buttonStyle(WidgetButtonStyle(shape: .circle, fill: fill))
        .accessibilityLabel(title)
        .help(title)
    }
}

struct WidgetButtonStyle<S: Shape>: ButtonStyle {
    let shape: S
    var fill: Color?

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(fill == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .background {
                if let fill {
                    shape.fill(fill.gradient)
                } else {
                    shape.fill(.quaternary)
                }
            }
            .overlay { shape.fill(.white.opacity(isHovered && isEnabled ? 0.12 : 0)) }
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .onHover { isHovered = $0 }
    }
}

// MARK: Colors

/// For labels and units. On a tile filled with color, the system's secondary
/// gray would be too faint.
struct WidgetSecondaryStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.isOnWidgetTint ? .white.opacity(0.84) : Color(nsColor: .secondaryLabelColor)
    }
}

extension Color {
    /// For filled controls with white icons: the accent when colorful, a gray
    /// that keeps white readable when monochrome.
    @MainActor
    var docaFill: Color {
        DocaPreferences.shared.widgetColorMode == .colorful ? self : Color(white: 0.42)
    }
}

/// Each color has a darker version for light tiles, where the bright one is too
/// pale to read.
enum WidgetPalette {
    static let clock = adaptive(dark: (1, 0.6, 0.2), light: (0.84, 0.39, 0))
    static let timer = clock
    static let stopwatch = adaptive(dark: (0.16, 0.78, 0.46), light: (0.03, 0.53, 0.28))
    static let year = adaptive(dark: (0.68, 0.48, 1), light: (0.47, 0.25, 0.86))
    static let clipboard = adaptive(dark: (0.3, 0.6, 1), light: (0.08, 0.41, 0.86))
    static let cpu = stopwatch
    static let warning = clock
    static let critical = adaptive(dark: (1, 0.38, 0.35), light: (0.82, 0.14, 0.13))
    static let memory = adaptive(dark: (1, 0.42, 0.67), light: (0.8, 0.18, 0.46))
    static let download = clipboard
    static let upload = clock

    // These fill whole tiles under white text, so they are deep in both modes.
    static let focus = Color(red: 0.8, green: 0.2, blue: 0.18)
    static let shortBreak = Color(red: 0.03, green: 0.48, blue: 0.44)
    static let longBreak = Color(red: 0.2, green: 0.33, blue: 0.76)
    static let water = Color(red: 0.04, green: 0.4, blue: 0.8)
    static let alert = Color(red: 0.86, green: 0.4, blue: 0.02)

    private typealias RGB = (red: CGFloat, green: CGFloat, blue: CGFloat)

    private static func adaptive(dark: RGB, light: RGB) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let color = isDark ? dark : light
            return NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
        })
    }
}

/// One line of text that fades out at the end when it does not fit, which
/// shows more of it than an ellipsis.
struct FadingLine: View {
    let text: String
    let font: Font

    private var line: some View {
        Text(text).font(font).lineLimit(1)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line
            // Lends its height to the full-length text on top of it.
            line.hidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) { line.fixedSize() }
                .mask {
                    LinearGradient(
                        stops: [.init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                        startPoint: .leading, endPoint: .trailing
                    )
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Scrolls, except in still pictures, where a scroll view comes out empty.
struct WidgetScroll<Content: View>: View {
    let isStill: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if isStill {
            // An overlay keeps long content from stretching the panel.
            Color.clear
                .overlay(alignment: .top, content: content)
                .clipped()
        } else {
            ScrollView(content: content)
                .scrollIndicators(.never)
        }
    }
}
