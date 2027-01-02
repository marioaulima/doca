//
//  TimerWidgetView.swift
//  Doca
//

import SwiftUI

struct TimerWidgetView: View {
    let context: NativeWidgetContext

    @Environment(\.isOnWidgetTint) private var isOnTint
    private let service = TimerWidgetService.shared

    private static let sample: CountdownTimer = {
        var timer = CountdownTimer(duration: 15 * 60)
        timer.start(at: NativeWidgetContext.sampleDate - 318)
        return timer
    }()

    private var timer: CountdownTimer {
        context.isSample
            ? Self.sample
            : service.timer ?? CountdownTimer(duration: context.options.timerDuration)
    }

    private var rate: WidgetRefreshRate {
        if context.isSample { return .still(NativeWidgetContext.sampleDate) }
        return timer.status == .running ? .second : .still(.now)
    }

    private var accent: Color { isOnTint ? .white : WidgetPalette.timer.docaAccent }

    var body: some View {
        WidgetTimeline(rate: rate, anchor: timer.endDate ?? .now) { now in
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
        if context.span == 1 {
            ring(metrics, now: now, diameter: metrics.length(0.84)) {
                VStack(spacing: metrics.length(0.01)) {
                    stateIcon(size: metrics.length(0.14))
                    remaining(metrics.number(0.25), now: now)
                        .padding(.horizontal, metrics.length(0.12))
                }
            }
        } else {
            HStack(spacing: metrics.length(0.16)) {
                ring(metrics, now: now, diameter: metrics.length(0.68)) {
                    stateIcon(size: metrics.length(0.24))
                }
                VStack(alignment: .leading, spacing: 0) {
                    remaining(metrics.number(context.span == 2 ? 0.38 : 0.46), now: now)
                    Text(caption)
                        .widgetCaption(metrics.text(0.17))
                        .foregroundStyle(WidgetSecondaryStyle())
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                if context.span > 2, let end = timer.endDate {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Ends at")
                            .widgetCaption(metrics.text(0.15))
                            .foregroundStyle(WidgetSecondaryStyle())
                        Text(end, format: .dateTime.hour().minute())
                            .widgetNumber(metrics.number(0.22))
                    }
                }
            }
        }
    }

    private func panel(_ metrics: WidgetMetrics, now: Date) -> some View {
        VStack(spacing: metrics.length(0.12)) {
            PanelHeader(
                title: NativeWidget.timer.title, symbolName: NativeWidget.timer.symbolName,
                color: accent, metrics: metrics
            ) {
                Text(caption).foregroundStyle(WidgetSecondaryStyle())
            }
            HStack(spacing: 0) {
                WidgetIconButton(
                    title: String(localized: "Reset"), symbolName: "arrow.counterclockwise",
                    diameter: metrics.length(0.46)
                ) { service.reset() }
                    .disabled(!context.isSample && service.timer == nil)
                Spacer(minLength: 0)
                ring(metrics, now: now, diameter: metrics.length(1.48)) {
                    remaining(metrics.number(0.42), now: now)
                        .padding(.horizontal, metrics.length(0.2))
                }
                Spacer(minLength: 0)
                WidgetIconButton(
                    title: toggleTitle,
                    symbolName: isRunning ? "pause.fill" : timer.status == .finished ? "checkmark" : "play.fill",
                    diameter: metrics.length(0.46),
                    fill: isOnTint ? nil : WidgetPalette.timer.docaFill
                ) { service.toggle(defaultDuration: context.options.timerDuration) }
            }
            .frame(maxHeight: .infinity)
            presets(metrics)
        }
    }

    private func presets(_ metrics: WidgetMetrics) -> some View {
        VStack(spacing: metrics.length(0.06)) {
            HStack(spacing: metrics.length(0.06)) {
                ForEach(TimerWidgetService.presetMinutes, id: \.self) { minutes in
                    Button {
                        service.start(duration: TimeInterval(minutes * 60))
                    } label: {
                        Text(verbatim: "\(minutes)")
                            .widgetNumber(metrics.number(0.19))
                            .frame(maxWidth: .infinity)
                            .frame(height: metrics.length(0.34))
                    }
                    .buttonStyle(WidgetButtonStyle(shape: .capsule))
                    .accessibilityLabel(Text("Start \(minutes) min"))
                }
            }
            Text("minutes")
                .widgetCaption(metrics.text(0.14))
                .foregroundStyle(WidgetSecondaryStyle())
                .accessibilityHidden(true)
        }
    }

    private func ring<Label: View>(
        _ metrics: WidgetMetrics, now: Date, diameter: CGFloat, @ViewBuilder label: () -> Label
    ) -> some View {
        ZStack {
            // Empties as time goes by.
            ProgressRing(
                fraction: 1 - timer.progress(at: now),
                lineWidth: max(2, diameter * 0.085),
                color: timer.status == .paused ? accent.opacity(0.5) : accent
            )
            label()
        }
        .frame(width: diameter, height: diameter)
    }

    private func remaining(_ size: CGFloat, now: Date) -> some View {
        Text(WidgetText.countdown(timer.remaining(at: now)))
            .widgetNumber(size, weight: .bold)
    }

    private func stateIcon(size: CGFloat) -> some View {
        Image(systemName: stateSymbol)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(accent)
            .accessibilityHidden(true)
    }

    private var isRunning: Bool { timer.status == .running }

    private var toggleTitle: String {
        switch timer.status {
        case .running: String(localized: "Pause")
        case .ready, .paused: String(localized: "Start")
        case .finished: String(localized: "Done")
        }
    }

    private var stateSymbol: String {
        switch timer.status {
        case .ready: "play.fill"
        case .running: "timer"
        case .paused: "pause.fill"
        case .finished: "bell.fill"
        }
    }

    private var caption: String {
        switch timer.status {
        case .ready: String(localized: "Ready")
        case .running: String(localized: "of \(WidgetText.duration(timer.duration))")
        case .paused: String(localized: "Paused")
        case .finished: String(localized: "Time's up")
        }
    }
}
