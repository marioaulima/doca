//
//  YearProgressWidgetView.swift
//  Doca
//

import SwiftUI

struct YearProgressWidgetView: View {
    let context: NativeWidgetContext

    /// A date far enough into the year to show how the chart fills up.
    private static let sampleDate: Date = {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: .now)
        return calendar.date(from: DateComponents(year: year, month: 8, day: 19, hour: 15)) ?? .now
    }()

    private var accent: Color { WidgetPalette.year.docaAccent }

    var body: some View {
        WidgetTimeline(rate: context.isSample ? .still(Self.sampleDate) : .minute) { now in
            let calendar = Calendar.current
            let year = PeriodProgress(.year, at: now, calendar: calendar)
            WidgetLayout(context: context, horizontalInset: 0.15, verticalInset: 0.12) { metrics in
                if context.isExpanded {
                    panel(metrics, year: year, now: now, calendar: calendar)
                } else if context.span == 1 {
                    VStack(spacing: metrics.length(0.05)) {
                        Text(now, format: .dateTime.year())
                            .widgetCaption(metrics.text(0.18), weight: .semibold)
                            .foregroundStyle(accent)
                        percent(year, size: metrics.number(0.3))
                            .layoutPriority(1)
                        ProgressBar(fraction: year.fraction, height: metrics.length(0.07), color: accent)
                    }
                } else {
                    wide(metrics, year: year, now: now, calendar: calendar)
                }
            }
        }
    }

    private func wide(_ metrics: WidgetMetrics, year: PeriodProgress, now: Date, calendar: Calendar) -> some View {
        VStack(alignment: .leading, spacing: metrics.length(0.06)) {
            HStack(alignment: .center, spacing: metrics.length(0.1)) {
                percent(year, size: metrics.number(0.36))
                    .layoutPriority(1)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(now, format: .dateTime.year())
                        .widgetCaption(metrics.text(0.17), weight: .semibold)
                        .foregroundStyle(accent)
                    Text(context.span == 2 ? "\(year.daysLeft) left" : "\(year.daysLeft) days left")
                        .widgetCaption(metrics.text(0.16))
                        .foregroundStyle(WidgetSecondaryStyle())
                }
            }
            months(metrics, now: now, calendar: calendar)
                .frame(height: metrics.length(0.19))
        }
    }

    /// One bar per month. The current one is filled as far as it has gone.
    private func months(_ metrics: WidgetMetrics, now: Date, calendar: Calendar) -> some View {
        let current = calendar.component(.month, from: now)
        let month = PeriodProgress(.month, at: now, calendar: calendar)
        let count = calendar.range(of: .month, in: .year, for: now)?.count ?? 12
        return HStack(spacing: metrics.length(0.04)) {
            ForEach(1...count, id: \.self) { index in
                let filled = index < current ? 1 : index == current ? month.fraction : 0
                GeometryReader { proxy in
                    let shape = RoundedRectangle(cornerRadius: proxy.size.width * 0.35, style: .continuous)
                    shape
                        .fill(.quaternary)
                        .overlay(alignment: .bottom) {
                            accent.opacity(index == current ? 1 : 0.75)
                                .frame(height: proxy.size.height * filled)
                        }
                        .clipShape(shape)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func panel(_ metrics: WidgetMetrics, year: PeriodProgress, now: Date, calendar: Calendar) -> some View {
        VStack(alignment: .leading, spacing: metrics.length(0.12)) {
            HStack(alignment: .firstTextBaseline) {
                Text(now, format: .dateTime.year())
                    .widgetNumber(metrics.number(0.34), weight: .bold)
                Spacer(minLength: 0)
                percent(year, size: metrics.number(0.34))
                    .foregroundStyle(accent)
            }
            DayGrid(total: year.totalDays, today: year.dayNumber, color: accent)
                .frame(maxHeight: .infinity)
            Text("Day \(year.dayNumber), \(year.daysLeft) days left")
                .widgetCaption(metrics.text(0.16))
                .foregroundStyle(WidgetSecondaryStyle())
            HStack(spacing: metrics.length(0.2)) {
                smallBar(
                    Text(now, format: .dateTime.month(.wide)),
                    PeriodProgress(.month, at: now, calendar: calendar), metrics: metrics
                )
                smallBar(Text("Today"), PeriodProgress(.day, at: now, calendar: calendar), metrics: metrics)
            }
        }
    }

    private func smallBar(_ title: Text, _ progress: PeriodProgress, metrics: WidgetMetrics) -> some View {
        VStack(spacing: metrics.length(0.05)) {
            HStack {
                title
                Spacer(minLength: 0)
                Text(verbatim: "\(progress.percent)%").monospacedDigit().foregroundStyle(WidgetSecondaryStyle())
            }
            .widgetCaption(metrics.text(0.16))
            ProgressBar(fraction: progress.fraction, height: metrics.length(0.07), color: accent)
        }
        .accessibilityElement(children: .combine)
    }

    private func percent(_ progress: PeriodProgress, size: CGFloat) -> some View {
        Text(number: "\(progress.percent)", unit: "%", size: size).widgetNumber(size, weight: .bold)
    }
}

/// One dot per day of the year. Drawn in a single canvas: 366 views would be
/// a lot for a panel.
private struct DayGrid: View {
    private static let columns = 27

    let total: Int
    let today: Int
    let color: Color

    var body: some View {
        Canvas { graphics, size in
            let rows = (total + Self.columns - 1) / Self.columns
            let pitch = CGSize(width: size.width / CGFloat(Self.columns), height: size.height / CGFloat(rows))
            let diameter = min(pitch.width, pitch.height) * 0.68
            for day in 1...total {
                let isToday = day == today
                let side = isToday ? diameter * 1.4 : diameter
                let center = CGPoint(
                    x: (CGFloat((day - 1) % Self.columns) + 0.5) * pitch.width,
                    y: (CGFloat((day - 1) / Self.columns) + 0.5) * pitch.height
                )
                let dot = Path(ellipseIn: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side))
                let shading: GraphicsContext.Shading = isToday
                    ? .color(.primary)
                    : .color(day < today ? color : .primary.opacity(0.15))
                graphics.fill(dot, with: shading)
            }
        }
        .accessibilityHidden(true)
    }
}
