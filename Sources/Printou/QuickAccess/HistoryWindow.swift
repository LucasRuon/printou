import AppKit
import QuickLookThumbnailing
import SwiftUI

/// Janela "Histórico de capturas": tudo o que foi salvo e as capturas temporárias recentes.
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
        window.title = "Histórico de capturas"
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

    // Ações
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
        HUD.show("Copiado")
    }

    func reveal(_ e: Entry) { NSWorkspace.shared.activateFileViewerSelecting([e.url]) }

    func trash(_ e: Entry) {
        try? FileManager.default.trashItem(at: e.url, resultingItemURL: nil)
        reload()
    }

    func clearAll() {
        let alert = NSAlert()
        alert.messageText = "Limpar o histórico?"
        alert.informativeText = "As capturas temporárias (não salvas) vão para o Lixo. Os arquivos salvos na pasta de capturas continuam lá, só saem da lista."
        alert.addButton(withTitle: "Limpar")
        alert.addButton(withTitle: "Cancelar")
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
                ContentUnavailableView("Nenhuma captura ainda", systemImage: "clock.arrow.circlepath",
                                       description: Text("As capturas aparecem aqui por \(Settings.shared.historyDays) dia(s) ou até você limpar."))
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(model.filtered) { e in
                            HistoryCell(entry: e, thumbnail: model.thumbnails[e.url])
                                .onTapGesture(count: 2) { model.open(e) }
                                .contextMenu {
                                    Button("Abrir") { model.open(e) }
                                    Button("Mostrar no acesso rápido") { model.restore(e) }
                                    Button("Copiar") { model.copy(e) }
                                    Button("Mostrar no Finder") { model.reveal(e) }
                                    Divider()
                                    Button("Mover para o Lixo", role: .destructive) { model.trash(e) }
                                }
                                .onDrag { NSItemProvider(contentsOf: e.url) ?? NSItemProvider() }
                        }
                    }
                    .padding(20)
                }
            }
        }
        .searchable(text: $model.filter, prompt: "Buscar pelo nome")
        .toolbar {
            ToolbarItem {
                Button("Abrir pasta", systemImage: "folder") { NSWorkspace.shared.open(Settings.shared.saveFolder) }
            }
            ToolbarItem {
                Button("Limpar histórico…", systemImage: "trash") { model.clearAll() }.disabled(model.entries.isEmpty)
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
                    Text("Temporária").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 3)
                        .glassEffect(.regular, in: .capsule).padding(6)
                }
            }
            Text(entry.url.deletingPathExtension().lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
