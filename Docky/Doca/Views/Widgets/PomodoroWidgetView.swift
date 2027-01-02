//
//  PomodoroWidgetView.swift
//  Doca
//

import SwiftUI

struct PomodoroWidgetView: View {
    let context: NativeWidgetContext

    @Environment(\.isOnWidgetTint) private var isOnTint
    private let service = PomodoroWidgetService.shared

    private static let sample: PomodoroSession = {
        let plan = PomodoroPlan()
        var now = NativeWidgetContext.sampleDate - 2 * (plan.focus + plan.shortBreak) - 437
        var session = PomodoroSession()
        for _ in 0..<2 {
            session.start(at: now, plan: plan)
            now += plan.focus
            _ = session.collectFinishedPhase(at: now)
            session.start(at: now, plan: plan)
            now += plan.shortBreak
            _ = session.collectFinishedPhase(at: now)
        }
        session.start(at: now, plan: plan)
        return session
    }()

    /// Each phase has its own color, so one look at the dock tells focus from
    /// break.
    static func tint(isSample: Bool) -> Color {
        color(of: isSample ? .focus : PomodoroWidgetService.shared.session.phase)
    }

    private static func color(of phase: PomodoroPhase) -> Color {
        switch phase {
        case .focus: WidgetPalette.focus
        case .shortBreak: WidgetPalette.shortBreak
        case .longBreak: WidgetPalette.longBreak
        }
    }

    private var session: PomodoroSession { context.isSample ? Self.sample : service.session }
    private var plan: PomodoroPlan { context.options.pomodoroPlan }
    private var accent: Color { isOnTint ? .white : Self.color(of: session.phase).docaAccent }

    private var rate: WidgetRefreshRate {
        if context.isSample { return .still(NativeWidgetContext.sampleDate) }
        return session.isRunning ? .second : .still(.now)
    }

    var body: some View {
        WidgetTimeline(rate: rate, anchor: session.endDate ?? .now) { now in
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
            VStack(spacing: metrics.length(0.05)) {
                Image(systemName: phaseSymbol)
                    .font(.system(size: metrics.length(0.2), weight: .bold))
                    .accessibilityHidden(true)
                remaining(metrics.number(0.3), now: now)
                ProgressBar(fraction: session.progress(at: now), height: metrics.length(0.06), color: accent)
                    .padding(.horizontal, metrics.length(0.08))
            }
        } else {
            HStack(spacing: metrics.length(0.16)) {
                ZStack {
                    ProgressRing(
                        fraction: session.progress(at: now), lineWidth: metrics.length(0.065), color: accent
                    )
                    Image(systemName: phaseSymbol)
                        .font(.system(size: metrics.length(0.24), weight: .bold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                }
                .frame(width: metrics.length(0.68), height: metrics.length(0.68))
                VStack(alignment: .leading, spacing: 0) {
                    remaining(metrics.number(context.span == 2 ? 0.38 : 0.46), now: now)
                    Text(caption)
                        .widgetCaption(metrics.text(0.17), weight: .semibold)
                        .opacity(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                if context.span > 2 {
                    cycle(dot: metrics.length(0.13))
                }
            }
        }
    }

    private func panel(_ metrics: WidgetMetrics, now: Date) -> some View {
        VStack(spacing: metrics.length(0.1)) {
            PanelHeader(
                title: session.phase.title, symbolName: phaseSymbol, color: accent, metrics: metrics
            ) {
                cycle(dot: metrics.length(0.12))
            }
            ZStack {
                ProgressRing(fraction: session.progress(at: now), lineWidth: metrics.length(0.12), color: accent)
                VStack(spacing: 0) {
                    remaining(metrics.number(0.44), now: now)
                    Text(panelCaption)
                        .widgetCaption(metrics.text(0.15))
                        .opacity(0.8)
                }
                .padding(.horizontal, metrics.length(0.22))
            }
            .frame(width: metrics.length(1.6), height: metrics.length(1.6))
            .frame(maxHeight: .infinity)
            HStack(spacing: metrics.length(0.2)) {
                WidgetIconButton(
                    title: String(localized: "Reset"), symbolName: "arrow.counterclockwise",
                    diameter: metrics.length(0.4)
                ) { service.reset() }
                WidgetIconButton(
                    title: session.isRunning ? String(localized: "Pause") : String(localized: "Start"),
                    symbolName: session.isRunning ? "pause.fill" : "play.fill",
                    diameter: metrics.length(0.5),
                    fill: isOnTint ? .white.opacity(0.3) : Self.color(of: session.phase).docaFill
                ) { service.toggle(plan: plan) }
                WidgetIconButton(
                    title: String(localized: "Skip"), symbolName: "forward.end.fill",
                    diameter: metrics.length(0.4)
                ) { service.skip() }
            }
        }
    }

    private func remaining(_ size: CGFloat, now: Date) -> some View {
        Text(WidgetText.countdown(session.remaining(at: now, plan: plan)))
            .widgetNumber(size, weight: .bold)
    }

    /// One dot per focus phase in the cycle.
    private func cycle(dot: CGFloat) -> some View {
        HStack(spacing: dot * 0.5) {
            ForEach(0..<PomodoroSession.focusesPerCycle, id: \.self) { index in
                Circle()
                    .fill(accent.opacity(index < session.completedFocusCount ? 1 : 0.28))
                    .frame(width: dot, height: dot)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("\(session.completedFocusCount) of \(PomodoroSession.focusesPerCycle) focus sessions done"))
    }

    private var phaseSymbol: String {
        switch session.phase {
        case .focus: "brain.head.profile"
        case .shortBreak: "cup.and.saucer.fill"
        case .longBreak: "figure.walk"
        }
    }

    private var caption: String {
        if !context.isSample, service.unseenFinishedPhase != nil {
            return session.phase == .focus ? String(localized: "Back to focus") : String(localized: "Take a break")
        }
        return session.isPaused ? String(localized: "Paused") : session.phase.title
    }

    private var panelCaption: String {
        if session.isPaused { return String(localized: "Paused") }
        guard let end = session.endDate else { return String(localized: "Ready") }
        return String(localized: "until \(end.formatted(.dateTime.hour().minute()))")
    }
}
