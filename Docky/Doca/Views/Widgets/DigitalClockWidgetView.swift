//
//  DigitalClockWidgetView.swift
//  Doca
//

import SwiftUI

struct DigitalClockWidgetView: View {
    let context: NativeWidgetContext

    private var rate: WidgetRefreshRate {
        if context.isSample { return .still(NativeWidgetContext.sampleDate) }
        return context.options.showsSeconds ? .second : .minute
    }

    var body: some View {
        WidgetTimeline(rate: rate) { now in
            WidgetLayout(context: context) { metrics in
                face(metrics, now: now)
            }
        }
    }

    @ViewBuilder
    private func face(_ metrics: WidgetMetrics, now: Date) -> some View {
        let reading = ClockReading(date: now, calendar: .current, uses24Hour: context.options.uses24Hour)
        if context.isExpanded {
            panel(metrics, reading: reading, now: now)
        } else if context.span == 1 {
            stacked(metrics, reading: reading)
        } else if context.span == 2 {
            VStack(spacing: metrics.length(0.02)) {
                digits(reading, size: metrics.number(0.42))
                Text(now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .widgetCaption(metrics.text(0.17))
                    .foregroundStyle(WidgetSecondaryStyle())
            }
        } else {
            HStack(spacing: metrics.length(0.2)) {
                digits(reading, size: metrics.number(0.54))
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: metrics.length(0.02)) {
                    Text(now, format: .dateTime.weekday(.wide))
                        .widgetCaption(metrics.text(0.18), weight: .semibold)
                        .foregroundStyle(WidgetPalette.clock.docaAccent)
                    Text(now, format: .dateTime.month(.abbreviated).day())
                        .widgetCaption(metrics.text(0.24), weight: .semibold)
                }
            }
        }
    }

    /// Hours over minutes fills a square tile better than one short line.
    private func stacked(_ metrics: WidgetMetrics, reading: ClockReading) -> some View {
        VStack(spacing: metrics.length(0.03)) {
            HStack(alignment: .top, spacing: metrics.length(0.04)) {
                VStack(spacing: metrics.length(-0.1)) {
                    Text(reading.hourText)
                    Text(reading.minuteText)
                        .foregroundStyle(WidgetPalette.clock.docaAccent)
                }
                .widgetNumber(metrics.number(0.42), weight: .bold, isTicking: false)
                if let period = reading.periodText {
                    Text(period)
                        .widgetCaption(metrics.text(0.15), weight: .bold)
                        .foregroundStyle(WidgetSecondaryStyle())
                        .fixedSize()
                        .padding(.top, metrics.length(0.1))
                }
            }
            if context.options.showsSeconds {
                ProgressBar(
                    fraction: Double(reading.second) / 59,
                    height: metrics.length(0.04),
                    color: WidgetPalette.clock.docaAccent
                )
                .padding(.horizontal, metrics.length(0.06))
            }
        }
    }

    private func digits(_ reading: ClockReading, size: CGFloat) -> some View {
        let showsSeconds = context.options.showsSeconds
        let seconds = Text(verbatim: showsSeconds ? ":\(reading.secondText)" : "")
            .foregroundStyle(WidgetPalette.clock.docaAccent)
        let period = Text(number: "", unit: reading.periodText.map { " \($0)" } ?? "", size: size, unitScale: 0.4)
        // One text, so that everything shrinks together when it is tight.
        return (Text(verbatim: reading.time) + seconds + period)
            .widgetNumber(size, isTicking: showsSeconds)
    }

    private func panel(_ metrics: WidgetMetrics, reading: ClockReading, now: Date) -> some View {
        let calendar = Calendar.current
        let week = calendar.component(.weekOfYear, from: now)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(now, format: .dateTime.weekday(.wide))
                    .foregroundStyle(WidgetPalette.clock.docaAccent)
                Spacer(minLength: 0)
                Text("Week \(week)")
                    .foregroundStyle(WidgetSecondaryStyle())
            }
            .widgetCaption(metrics.text(0.19), weight: .semibold)

            Spacer(minLength: 0)
            digits(reading, size: metrics.number(0.86))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(now, format: .dateTime.day().month(.wide).year())
                .widgetCaption(metrics.text(0.21))
                .foregroundStyle(WidgetSecondaryStyle())
            Spacer(minLength: 0)

            weekStrip(metrics, now: now, calendar: calendar)
        }
    }

    private func weekStrip(_ metrics: WidgetMetrics, now: Date, calendar: Calendar) -> some View {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = calendar.isDate(day, inSameDayAs: now)
                VStack(spacing: metrics.length(0.05)) {
                    Text(day, format: .dateTime.weekday(.narrow))
                        .widgetCaption(metrics.text(0.14))
                        .foregroundStyle(WidgetSecondaryStyle())
                    Text(day, format: .dateTime.day())
                        .widgetNumber(metrics.number(0.17), weight: isToday ? .bold : .medium, isTicking: false)
                        .foregroundStyle(isToday ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .frame(width: metrics.length(0.34), height: metrics.length(0.34))
                        .background { if isToday { Circle().fill(WidgetPalette.clock.docaFill) } }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}
