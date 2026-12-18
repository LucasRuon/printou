import AppKit
import AVFoundation

/// Available space on the recording volume.
enum DiskSpace {
    /// Refuse to start below this limit.
    static let minimumToStart: Int64 = 300 * 1_048_576
    /// Warn during recording below this limit.
    static let warning: Int64 = 1_000 * 1_048_576
    /// Stop below this limit to preserve the recording.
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

/// Persist recording progress so completed segments survive a crash.
struct RecordingManifest: Codable {
    var id = UUID()
    var segments: [String]
    var asGIF: Bool
    var scale: Double
    var started = Date()

    private static var folder: URL {
        // Keep the original on-disk name across upgrades and language changes.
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

/// Offer recovery after an interrupted recording on the next launch.
enum RecordingRecovery {
    @MainActor
    static func offerRecovery() {
        let pending = RecordingManifest.pending()
        guard !pending.isEmpty else { return }
        Task { @MainActor in
            for manifest in pending { await handle(manifest) }
        }
    }

    /// Separate playable segments from incomplete files. A crash usually leaves the active
    /// segment without the final MP4 index, so AVFoundation cannot open it.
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
        alert.messageText = String(localized: "An interrupted recording is available")
        let when = manifest.started.formatted(date: .abbreviated, time: .shortened)
        var info = String(format: String(localized: "Recorded on %@. You can recover %@ min %@ s"), when, String(Int(total / 60)), String(Int(total) % 60))
        info += playable.count > 1 ? String(format: String(localized: " (%@ segments)."), String(playable.count)) : "."
        if !broken.isEmpty { info += String(localized: " The last segment is incomplete and will be discarded.") }
        alert.informativeText = info
        alert.addButton(withTitle: String(localized: "Recover"))
        alert.addButton(withTitle: String(localized: "Discard"))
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
            let dest = Output.uniqueURL(in: Output.tempFolder, name: Output.baseName(date: manifest.started) + String(localized: " recovered"), ext: "mp4")
            do {
                HUD.show(String(localized: "Joining segments…"), symbol: "hourglass")
                try await VideoExporter.concatenate(playable.map(\.url), to: dest)
                playable.forEach { try? FileManager.default.removeItem(at: $0.url) }
                final = dest
            } catch {
                HUD.error(String(format: String(localized: "Couldn’t join segments: %@"), error.localizedDescription))
            }
        }
        await CaptureCoordinator.shared.deliverVideo(final, scale: CGFloat(manifest.scale), asGIF: manifest.asGIF)
    }
}
