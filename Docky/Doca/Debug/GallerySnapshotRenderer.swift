//
//  GallerySnapshotRenderer.swift
//  Doca
//

#if DEBUG
import AppKit
import SwiftUI

/// Draws the gallery to PNG files and quits, without starting the dock:
///
///     Doca.app/Contents/MacOS/Doca --render-gallery <folder>
///
/// The panel is drawn in a window that is never shown, because `ImageRenderer`
/// leaves out scroll views and AppKit controls. Glass needs a screen behind
/// it, so a flat color stands in for it here.
enum GallerySnapshotRenderer {
    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--render-gallery"), arguments.count > flag + 1 else {
            return false
        }
        let folder = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        NSApp.setActivationPolicy(.prohibited)

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                func save(_ file: String, _ size: CGSize, _ view: some View) throws {
                    try write(view, size: size, appearance: appearance, to: folder.appending(path: "\(file)-\(name).png"))
                }
                let ideal = GalleryPanelPlacement.idealSize
                try save("all", ideal, panel { _ in })
                // Tall enough to show every item without scrolling.
                try save("everything", CGSize(width: ideal.width, height: 1500), panel { _ in })
                try save("clocks", ideal, panel { $0.show(.widgets(.clocks)) })
                try save("added", ideal, panel { model in
                    guard let item = model.items.values.first(where: { $0.paletteItem.isWidget(.timer) }) else { return }
                    model.show(.widgets(.productivity))
                    model.choose(.three, for: item)
                    model.highlightedItemID = item.id
                    model.confirm(item)
                })
                try save("dock-items", ideal, panel { $0.show(.dockItems) })
                try save("search", ideal, panel { $0.searchText = "clock" })
                try save("no-results", ideal, panel { $0.searchText = "hologram" })
                try save("smallest", GalleryPanelPlacement.minimumSize, panel { _ in })
                try save("remove-badges", CGSize(width: 620, height: 130), removeBadges)
            }
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func panel(_ prepare: (GalleryModel) -> Void) -> some View {
        let model = GalleryModel()
        model.open(with: GalleryItem.available().filter { item in
            // Drawing it starts the media service, which may ask for
            // permission to control the music app.
            if case .widget(_, .nowPlaying) = item.paletteItem { return false }
            return true
        })
        prepare(model)
        return GalleryPanelView(model: model, backgroundStyle: .flat)
    }

    private static var removeBadges: some View {
        HStack(spacing: 18) {
            ForEach([32, 48, 64, 96], id: \.self) { (size: CGFloat) in
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(.blue.gradient)
                    .padding(size * 0.09)
                    .frame(width: size, height: size)
                    .overlay(alignment: .topLeading) {
                        TileRemoveBadge(tileName: "Sample", tileSize: size) {}
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static func write(_ view: some View, size: CGSize, appearance: NSAppearance.Name, to url: URL) throws {
        let margin: CGFloat = 40
        let frame = CGRect(x: 0, y: 0, width: size.width + margin * 2, height: size.height + margin * 2)
        let host = NSHostingView(
            rootView: view
                .frame(width: size.width, height: size.height)
                .padding(margin)
                .background {
                    LinearGradient(colors: [.indigo, .teal, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        )
        host.frame = frame
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Lets widgets load their content and app icons appear.
        RunLoop.main.run(until: .now + 0.6)
        host.layoutSubtreeIfNeeded()

        guard let image = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(frame.width) * 2,
            pixelsHigh: Int(frame.height) * 2,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        image.size = frame.size
        host.cacheDisplay(in: host.bounds, to: image)
        guard let data = image.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }
}

private extension DockEditPaletteItem {
    func isWidget(_ widget: NativeWidget) -> Bool {
        if case .widget(_, .native(widget)) = self { return true }
        return false
    }
}
#endif
