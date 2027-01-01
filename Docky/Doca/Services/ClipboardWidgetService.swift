//
//  ClipboardWidgetService.swift
//  Doca
//

import AppKit
import Foundation
import Observation

/// Watches the clipboard while a clipboard widget is on screen. Everything it
/// keeps is in memory and goes away when Doca quits.
@Observable
final class ClipboardWidgetService {
    static let shared = ClipboardWidgetService()

    private static let pollInterval: TimeInterval = 1

    private(set) var history = ClipboardHistory()
    /// The item that was just copied from the widget, for a short confirmation.
    private(set) var copiedEntryID: UUID?
    /// True when reading would be refused, or would make macOS ask each time.
    private(set) var isAccessRestricted = false

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var viewerCount = 0
    @ObservationIgnored private var lastChangeCount: Int?
    @ObservationIgnored private var confirmation: Task<Void, Never>?

    private init() {}

    func beginWatching() {
        viewerCount += 1
        guard timer == nil else { return }
        poll()
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = Self.pollInterval / 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func endWatching() {
        viewerCount = max(0, viewerCount - 1)
        guard viewerCount == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    func copyMostRecent() {
        if let entry = history.entries.first { copy(entry) }
    }

    func copy(_ entry: ClipboardHistory.Entry) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let type: NSPasteboard.PasteboardType
        switch entry.content {
        case .text(let text):
            type = .string
            pasteboard.setString(text, forType: type)
        case .files(let urls):
            type = .fileURL
            pasteboard.writeObjects(urls as [NSURL])
        case .image(let png):
            type = .png
            pasteboard.setData(png, forType: type)
        }
        lastChangeCount = pasteboard.changeCount
        history.record(entry.content, types: [type.rawValue], at: .now)

        copiedEntryID = entry.id
        confirmation?.cancel()
        confirmation = Task {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { copiedEntryID = nil }
        }
    }

    func clear() {
        history.clear()
    }

    private func poll() {
        let pasteboard = NSPasteboard.general
        let restricted = Self.isRestricted(pasteboard)
        if isAccessRestricted != restricted { isAccessRestricted = restricted }
        let changeCount = pasteboard.changeCount
        guard !restricted, changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount

        let types = Self.types(of: pasteboard)
        // Checked before the contents are read at all.
        guard ClipboardHistory.mayRecord(types: types), let content = Self.content(of: pasteboard) else { return }
        // Something else was copied while reading, so the types may not belong
        // to these contents. The next poll looks at the new copy.
        guard pasteboard.changeCount == changeCount else {
            lastChangeCount = nil
            return
        }
        // An app may mark its copy as secret a moment after writing it, which
        // does not count as a new copy.
        let typesAfterReading = Self.types(of: pasteboard)
        guard ClipboardHistory.mayRecord(types: typesAfterReading) else { return }
        history.record(content, types: typesAfterReading, at: .now)
    }

    private static func types(of pasteboard: NSPasteboard) -> [String] {
        (pasteboard.types ?? []).map(\.rawValue)
            + (pasteboard.pasteboardItems ?? []).flatMap(\.types).map(\.rawValue)
    }

    private static func content(of pasteboard: NSPasteboard) -> ClipboardHistory.Content? {
        let onlyFiles: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: onlyFiles) as? [URL], !urls.isEmpty {
            return .files(urls)
        }
        if let text = pasteboard.string(forType: .string) { return .text(text) }
        if let png = pasteboard.data(forType: .png) { return .image(png: png) }
        return nil
    }

    private static func isRestricted(_ pasteboard: NSPasteboard) -> Bool {
        guard #available(macOS 15.4, *) else { return false }
        switch pasteboard.accessBehavior {
        case .ask, .alwaysDeny: return true
        default: return false
        }
    }
}
