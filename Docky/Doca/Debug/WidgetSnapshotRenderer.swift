//
//  WidgetSnapshotRenderer.swift
//  Doca
//

#if DEBUG
import AppKit
import SwiftUI

/// Draws Doca's widgets to PNG files and quits, so their look can be checked
/// without starting the dock:
///
///     Doca.app/Contents/MacOS/Doca --render-widgets <folder> [options]
///
///     --only cpu,water            only these widgets
///     --text-scale 1.5            as with a larger widget text setting
///     --settings '{"a": "b"}'     widget settings: text, numbers and booleans
///     --live                      saved state instead of sample data; leaves
///                                 the clipboard out
///
/// Preferences can be overridden for one run, for example with
/// `-doca.widgetColorMode monochrome`.
///
/// Each file shows one widget at every width and at three dock sizes plus its
/// expanded panel, in dark and light.
enum WidgetSnapshotRenderer {
    private static let tileSizes: [CGFloat] = [48, 64, 80]
    private static let gap: CGFloat = 8
    private static let panelSize: CGFloat = 240

    private struct Options {
        var textScale: CGFloat = 1
        var settings: WidgetSettings = [:]
        var isLive = false
    }

    static func runIfRequested() -> Bool {
        guard let path = argument(after: "--render-widgets") else { return false }
        let folder = URL(fileURLWithPath: path, isDirectory: true)

        var options = Options()
        options.textScale = argument(after: "--text-scale").flatMap(Double.init).map { CGFloat($0) } ?? 1
        options.settings = argument(after: "--settings").map { settings(from: $0) } ?? [:]
        options.isLive = CommandLine.arguments.contains("--live")

        var widgets = NativeWidget.allCases
        if let only = argument(after: "--only") {
            let names = Set(only.split(separator: ",").map(String.init))
            widgets = widgets.filter { names.contains($0.rawValue) }
        }
        if options.isLive { widgets.removeAll { $0 == .clipboard } }

        for widget in NativeWidget.allCases
        where widget.hasSettings == NativeWidgetActions.settingsSchema(for: widget).isEmpty {
            fail("\(widget.rawValue): hasSettings does not match its settings form")
        }

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for widget in widgets {
                try write(sheet(for: widget, options), to: folder.appending(path: "\(widget.rawValue).png"))
            }
            exit(EXIT_SUCCESS)
        } catch {
            fail("\(error)")
        }
    }

    private static func argument(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.count > index + 1 else { return nil }
        return arguments[index + 1]
    }

    private static func settings(from json: String) -> WidgetSettings {
        let values = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        return values.compactMapValues { value in
            if let text = value as? String { return .string(text) }
            guard let number = value as? NSNumber else { return nil }
            return CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(EXIT_FAILURE)
    }

    private static func sheet(for widget: NativeWidget, _ options: Options) -> some View {
        VStack(spacing: 0) {
            ForEach([ColorScheme.dark, .light], id: \.self) { scheme in
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(tileSizes, id: \.self) { tile in
                            HStack(spacing: 12) {
                                ForEach(widget.supportedSpanCounts, id: \.self) { span in
                                    tileView(widget, span: span, isExpanded: false, options)
                                        .frame(width: CGFloat(span) * tile + CGFloat(span - 1) * gap, height: tile)
                                }
                            }
                        }
                    }
                    if widget.isExpandable {
                        tileView(widget, span: 3, isExpanded: true, options)
                            .frame(width: panelSize, height: panelSize)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.78))
                .environment(\.colorScheme, scheme)
            }
        }
        .environment(\.widgetTextScale, options.textScale)
        .fixedSize()
    }

    private static func tileView(
        _ widget: NativeWidget, span: Int, isExpanded: Bool, _ options: Options
    ) -> some View {
        NativeWidgetTileView(
            context: NativeWidgetContext(
                widget: widget,
                span: span,
                isExpanded: isExpanded,
                isWithinStack: false,
                settings: options.settings,
                isSample: !options.isLive
            ),
            cornerRadius: 14
        )
    }

    private static func write(_ view: some View, to url: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }
}
#endif
