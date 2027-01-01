//
//  NativeWidgetTileView.swift
//  Doca
//

import SwiftUI

/// What a widget needs to know to draw itself.
struct NativeWidgetContext {
    let widget: NativeWidget
    /// Width in dock tiles: 1, 2 or 3.
    let span: Int
    /// True in the larger panel that opens on hover.
    let isExpanded: Bool
    let isWithinStack: Bool
    let settings: WidgetSettings
    /// Shows made-up content instead of the person's own data. The gallery and
    /// the snapshot renderer use it.
    var isSample = false

    var options: NativeWidgetOptions { NativeWidgetOptions(settings) }

    /// The moment that made-up content plays at: today, a bit after ten.
    static let sampleDate = Calendar.current.date(bySettingHour: 10, minute: 9, second: 36, of: .now) ?? .now
}

/// Draws the shared surface and picks the view for one of Doca's widgets.
struct NativeWidgetTileView: View {
    let context: NativeWidgetContext
    let cornerRadius: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    /// Whether the tint is really drawn, and so needs light text on top.
    private var showsTint: Bool {
        let preferences = DocaPreferences.shared
        return tint != nil && preferences.widgetColorMode == .colorful && preferences.showsWidgetTileBackgrounds
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(showsTint ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .environment(\.isOnWidgetTint, showsTint)
            .background { WidgetSurface(cornerRadius: cornerRadius, tint: tint) }
            .background {
                // The panel floats over the desktop with no dock behind it.
                if context.isExpanded { shape.fill(.regularMaterial) }
            }
            .modifier(AttentionPulse(isActive: callsForAttention, shape: shape))
            .clipShape(shape)
            .modifier(ClickThrough())
            .background {
                // Says which widget the numbers belong to.
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(context.widget.title)
            }
            .accessibilityElement(children: context.isExpanded ? .contain : .combine)
    }

    @ViewBuilder
    private var content: some View {
        switch context.widget {
        case .digitalClock: DigitalClockWidgetView(context: context)
        case .analogClock: AnalogClockWidgetView(context: context)
        case .worldClock: WorldClockWidgetView(context: context)
        case .timer: TimerWidgetView(context: context)
        case .stopwatch: StopwatchWidgetView(context: context)
        case .pomodoro: PomodoroWidgetView(context: context)
        case .yearProgress: YearProgressWidgetView(context: context)
        case .clipboard: ClipboardWidgetView(context: context)
        case .cpu: CPUWidgetView(context: context)
        case .memory: MemoryWidgetView(context: context)
        case .network: NetworkWidgetView(context: context)
        case .water: WaterWidgetView(context: context)
        }
    }

    /// Few widgets fill the whole tile with color: the ones whose color says
    /// something at a glance.
    private var tint: Color? {
        switch context.widget {
        case .water: WidgetPalette.water
        case .pomodoro: PomodoroWidgetView.tint(isSample: context.isSample)
        case .timer where callsForAttention: WidgetPalette.alert
        default: nil
        }
    }

    private var callsForAttention: Bool {
        guard !context.isSample else { return false }
        return switch context.widget {
        case .timer: TimerWidgetService.shared.timer?.status == .finished
        case .pomodoro: PomodoroWidgetService.shared.unseenFinishedPhase != nil
        default: false
        }
    }
}

extension EnvironmentValues {
    /// True on a tile filled with color, where accents give way to white.
    @Entry var isOnWidgetTint = false
}

/// Flashes a tile for a while, then leaves a bright border until the person
/// reacts.
private struct AttentionPulse<S: InsettableShape>: ViewModifier {
    let isActive: Bool
    let shape: S

    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        content.overlay {
            if isActive {
                ZStack {
                    shape.strokeBorder(.white.opacity(0.9), lineWidth: 2)
                    if !reducesMotion {
                        Flash(shape: shape)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private struct Flash: View {
        let shape: S
        @State private var isLit = false

        var body: some View {
            shape
                .fill(.white.opacity(isLit ? 0.45 : 0))
                .onAppear {
                    // An even count ends where it began, with the flash off.
                    withAnimation(.easeInOut(duration: 0.55).repeatCount(24, autoreverses: true)) { isLit = true } completion: {
                        isLit = false
                    }
                }
        }
    }
}

/// Lets the first click on a panel reach its buttons, because Doca is almost
/// never the active app.
private struct ClickThrough: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.allowsWindowActivationEvents(true)
        } else {
            content
        }
    }
}
