//
//  ClipboardWidgetView.swift
//  Doca
//

import SwiftUI

struct ClipboardWidgetView: View {
    let context: NativeWidgetContext

    private let service = ClipboardWidgetService.shared

    /// The gallery never looks at the real clipboard.
    private static let sample: ClipboardHistory = {
        var history = ClipboardHistory()
        let date = NativeWidgetContext.sampleDate
        let copies: [(ClipboardHistory.Content, TimeInterval)] = [
            (.text(String(localized: "Window seat, row 14")), 5_400),
            (.files([URL(fileURLWithPath: "/Budget 2027.numbers")]), 2_400),
            (.text("#FF8A3D"), 1_500),
            (.text("https://github.com/marioaulima/doca"), 660),
            (.text(String(localized: "Lunch with Ana at 12:30, the place by the river")), 40),
        ]
        for (content, age) in copies {
            history.record(content, types: ["public.data"], at: date - age)
        }
        return history
    }()

    private var entries: [ClipboardHistory.Entry] {
        context.isSample ? Self.sample.entries : service.history.entries
    }

    private var accent: Color { WidgetPalette.clipboard.docaAccent }

    var body: some View {
        if context.isSample {
            layout
        } else {
            layout
                .onAppear { service.beginWatching() }
                .onDisappear { service.endWatching() }
        }
    }

    private var layout: some View {
        WidgetLayout(context: context, horizontalInset: context.span == 1 ? 0.12 : 0.18, verticalInset: 0.1) { metrics in
            if context.isExpanded {
                panel(metrics)
            } else if context.span == 1 {
                VStack(spacing: metrics.length(0.07)) {
                    icon(for: entries.first, size: metrics.length(0.34))
                        .frame(height: metrics.length(0.42))
                    FadingLine(
                        text: previewText, font: .system(size: metrics.text(0.16), weight: .medium, design: .rounded)
                    )
                        .foregroundStyle(entries.isEmpty ? AnyShapeStyle(WidgetSecondaryStyle()) : AnyShapeStyle(.primary))
                }
            } else {
                HStack(spacing: metrics.length(0.16)) {
                    icon(for: entries.first, size: metrics.length(0.36))
                        .frame(width: metrics.length(0.46))
                    VStack(alignment: .leading, spacing: metrics.length(0.03)) {
                        FadingLine(
                            text: previewText,
                            font: .system(size: metrics.text(0.22), weight: .semibold, design: .rounded)
                        )
                        WidgetTimeline(rate: context.isSample ? .still(NativeWidgetContext.sampleDate) : .minute) { now in
                            Text(caption(now: now))
                                .widgetCaption(metrics.text(0.16))
                                .foregroundStyle(WidgetSecondaryStyle())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func panel(_ metrics: WidgetMetrics) -> some View {
        VStack(alignment: .leading, spacing: metrics.length(0.1)) {
            PanelHeader(
                title: NativeWidget.clipboard.title, symbolName: NativeWidget.clipboard.symbolName,
                color: accent, metrics: metrics
            ) {
                if !entries.isEmpty {
                    Button { service.clear() } label: {
                        Text("Clear")
                            .widgetCaption(metrics.text(0.15), weight: .semibold)
                            .padding(.horizontal, metrics.length(0.12))
                            .padding(.vertical, metrics.length(0.04))
                    }
                    .buttonStyle(WidgetButtonStyle(shape: .capsule))
                    .accessibilityLabel(Text("Clear History"))
                }
            }
            if entries.isEmpty {
                Text(service.isAccessRestricted && !context.isSample
                    ? "Clipboard access is off for Doca. You can allow it in System Settings, under Privacy & Security."
                    : "Things you copy show up here. They stay in memory and passwords are skipped.")
                    .font(.system(size: metrics.text(0.17), weight: .medium, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(WidgetSecondaryStyle())
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WidgetTimeline(rate: context.isSample ? .still(NativeWidgetContext.sampleDate) : .minute) { now in
                    WidgetScroll(isStill: context.isSample) {
                        VStack(spacing: metrics.length(0.06)) {
                            ForEach(entries) { entry in
                                row(entry, metrics: metrics, now: now)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private func row(_ entry: ClipboardHistory.Entry, metrics: WidgetMetrics, now: Date) -> some View {
        Button { service.copy(entry) } label: {
            HStack(spacing: metrics.length(0.08)) {
                icon(for: entry, size: metrics.length(0.18))
                    .frame(width: metrics.length(0.24))
                FadingLine(
                    text: entry.preview, font: .system(size: metrics.text(0.17), weight: .medium, design: .rounded)
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(Self.age(of: entry, now: now))
                    .widgetCaption(metrics.text(0.13))
                    .foregroundStyle(WidgetSecondaryStyle())
                    .fixedSize()
            }
            .padding(.horizontal, metrics.length(0.08))
            .frame(height: metrics.length(0.36))
        }
        .buttonStyle(WidgetButtonStyle(shape: .rect(cornerRadius: metrics.length(0.1), style: .continuous)))
        .accessibilityHint(Text("Copies this again"))
    }

    private func icon(for entry: ClipboardHistory.Entry?, size: CGFloat) -> some View {
        let isConfirming = entry != nil && !context.isSample && entry?.id == service.copiedEntryID
        let symbolName = switch entry?.content {
        case _ where isConfirming: "checkmark.circle.fill"
        case .text(let text): text.hasPrefix("http") ? "link" : "text.alignleft"
        case .files: "doc.fill"
        case .image: "photo.fill"
        case nil: "doc.on.clipboard"
        }
        return Image(systemName: symbolName)
            .font(.system(size: size * 0.9, weight: .semibold))
            .foregroundStyle(accent)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityHidden(true)
    }

    private var previewText: String {
        entries.first?.preview ?? String(localized: "Empty")
    }

    private func caption(now: Date) -> String {
        guard let first = entries.first else { return String(localized: "Nothing copied yet") }
        if !context.isSample, first.id == service.copiedEntryID { return String(localized: "Copied") }
        let age = Self.age(of: first, now: now)
        guard entries.count > 1 else { return age }
        return String(localized: "\(age) · \(entries.count - 1) more")
    }

    private static func age(of entry: ClipboardHistory.Entry, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(entry.date) / 60)
        return switch minutes {
        case ..<1: String(localized: "Now")
        case ..<60: String(localized: "\(minutes) min")
        default: String(localized: "\(minutes / 60) h")
        }
    }
}
