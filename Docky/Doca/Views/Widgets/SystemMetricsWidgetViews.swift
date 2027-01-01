//
//  SystemMetricsWidgetViews.swift
//  Doca
//

import SwiftUI

private extension NativeWidgetContext {
    var metrics: SystemMetrics { isSample ? .sample : SystemMetricsService.shared.metrics }
}

private extension View {
    /// Asks for a first reading, but never for the gallery.
    func loadsMetrics(unless isSample: Bool) -> some View {
        onAppear {
            if !isSample { SystemStatusService.shared.ensureFreshStatus() }
        }
    }
}

// MARK: CPU

struct CPUWidgetView: View {
    let context: NativeWidgetContext

    private var usage: Double { context.metrics.snapshot?.cpuUsagePercent ?? 0 }

    /// Warms up as the processor gets busy.
    private var color: Color {
        switch usage {
        case ..<60: WidgetPalette.cpu.docaAccent
        case ..<85: WidgetPalette.warning.docaAccent
        default: WidgetPalette.critical.docaAccent
        }
    }

    var body: some View {
        WidgetLayout(context: context, horizontalInset: context.span == 1 ? 0.08 : 0.15, verticalInset: 0.1) { metrics in
            if context.isExpanded {
                PercentPanel(
                    widget: .cpu, percent: usage, history: context.metrics.cpu, color: color, metrics: metrics,
                    details: [
                        (String(localized: "Average"), "\(Int(context.metrics.cpu.average.rounded()))%"),
                        (String(localized: "Peak"), "\(Int(context.metrics.cpu.peak.rounded()))%"),
                        (String(localized: "Cores"), "\(ProcessInfo.processInfo.activeProcessorCount)"),
                    ]
                )
            } else if context.span == 1 {
                ZStack {
                    ProgressRing(fraction: usage / 100, lineWidth: metrics.length(0.08), color: color)
                    VStack(spacing: metrics.length(-0.02)) {
                        PercentText(percent: usage, size: metrics.number(0.28))
                        Text("CPU")
                            .widgetCaption(metrics.text(0.14), weight: .semibold)
                            .foregroundStyle(WidgetSecondaryStyle())
                    }
                    .padding(.horizontal, metrics.length(0.14))
                }
                .frame(width: metrics.length(0.84), height: metrics.length(0.84))
            } else {
                HStack(spacing: metrics.length(0.14)) {
                    MetricLabel(title: "CPU", symbolName: "cpu", color: color, metrics: metrics) {
                        PercentText(percent: usage, size: metrics.number(0.4))
                    }
                    .layoutPriority(1)
                    Sparkline(
                        values: context.metrics.cpu.normalized(ceiling: 100),
                        capacity: context.metrics.cpu.capacity, color: color
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, metrics.length(0.06))
                }
            }
        }
        .loadsMetrics(unless: context.isSample)
    }
}

// MARK: Memory

struct MemoryWidgetView: View {
    let context: NativeWidgetContext

    private var usage: Double { context.metrics.snapshot?.memoryUsagePercent ?? 0 }
    private var used: String { WidgetText.gibibytes(context.metrics.snapshot?.usedMemoryBytes ?? 0) }
    private var total: String {
        WidgetText.gibibytes(context.metrics.snapshot?.totalMemoryBytes ?? ProcessInfo.processInfo.physicalMemory)
    }

    private var color: Color {
        usage < 90 ? WidgetPalette.memory.docaAccent : WidgetPalette.critical.docaAccent
    }

    var body: some View {
        WidgetLayout(context: context, horizontalInset: context.span == 1 ? 0.12 : 0.15, verticalInset: 0.1) { metrics in
            if context.isExpanded {
                PercentPanel(
                    widget: .memory, percent: usage, history: context.metrics.memory, color: color, metrics: metrics,
                    details: [
                        (String(localized: "Used"), "\(used) GB"),
                        (String(localized: "Installed"), "\(total) GB"),
                    ]
                )
            } else if context.span == 1 {
                VStack(spacing: metrics.length(0.05)) {
                    Text("Memory")
                        .widgetCaption(metrics.text(0.16), weight: .semibold)
                        .foregroundStyle(color)
                    PercentText(percent: usage, size: metrics.number(0.29))
                        .layoutPriority(1)
                    chips(metrics, count: 8)
                        .frame(height: metrics.length(0.14))
                }
            } else {
                VStack(alignment: .leading, spacing: metrics.length(0.07)) {
                    HStack(alignment: .center, spacing: metrics.length(0.1)) {
                        MetricLabel(title: "Memory", symbolName: "memorychip", color: color, metrics: metrics) {
                            amount(metrics)
                        }
                        Spacer(minLength: 0)
                        if context.span > 2 {
                            PercentText(percent: usage, size: metrics.number(0.34))
                        }
                    }
                    chips(metrics, count: context.span == 2 ? 16 : 26)
                        .frame(height: metrics.length(0.15))
                }
            }
        }
        .loadsMetrics(unless: context.isSample)
    }

    private func amount(_ metrics: WidgetMetrics) -> some View {
        let size = metrics.number(0.31)
        return Text(number: used, unit: String(localized: " of \(total) GB"), size: size, unitScale: 0.5)
            .widgetNumber(size, weight: .bold)
    }

    /// A row of memory chips that fill up from the left.
    private func chips(_ metrics: WidgetMetrics, count: Int) -> some View {
        let filled = Int((usage / 100 * Double(count)).rounded())
        return HStack(spacing: metrics.length(0.035)) {
            ForEach(0..<count, id: \.self) { index in
                RoundedRectangle(cornerRadius: metrics.length(0.025), style: .continuous)
                    .fill(index < filled ? AnyShapeStyle(color) : AnyShapeStyle(.quaternary))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Network

struct NetworkWidgetView: View {
    let context: NativeWidgetContext

    /// Traffic below this stays low in the chart instead of filling it.
    private static let chartFloor = 200_000.0

    private var download: WidgetMetricStream {
        WidgetMetricStream(
            title: String(localized: "Download"), symbolName: "arrow.down", color: WidgetPalette.download.docaAccent,
            speed: context.metrics.snapshot?.receivedBytesPerSecond ?? 0, history: context.metrics.download
        )
    }

    private var upload: WidgetMetricStream {
        WidgetMetricStream(
            title: String(localized: "Upload"), symbolName: "arrow.up", color: WidgetPalette.upload.docaAccent,
            speed: context.metrics.snapshot?.sentBytesPerSecond ?? 0, history: context.metrics.upload
        )
    }

    var body: some View {
        WidgetLayout(context: context, horizontalInset: context.span == 1 ? 0.1 : 0.15, verticalInset: 0.1) { metrics in
            if context.isExpanded {
                VStack(alignment: .leading, spacing: metrics.length(0.14)) {
                    PanelHeader(
                        title: NativeWidget.network.title, symbolName: NativeWidget.network.symbolName,
                        color: download.color, metrics: metrics
                    )
                    ForEach([download, upload], id: \.title) { stream in
                        panelRow(stream, metrics: metrics)
                    }
                }
            } else if context.span == 3 {
                HStack(spacing: metrics.length(0.2)) {
                    ForEach([download, upload], id: \.title) { stream in
                        ZStack(alignment: .bottom) {
                            chart(stream)
                                .opacity(0.6)
                                .frame(height: metrics.length(0.34))
                            VStack {
                                speed(stream, size: metrics.number(0.28), isStacked: false)
                                Spacer(minLength: 0)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            } else {
                HStack(spacing: metrics.length(0.12)) {
                    VStack(alignment: .leading, spacing: metrics.length(0.06)) {
                        ForEach([download, upload], id: \.title) { stream in
                            speed(stream, size: metrics.number(0.27), isStacked: context.span == 1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if context.span == 2 {
                        chart(download)
                            .frame(width: metrics.length(0.72))
                            .padding(.vertical, metrics.length(0.06))
                    }
                }
            }
        }
        .loadsMetrics(unless: context.isSample)
    }

    private func speed(_ stream: WidgetMetricStream, size: CGFloat, isStacked: Bool) -> some View {
        let amount = WidgetText.speed(stream.speed)
        return HStack(spacing: size * 0.22) {
            Image(systemName: stream.symbolName)
                .font(.system(size: size * 0.62, weight: .heavy))
                .foregroundStyle(stream.color)
            // A single tile has no room for "per second".
            Text(number: amount.number, unit: " \(isStacked ? String(amount.unit.prefix(2)) : amount.unit)", size: size)
                .widgetNumber(size, weight: .bold)
            if !isStacked { Spacer(minLength: 0) }
        }
        .accessibilityElement()
        .accessibilityLabel("\(stream.title), \(amount.number) \(amount.unit)")
    }

    private func panelRow(_ stream: WidgetMetricStream, metrics: WidgetMetrics) -> some View {
        VStack(alignment: .leading, spacing: metrics.length(0.05)) {
            speed(stream, size: metrics.number(0.3), isStacked: false)
            chart(stream)
                .frame(maxHeight: .infinity)
        }
    }

    private func chart(_ stream: WidgetMetricStream) -> some View {
        Sparkline(
            values: stream.history.normalized(floor: Self.chartFloor),
            capacity: stream.history.capacity, color: stream.color
        )
    }
}

private struct WidgetMetricStream {
    let title: String
    let symbolName: String
    let color: Color
    let speed: Double
    let history: MetricHistory
}

// MARK: Shared pieces

private struct PercentText: View {
    let percent: Double
    let size: CGFloat

    var body: some View {
        Text(number: "\(Int(percent.rounded()))", unit: "%", size: size)
            .widgetNumber(size, weight: .bold)
    }
}

private struct MetricLabel<Value: View>: View {
    let title: LocalizedStringKey
    let symbolName: String
    let color: Color
    let metrics: WidgetMetrics
    @ViewBuilder let value: () -> Value

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: metrics.length(0.06)) {
                Image(systemName: symbolName).accessibilityHidden(true)
                Text(title)
            }
            .widgetCaption(metrics.text(0.17), weight: .semibold)
            .foregroundStyle(color)
            value().layoutPriority(1)
        }
    }
}

/// The expanded panel for a metric that goes from 0 to 100%.
private struct PercentPanel: View {
    let widget: NativeWidget
    let percent: Double
    let history: MetricHistory
    let color: Color
    let metrics: WidgetMetrics
    let details: [(title: String, value: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.length(0.1)) {
            PanelHeader(title: widget.title, symbolName: widget.symbolName, color: color, metrics: metrics)
            PercentText(percent: percent, size: metrics.number(0.56))
            ZStack {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        if index > 0 { Spacer(minLength: 0) }
                        Rectangle().fill(.quaternary).frame(height: 0.5)
                    }
                }
                Sparkline(values: history.normalized(ceiling: 100), capacity: history.capacity, color: color)
            }
            .frame(maxHeight: .infinity)
            HStack {
                ForEach(details, id: \.title) { detail in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(detail.title)
                            .widgetCaption(metrics.text(0.14))
                            .foregroundStyle(WidgetSecondaryStyle())
                        Text(detail.value).widgetNumber(metrics.number(0.2))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
