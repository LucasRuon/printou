import AppKit
import QuickLookThumbnailing
import SwiftUI

/// Capture History shows saved files and recent temporary captures.
@MainActor
final class HistoryWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: HistoryWindowController?
    private let model = HistoryModel()

    static func show() {
        if shared == nil { shared = HistoryWindowController() }
        guard let shared, let window = shared.window else { return }
        shared.model.reload()
        if !window.isVisible {
            AppPresence.windowOpened()
            window.center()
        }
        shared.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = String(localized: "Capture History")
        window.minSize = CGSize(width: 560, height: 380)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = NSHostingView(rootView: HistoryView(model: model))
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) { AppPresence.windowClosed() }
}

@MainActor
final class HistoryModel: ObservableObject {
    struct Entry: Identifiable, Hashable {
        var id: URL { url }
        let url: URL
        let date: Date
        let saved: Bool
        var isVideo: Bool { ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) }
    }

    @Published var entries: [Entry] = []
    @Published var thumbnails: [URL: NSImage] = [:]
    @Published var filter = ""

    var filtered: [Entry] {
        filter.isEmpty ? entries : entries.filter { $0.url.lastPathComponent.localizedCaseInsensitiveContains(filter) }
    }

    func reload() {
        let fm = FileManager.default
        var all: [URL: Entry] = [:]
        func date(_ u: URL) -> Date {
            (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        for u in History.recent { all[u] = Entry(url: u, date: date(u), saved: true) }
        let exts = ["png", "jpg", "jpeg", "heic", "gif", "mp4", "mov"]
        for u in (try? fm.contentsOfDirectory(at: Output.tempFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where exts.contains(u.pathExtension.lowercased()) && all[u] == nil {
            all[u] = Entry(url: u, date: date(u), saved: false)
        }
        entries = all.values.sorted { $0.date > $1.date }
        for e in entries where thumbnails[e.url] == nil { loadThumbnail(e.url) }
    }

    private func loadThumbnail(_ url: URL) {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 220, height: 160), scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
            guard let image = rep?.nsImage else { return }
            Task { @MainActor in self.thumbnails[url] = image }
        }
    }

    // Actions
    func open(_ e: Entry) {
        if e.isVideo || e.url.pathExtension.lowercased() == "gif" {
            AppDelegate.openFile(e.url, showQuickAccess: false)
        } else {
            EditorWindowController.open(fileURL: e.url)
        }
    }

    func restore(_ e: Entry) { AppDelegate.openFile(e.url, showQuickAccess: true) }

    func copy(_ e: Entry) {
        Output.copyFileToPasteboard(e.url)
        HUD.show(String(localized: "Copied"))
    }

    func reveal(_ e: Entry) { NSWorkspace.shared.activateFileViewerSelecting([e.url]) }

    func trash(_ e: Entry) {
        try? FileManager.default.trashItem(at: e.url, resultingItemURL: nil)
        reload()
    }

    func clearAll() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Clear history?")
        alert.informativeText = String(localized: "Temporary captures will move to the Trash. Saved files will stay in your captures folder and disappear from this list.")
        alert.addButton(withTitle: String(localized: "Clear"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for e in entries where !e.saved { try? FileManager.default.trashItem(at: e.url, resultingItemURL: nil) }
        History.clear()
        reload()
    }
}

private struct HistoryView: View {
    @ObservedObject var model: HistoryModel
    private let columns = [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 16)]

    var body: some View {
        Group {
            if model.entries.isEmpty {
                ContentUnavailableView(String(localized: "No captures yet"), systemImage: "clock.arrow.circlepath",
                                       description: Text(String(format: String(localized: "Captures appear here for %@ day(s) or until you clear history."), String(Settings.shared.historyDays))))
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(model.filtered) { e in
                            HistoryCell(entry: e, thumbnail: model.thumbnails[e.url])
                                .onTapGesture(count: 2) { model.open(e) }
                                .contextMenu {
                                    Button(String(localized: "Open")) { model.open(e) }
                                    Button(String(localized: "Show in Quick Access")) { model.restore(e) }
                                    Button(String(localized: "Copy")) { model.copy(e) }
                                    Button(String(localized: "Show in Finder")) { model.reveal(e) }
                                    Divider()
                                    Button(String(localized: "Move to Trash"), role: .destructive) { model.trash(e) }
                                }
                                .onDrag { NSItemProvider(contentsOf: e.url) ?? NSItemProvider() }
                        }
                    }
                    .padding(20)
                }
            }
        }
        .searchable(text: $model.filter, prompt: String(localized: "Search by name"))
        .toolbar {
            ToolbarItem {
                Button(String(localized: "Open Folder"), systemImage: "folder") { NSWorkspace.shared.open(Settings.shared.saveFolder) }
            }
            ToolbarItem {
                Button(String(localized: "Clear History…"), systemImage: "trash") { model.clearAll() }.disabled(model.entries.isEmpty)
            }
        }
    }
}

private struct HistoryCell: View {
    let entry: HistoryModel.Entry
    let thumbnail: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(.quaternary)
                }
                if entry.isVideo {
                    Image(systemName: "play.fill").font(.title2).padding(12).glassEffect(.regular, in: .circle)
                }
            }
            .frame(height: 130)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if !entry.saved {
                    Text(String(localized: "Temporary")).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 3)
                        .glassEffect(.regular, in: .capsule).padding(6)
                }
            }
            Text(entry.url.deletingPathExtension().lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
