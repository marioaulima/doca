//
//  WaterWidgetView.swift
//  Doca
//

import SwiftUI

struct WaterWidgetView: View {
    let context: NativeWidgetContext

    @Environment(\.isOnWidgetTint) private var isOnTint
    private let service = WaterWidgetService.shared

    private static let sampleWeek = [6, 8, 7, 9, 5, 8, 5]

    private var goal: Int { context.options.dailyGoal }
    private var accent: Color { isOnTint ? .white : WidgetPalette.water.docaAccent }

    var body: some View {
        // Redraws each minute so the count starts over at midnight.
        WidgetTimeline(rate: context.isSample ? .still(NativeWidgetContext.sampleDate) : .minute) { now in
            let week = week(now: now)
            let glasses = week.last?.glasses ?? 0
            WidgetLayout(context: context, horizontalInset: context.span == 1 ? 0.1 : 0.18, verticalInset: 0.12) { metrics in
                if context.isExpanded {
                    panel(metrics, glasses: glasses, week: week, now: now)
                } else {
                    tile(metrics, glasses: glasses)
                }
            }
            .background { if !context.isExpanded { water(glasses) } }
        }
    }

    private func week(now: Date) -> [WaterLog.Day] {
        guard context.isSample else {
            return service.log.recentDays(7, endingAt: now, calendar: .current)
        }
        return zip(WaterLog().recentDays(7, endingAt: now, calendar: .current), Self.sampleWeek).map { WaterLog.Day(day: $0.day, glasses: $1) }
    }

    @ViewBuilder
    private func tile(_ metrics: WidgetMetrics, glasses: Int) -> some View {
        if context.span == 1 {
            VStack(spacing: metrics.length(0.02)) {
                Image(systemName: hasReachedGoal(glasses) ? "checkmark" : "drop.fill")
                    .font(.system(size: metrics.length(0.2), weight: .bold))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                count(glasses, size: metrics.number(0.38))
            }
        } else {
            HStack(spacing: metrics.length(0.14)) {
                VStack(alignment: .leading, spacing: 0) {
                    count(glasses, size: metrics.number(0.42))
                    Text(caption(glasses))
                        .widgetCaption(metrics.text(0.17), weight: .semibold)
                        .opacity(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                drops(glasses, metrics: metrics)
            }
        }
    }

    /// One drop per glass in one or two rows, unless there are too many to
    /// tell apart.
    @ViewBuilder
    private func drops(_ glasses: Int, metrics: WidgetMetrics) -> some View {
        let isWide = context.span > 2
        let rows = isWide && goal <= 8 ? 1 : 2
        let columns = (goal + rows - 1) / rows
        let size = min(isWide ? 0.2 : 0.18, (isWide ? 1.5 : 0.7) / CGFloat(columns))
        if size >= 0.08 {
            VStack(alignment: .leading, spacing: metrics.length(0.05)) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: metrics.length(size * 0.28)) {
                        ForEach(0..<min(columns, goal - row * columns), id: \.self) { column in
                            Image(systemName: "drop.fill")
                                .font(.system(size: metrics.length(size)))
                                .foregroundStyle(accent.opacity(row * columns + column < glasses ? 1 : 0.3))
                        }
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    /// Water that rises behind the content through the day.
    private func water(_ glasses: Int) -> some View {
        WaterShape(level: level(glasses))
            .fill(isOnTint ? AnyShapeStyle(.white.opacity(0.16)) : AnyShapeStyle(accent.opacity(0.22)))
            .animation(.spring(duration: 0.7), value: glasses)
            .accessibilityHidden(true)
    }

    private func panel(_ metrics: WidgetMetrics, glasses: Int, week: [WaterLog.Day], now: Date) -> some View {
        VStack(spacing: metrics.length(0.12)) {
            PanelHeader(
                title: NativeWidget.water.title, symbolName: NativeWidget.water.symbolName,
                color: accent, metrics: metrics
            ) {
                Text(volume(glasses)).monospacedDigit().opacity(0.85)
            }
            HStack(spacing: 0) {
                WidgetIconButton(
                    title: String(localized: "Remove a Glass"), symbolName: "minus", diameter: metrics.length(0.46)
                ) { service.removeGlass() }
                    .disabled(glasses == 0)
                Spacer(minLength: 0)
                glass(metrics, glasses: glasses)
                Spacer(minLength: 0)
                WidgetIconButton(
                    title: String(localized: "Add a Glass"), symbolName: "plus", diameter: metrics.length(0.46),
                    fill: isOnTint ? .white.opacity(0.3) : WidgetPalette.water.docaFill
                ) { service.addGlass() }
            }
            .frame(maxHeight: .infinity)
            weekBars(metrics, week: week, now: now)
        }
    }

    private func glass(_ metrics: WidgetMetrics, glasses: Int) -> some View {
        ZStack {
            GlassShape().fill(accent.opacity(0.14))
            WaterShape(level: level(glasses))
                .fill(accent.opacity(isOnTint ? 0.35 : 0.28))
                .clipShape(GlassShape())
                .animation(.spring(duration: 0.7), value: glasses)
            GlassShape().stroke(accent.opacity(0.8), style: StrokeStyle(lineWidth: metrics.length(0.035), lineJoin: .round))
            count(glasses, size: metrics.number(0.42))
                .padding(.horizontal, metrics.length(0.16))
        }
        .frame(width: metrics.length(1.05))
        .frame(maxHeight: metrics.length(1.3))
    }

    private func weekBars(_ metrics: WidgetMetrics, week: [WaterLog.Day], now: Date) -> some View {
        let top = Double(max(goal, week.map(\.glasses).max() ?? 0))
        return HStack(alignment: .bottom, spacing: metrics.length(0.1)) {
            ForEach(week) { day in
                let isToday = Calendar.current.isDate(day.day, inSameDayAs: now)
                VStack(spacing: metrics.length(0.04)) {
                    Capsule()
                        .fill(accent.opacity(day.glasses >= goal ? 1 : 0.45))
                        .frame(width: metrics.length(0.13))
                        .frame(height: max(metrics.length(0.05), metrics.length(0.4) * Double(day.glasses) / top))
                        .frame(height: metrics.length(0.4), alignment: .bottom)
                    Text(day.day, format: .dateTime.weekday(.narrow))
                        .widgetCaption(metrics.text(0.14), weight: isToday ? .heavy : .medium)
                        .opacity(isToday ? 1 : 0.75)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel(Text(day.day, format: .dateTime.weekday(.wide)))
                .accessibilityValue(Text("\(day.glasses) glasses"))
            }
        }
    }

    private func count(_ glasses: Int, size: CGFloat) -> some View {
        Text(number: "\(glasses)", unit: "/\(goal)", size: size)
            .widgetNumber(size, weight: .bold)
            .contentTransition(.numericText(value: Double(glasses)))
            .animation(.snappy, value: glasses)
            .accessibilityLabel(Text("\(glasses) of \(goal) glasses"))
    }

    private func level(_ glasses: Int) -> Double { min(1, Double(glasses) / Double(goal)) }
    private func hasReachedGoal(_ glasses: Int) -> Bool { glasses >= goal }

    private func caption(_ glasses: Int) -> String {
        hasReachedGoal(glasses) ? String(localized: "Goal met") : volume(glasses)
    }

    private func volume(_ glasses: Int) -> String {
        String(localized: "\((glasses * context.options.glassSize).formatted()) ml")
    }
}

/// Fills its frame from the bottom up to a level, with a gentle wave on top.
private struct WaterShape: Shape {
    var level: Double

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard level > 0.001 else { return Path() }
        // Flat when full, so the wave never leaves a gap at the top.
        let height = level >= 0.999 ? 0 : min(rect.height * 0.05, 4)
        let surface = rect.maxY - rect.height * level
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for step in 0...40 {
            let x = Double(step) / 40
            path.addLine(to: CGPoint(
                x: rect.minX + rect.width * x,
                y: surface + sin(x * .pi * 2 * max(1, rect.width / rect.height)) * height
            ))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A drinking glass: a little wider at the top, with round corners below.
private struct GlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        let taper = rect.width * 0.12
        let radius = rect.width * 0.16
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addArc(
            tangent1End: CGPoint(x: rect.minX + taper, y: rect.maxY),
            tangent2End: CGPoint(x: rect.maxX - taper, y: rect.maxY), radius: radius
        )
        path.addArc(
            tangent1End: CGPoint(x: rect.maxX - taper, y: rect.maxY),
            tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
