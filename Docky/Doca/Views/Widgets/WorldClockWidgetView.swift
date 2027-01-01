//
//  WorldClockWidgetView.swift
//  Doca
//

import SwiftUI

struct WorldClockWidgetView: View {
    let context: NativeWidgetContext

    private var cities: [WorldCity] { context.isSample ? WorldCity.defaults : context.options.cities }

    var body: some View {
        WidgetTimeline(rate: context.isSample ? .still(NativeWidgetContext.sampleDate) : .minute) { now in
            WidgetLayout(context: context, horizontalInset: 0.08, verticalInset: 0.08) { metrics in
                if context.isExpanded {
                    panel(metrics, now: now)
                } else {
                    HStack(spacing: metrics.length(0.06)) {
                        ForEach(cities.prefix(context.span)) { city in
                            cell(city, metrics: metrics, now: now)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    private func cell(_ city: WorldCity, metrics: WidgetMetrics, now: Date) -> some View {
        let reading = reading(for: city, now: now)
        return VStack(spacing: metrics.length(0.02)) {
            ClockFace(reading: reading, showsSeconds: false, look: .disc(isNight: reading.isNight))
                .frame(width: metrics.length(0.4), height: metrics.length(0.4))
            time(reading, size: metrics.number(0.21))
            Text(city.name)
                .widgetCaption(metrics.text(0.145))
                .foregroundStyle(WidgetSecondaryStyle())
        }
        .accessibilityElement(children: .combine)
    }

    private func panel(_ metrics: WidgetMetrics, now: Date) -> some View {
        VStack(alignment: .leading, spacing: metrics.length(0.14)) {
            PanelHeader(
                title: NativeWidget.worldClock.title,
                symbolName: NativeWidget.worldClock.symbolName,
                color: WidgetPalette.clock.docaAccent,
                metrics: metrics
            )
            ForEach(cities) { city in
                row(city, metrics: metrics, now: now)
                    .frame(maxHeight: .infinity)
            }
        }
    }

    private func row(_ city: WorldCity, metrics: WidgetMetrics, now: Date) -> some View {
        let reading = reading(for: city, now: now)
        return VStack(spacing: metrics.length(0.06)) {
            HStack(alignment: .center, spacing: metrics.length(0.1)) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(city.name)
                        .widgetCaption(metrics.text(0.21), weight: .semibold)
                    Text(relation(of: city, now: now))
                        .widgetCaption(metrics.text(0.15))
                        .foregroundStyle(WidgetSecondaryStyle())
                }
                Spacer(minLength: 0)
                time(reading, size: metrics.number(0.34))
                    .layoutPriority(1)
            }
            DayBand(hour: Double(reading.hour) + Double(reading.minute) / 60)
                .frame(height: metrics.length(0.09))
        }
        .accessibilityElement(children: .combine)
    }

    private func time(_ reading: ClockReading, size: CGFloat) -> some View {
        Text(number: reading.time, unit: reading.periodText.map { " \($0)" } ?? "", size: size, unitScale: 0.55)
            .widgetNumber(size, weight: .bold, isTicking: false)
    }

    private func reading(for city: WorldCity, now: Date) -> ClockReading {
        var calendar = Calendar.current
        calendar.timeZone = city.timeZone
        return ClockReading(date: now, calendar: calendar, uses24Hour: context.options.uses24Hour)
    }

    private func relation(of city: WorldCity, now: Date) -> String {
        let offset = city.offsetText(from: .current, at: now)
        return switch city.dayOffset(from: .current, at: now) {
        case 1...: String(localized: "Tomorrow, \(offset)")
        case ..<0: String(localized: "Yesterday, \(offset)")
        default: offset
        }
    }
}

private extension ClockReading {
    var isNight: Bool { hour < 6 || hour >= 18 }
}

/// The 24 hours of a day from night to light and back, with a mark at the
/// current hour.
private struct DayBand: View {
    let hour: Double

    private static let night = Color(red: 0.16, green: 0.2, blue: 0.42)
    private static let dawn = Color(red: 0.96, green: 0.6, blue: 0.36)
    private static let day = Color(red: 0.99, green: 0.84, blue: 0.45)

    private var gradient: Gradient {
        guard DocaPreferences.shared.widgetColorMode == .colorful else {
            return Gradient(stops: [
                .init(color: .primary.opacity(0.12), location: 0.2),
                .init(color: .primary.opacity(0.5), location: 0.5),
                .init(color: .primary.opacity(0.12), location: 0.8),
            ])
        }
        return Gradient(stops: [
            .init(color: Self.night, location: 0.18),
            .init(color: Self.dawn, location: 0.27),
            .init(color: Self.day, location: 0.5),
            .init(color: Self.dawn, location: 0.73),
            .init(color: Self.night, location: 0.82),
        ])
    }

    var body: some View {
        GeometryReader { proxy in
            let mark = proxy.size.height * 1.7
            Capsule()
                .fill(LinearGradient(gradient: gradient, startPoint: .leading, endPoint: .trailing))
                .overlay(alignment: .leading) {
                    Circle()
                        .fill(.white)
                        .overlay { Circle().strokeBorder(.black.opacity(0.35), lineWidth: 1) }
                        .frame(width: mark, height: mark)
                        .offset(x: (proxy.size.width - mark) * hour / 24)
                }
        }
        .accessibilityHidden(true)
    }
}
