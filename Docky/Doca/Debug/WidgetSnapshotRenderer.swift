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
///     Doca.app/Contents/MacOS/Doca --render-widgets <folder> [--only cpu,water]
///
/// Each file shows one widget at every width plus its expanded panel, in dark
/// and light, with sample data.
enum WidgetSnapshotRenderer {
    private static let tile: CGFloat = 64
    private static let gap: CGFloat = 8

    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--render-widgets"), arguments.count > flag + 1 else {
            return false
        }
        let folder = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        var widgets = NativeWidget.allCases
        if let only = arguments.firstIndex(of: "--only"), arguments.count > only + 1 {
            let names = Set(arguments[only + 1].split(separator: ",").map(String.init))
            widgets = widgets.filter { names.contains($0.rawValue) }
        }

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for widget in widgets {
                try write(sheet(for: widget), to: folder.appending(path: "\(widget.rawValue).png"))
            }
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func sheet(for widget: NativeWidget) -> some View {
        HStack(spacing: 0) {
            ForEach([ColorScheme.dark, .light], id: \.self) { scheme in
                HStack(alignment: .top, spacing: 16) {
                    ForEach(widget.supportedSpanCounts, id: \.self) { span in
                        tileView(widget, span: span, isExpanded: false)
                            .frame(width: width(span), height: tile)
                    }
                    if widget.isExpandable {
                        tileView(widget, span: 3, isExpanded: true)
                            .frame(width: width(3), height: width(3))
                    }
                }
                .padding(20)
                .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.78))
                .environment(\.colorScheme, scheme)
            }
        }
    }

    private static func tileView(_ widget: NativeWidget, span: Int, isExpanded: Bool) -> some View {
        NativeWidgetTileView(
            context: NativeWidgetContext(
                widget: widget,
                span: span,
                isExpanded: isExpanded,
                isWithinStack: false,
                settings: [:],
                isSample: true
            ),
            cornerRadius: 14
        )
    }

    private static func width(_ span: Int) -> CGFloat {
        CGFloat(span) * tile + CGFloat(span - 1) * gap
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
