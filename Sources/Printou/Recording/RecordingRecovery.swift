import AppKit
import AVFoundation

/// Espaço livre no disco onde as gravações são escritas.
enum DiskSpace {
    /// Abaixo disso, nem começa a gravar.
    static let minimumToStart: Int64 = 300 * 1_048_576
    /// Abaixo disso, avisa durante a gravação.
    static let warning: Int64 = 1_000 * 1_048_576
    /// Abaixo disso, encerra a gravação para não perder o que já foi gravado.
    static let critical: Int64 = 150 * 1_048_576

    static func available(at url: URL = Output.tempFolder) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage { return important }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    static func text(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Registro em disco de uma gravação em andamento, para recuperar os trechos se o app travar.
struct RecordingManifest: Codable {
    var id = UUID()
    var segments: [String]
    var asGIF: Bool
    var scale: Double
    var started = Date()

    private static var folder: URL {
        let url = Output.tempFolder.appendingPathComponent("Recuperar", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var url: URL { Self.folder.appendingPathComponent("\(id.uuidString).json") }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }

    static func pending() -> [RecordingManifest] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: $0)) }
            .sorted { $0.started < $1.started }
    }
}

/// Na abertura do app: oferece recuperar gravações que ficaram pela metade (travamento, queda de energia).
enum RecordingRecovery {
    @MainActor
    static func offerRecovery() {
        let pending = RecordingManifest.pending()
        guard !pending.isEmpty else { return }
        Task { @MainActor in
            for manifest in pending { await handle(manifest) }
        }
    }

    /// Separa os trechos que o AVFoundation consegue abrir dos incompletos: o que estava sendo gravado
    /// na hora do travamento costuma ficar sem o índice final do MP4 e não é recuperável.
    nonisolated static func classify(_ manifest: RecordingManifest) async -> (playable: [(url: URL, duration: Double)], broken: [URL]) {
        var playable: [(url: URL, duration: Double)] = []
        var broken: [URL] = []
        for path in manifest.segments {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let asset = AVURLAsset(url: url)
            if let ok = try? await asset.load(.isPlayable), ok,
               let d = try? await asset.load(.duration).seconds, d > 0.5 {
                playable.append((url, d))
            } else {
                broken.append(url)
            }
        }
        return (playable, broken)
    }

    @MainActor
    private static func handle(_ manifest: RecordingManifest) async {
        let (playable, broken) = await classify(manifest)
        guard !playable.isEmpty else {
            broken.forEach { try? FileManager.default.removeItem(at: $0) }
            manifest.remove()
            return
        }

        let total = playable.reduce(0) { $0 + $1.duration }
        let alert = NSAlert()
        alert.messageText = "Há uma gravação interrompida"
        let when = manifest.started.formatted(date: .abbreviated, time: .shortened)
        var info = "Gravada em \(when). Dá para recuperar \(Int(total / 60)) min \(Int(total) % 60) s"
        info += playable.count > 1 ? " (\(playable.count) trechos)." : "."
        if !broken.isEmpty { info += " O último trecho ficou incompleto e será descartado." }
        alert.informativeText = info
        alert.addButton(withTitle: "Recuperar")
        alert.addButton(withTitle: "Descartar")
        NSApp.activate(ignoringOtherApps: true)
        let recover = alert.runModal() == .alertFirstButtonReturn

        defer {
            manifest.remove()
            broken.forEach { try? FileManager.default.removeItem(at: $0) }
        }
        guard recover else {
            playable.forEach { try? FileManager.default.removeItem(at: $0.url) }
            return
        }

        var final = playable[0].url
        if playable.count > 1 {
            let dest = Output.uniqueURL(in: Output.tempFolder, name: Output.baseName(date: manifest.started) + " recuperada", ext: "mp4")
            do {
                HUD.show("Juntando os trechos…", symbol: "hourglass")
                try await VideoExporter.concatenate(playable.map(\.url), to: dest)
                playable.forEach { try? FileManager.default.removeItem(at: $0.url) }
                final = dest
            } catch {
                HUD.error("Não consegui juntar os trechos: \(error.localizedDescription)")
            }
        }
        await CaptureCoordinator.shared.deliverVideo(final, scale: CGFloat(manifest.scale), asGIF: manifest.asGIF)
    }
}
