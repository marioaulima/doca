//
//  AnalogClockWidgetView.swift
//  Doca
//

import SwiftUI

struct AnalogClockWidgetView: View {
    let context: NativeWidgetContext

    private var showsSeconds: Bool { context.options.showsSecondsHand }

    var body: some View {
        WidgetTimeline(
            rate: context.isSample ? .still(NativeWidgetContext.sampleDate) : showsSeconds ? .second : .minute
        ) { now in
            let reading = ClockReading(
                date: now,
                calendar: .current,
                uses24Hour: ClockReading.prefers24Hour(.autoupdatingCurrent)
            )
            WidgetLayout(context: context, horizontalInset: 0.08, verticalInset: 0.08) { metrics in
                HStack(spacing: metrics.length(0.16)) {
                    ClockFace(reading: reading, showsSeconds: showsSeconds)
                        .aspectRatio(1, contentMode: .fit)
                    if context.span > 1 {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(now, format: .dateTime.weekday(context.span == 2 ? .abbreviated : .wide))
                                .widgetCaption(metrics.text(0.17), weight: .semibold)
                                .foregroundStyle(WidgetPalette.clock.docaAccent)
                            Text(now, format: .dateTime.day())
                                .widgetNumber(metrics.number(0.34), weight: .bold, isTicking: false)
                                .layoutPriority(1)
                            Text(now, format: .dateTime.month(context.span == 2 ? .abbreviated : .wide))
                                .widgetCaption(metrics.text(0.16))
                                .foregroundStyle(WidgetSecondaryStyle())
                        }
                        Spacer(minLength: 0)
                        if context.span > 2 {
                            Text(reading.time)
                                .widgetNumber(metrics.number(0.4), weight: .medium, isTicking: false)
                                .foregroundStyle(WidgetSecondaryStyle())
                                .padding(.trailing, metrics.length(0.1))
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(now, format: .dateTime.hour().minute()))
        }
    }
}

/// A clock face with hands, drawn to fit its frame.
struct ClockFace: View {
    enum Look {
        /// Follows the tile.
        case plain
        /// A dark or light disc that says whether it is night there.
        case disc(isNight: Bool)
    }

    let reading: ClockReading
    let showsSeconds: Bool
    var look: Look = .plain

    @Environment(\.colorScheme) private var colorScheme

    private var ink: Color {
        switch look {
        case .plain: .primary
        case .disc(let isNight): isNight ? .white : Color(white: 0.12)
        }
    }

    private var face: Color {
        switch look {
        case .plain: colorScheme == .dark ? .black.opacity(0.28) : .white.opacity(0.62)
        case .disc(let isNight): isNight ? Color(red: 0.12, green: 0.15, blue: 0.3) : Color(white: 0.97)
        }
    }

    private var isDetailed: Bool {
        if case .plain = look { return true }
        return false
    }

    var body: some View {
        GeometryReader { proxy in
            let diameter = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().fill(face)
                Circle().strokeBorder(ink.opacity(0.14), lineWidth: max(0.5, diameter * 0.012))
                ForEach(0..<12, id: \.self) { index in
                    let isQuarter = index.isMultiple(of: 3)
                    if isDetailed || isQuarter {
                        Capsule()
                            .fill(ink.opacity(isQuarter ? 0.85 : 0.35))
                            .frame(width: diameter * (isQuarter ? 0.035 : 0.022), height: diameter * (isQuarter ? 0.09 : 0.055))
                            .offset(y: -diameter * 0.405)
                            .rotationEffect(.degrees(Double(index) * 30))
                    }
                }
                hand(length: 0.25, width: isDetailed ? 0.07 : 0.09, angle: reading.hourAngle, color: ink, in: diameter)
                hand(length: 0.37, width: isDetailed ? 0.045 : 0.07, angle: reading.minuteAngle, color: ink, in: diameter)
                if showsSeconds {
                    hand(
                        length: 0.4, tail: 0.1, width: 0.02,
                        angle: reading.secondAngle, color: WidgetPalette.clock.docaAccent, in: diameter
                    )
                }
                Circle()
                    .fill(isDetailed ? WidgetPalette.clock.docaAccent : ink)
                    .frame(width: diameter * 0.085, height: diameter * 0.085)
            }
            .frame(width: diameter, height: diameter)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityHidden(true)
    }

    private func hand(
        length: CGFloat, tail: CGFloat = 0, width: CGFloat, angle: Double, color: Color, in diameter: CGFloat
    ) -> some View {
        Capsule()
            .fill(color)
            .frame(width: diameter * width, height: diameter * (length + tail))
            .offset(y: -diameter * (length - tail) / 2)
            .rotationEffect(.degrees(angle))
    }
}
