//
//  StopwatchWidgetView.swift
//  Doca
//

import SwiftUI

struct StopwatchWidgetView: View {
    let context: NativeWidgetContext

    private let service = StopwatchWidgetService.shared

    private static let sample: StopwatchState = {
        let start = NativeWidgetContext.sampleDate - 222.7
        var watch = StopwatchState()
        watch.start(at: start)
        for mark in [61.4, 118.9, 181.2] { watch.lap(at: start + mark) }
        return watch
    }()

    private var watch: StopwatchState { context.isSample ? Self.sample : service.watch }
    private var accent: Color { WidgetPalette.stopwatch.docaAccent }

    private var rate: WidgetRefreshRate {
        if context.isSample { return .still(NativeWidgetContext.sampleDate) }
        guard watch.isRunning else { return .still(.now) }
        // Tenths only in the panel, which is open for a moment at a time.
        return context.isExpanded ? .tenth : .second
    }

    var body: some View {
        // The digits change on whole seconds of elapsed time.
        WidgetTimeline(rate: rate, anchor: .now - watch.elapsed(at: .now)) { now in
            WidgetLayout(context: context, horizontalInset: context.span == 1 ? 0.08 : 0.14, verticalInset: 0.08) { metrics in
                if context.isExpanded {
                    panel(metrics, now: now)
                } else {
                    tile(metrics, now: now)
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ metrics: WidgetMetrics, now: Date) -> some View {
        let elapsed = watch.elapsed(at: now)
        if context.span == 1 {
            dial(elapsed, diameter: metrics.length(0.84)) {
                time(elapsed, size: metrics.number(0.26))
                    .padding(.horizontal, metrics.length(0.13))
            }
        } else {
            HStack(spacing: metrics.length(0.16)) {
                dial(elapsed, diameter: metrics.length(0.68)) {
                    Image(systemName: watch.isRunning ? "stopwatch.fill" : watch.isPristine ? "play.fill" : "pause.fill")
                        .font(.system(size: metrics.length(0.22), weight: .bold))
                        .foregroundStyle(accent)
                }
                VStack(alignment: .leading, spacing: 0) {
                    time(elapsed, size: metrics.number(context.span == 2 ? 0.38 : 0.46))
                    Text(caption)
                        .widgetCaption(metrics.text(0.17))
                        .foregroundStyle(WidgetSecondaryStyle())
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                if context.span > 2, !watch.lapDurations.isEmpty {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("This lap")
                            .widgetCaption(metrics.text(0.15))
                            .foregroundStyle(WidgetSecondaryStyle())
                        Text(WidgetText.duration(watch.currentLap(at: now)))
                            .widgetNumber(metrics.number(0.24))
                    }
                }
            }
        }
    }

    private func panel(_ metrics: WidgetMetrics, now: Date) -> some View {
        let elapsed = watch.elapsed(at: now)
        return VStack(alignment: .leading, spacing: metrics.length(0.1)) {
            PanelHeader(
                title: NativeWidget.stopwatch.title, symbolName: NativeWidget.stopwatch.symbolName,
                color: accent, metrics: metrics
            )
            HStack(spacing: metrics.length(0.08)) {
                Text(
                    number: WidgetText.duration(elapsed), unit: WidgetText.tenths(elapsed),
                    size: metrics.number(0.5), unitScale: 0.6
                )
                .widgetNumber(metrics.number(0.5), weight: .bold)
                Spacer(minLength: 0)
                if watch.isRunning {
                    WidgetIconButton(
                        title: String(localized: "Lap"), symbolName: "flag.fill", diameter: metrics.length(0.44)
                    ) { service.lap() }
                } else {
                    WidgetIconButton(
                        title: String(localized: "Reset"), symbolName: "arrow.counterclockwise",
                        diameter: metrics.length(0.44)
                    ) { service.reset() }
                        .disabled(watch.isPristine)
                }
                WidgetIconButton(
                    title: watch.isRunning ? String(localized: "Pause") : String(localized: "Start"),
                    symbolName: watch.isRunning ? "pause.fill" : "play.fill",
                    diameter: metrics.length(0.44),
                    fill: WidgetPalette.stopwatch.docaFill
                ) { service.toggle() }
            }
            Divider()
            laps(metrics, now: now)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private func laps(_ metrics: WidgetMetrics, now: Date) -> some View {
        if watch.lapDurations.isEmpty {
            Text("Your laps show up here.")
                .widgetCaption(metrics.text(0.16))
                .foregroundStyle(WidgetSecondaryStyle())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            WidgetScroll(isStill: context.isSample) {
                VStack(spacing: metrics.length(0.1)) {
                    lapRow(watch.currentLapNumber, watch.currentLap(at: now), metrics: metrics)
                    ForEach(Array(watch.lapDurations.enumerated().reversed()), id: \.offset) { index, lap in
                        lapRow(watch.currentLapNumber - watch.lapDurations.count + index, lap, metrics: metrics)
                            .foregroundStyle(WidgetSecondaryStyle())
                    }
                }
            }
        }
    }

    private func lapRow(_ number: Int, _ duration: TimeInterval, metrics: WidgetMetrics) -> some View {
        HStack {
            Text("Lap \(number)")
            Spacer(minLength: 0)
            Text(WidgetText.duration(duration) + WidgetText.tenths(duration))
                .monospacedDigit()
        }
        .widgetCaption(metrics.text(0.18))
        .accessibilityElement(children: .combine)
    }

    private func time(_ elapsed: TimeInterval, size: CGFloat) -> some View {
        Text(WidgetText.duration(elapsed)).widgetNumber(size, weight: .bold)
    }

    /// Thirty ticks that light up as the minute goes by.
    private func dial<Label: View>(_ elapsed: TimeInterval, diameter: CGFloat, @ViewBuilder label: () -> Label) -> some View {
        let second = Int(elapsed) % 60
        return ZStack {
            ForEach(0..<30, id: \.self) { index in
                Capsule()
                    .fill(accent.opacity(!watch.isPristine && index * 2 <= second ? 1 : 0.22))
                    .frame(width: diameter * 0.035, height: diameter * 0.1)
                    .offset(y: -diameter * 0.45)
                    .rotationEffect(.degrees(Double(index) * 12))
            }
            label()
        }
        .frame(width: diameter, height: diameter)
    }

    private var caption: String {
        if watch.isPristine { return String(localized: "Ready") }
        if !watch.isRunning { return String(localized: "Paused") }
        return watch.lapDurations.isEmpty
            ? String(localized: "Running")
            : String(localized: "Lap \(watch.currentLapNumber)")
    }
}
