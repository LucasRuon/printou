import AppKit
import Foundation

/// Eventos gravados junto com o vídeo (base do zoom automático do Studio).
/// Posições normalizadas (0…1) dentro da área gravada, origem no topo esquerdo; tempo em segundos do vídeo final.
struct StudioEvents: Codable {
    struct Sample: Codable { var t: Double; var x: Double; var y: Double }
    struct Click: Codable { var t: Double; var x: Double; var y: Double; var right: Bool }
    struct Key: Codable { var t: Double }

    var version = 1
    var areaSize: CGSize = .zero // pontos
    var moves: [Sample] = []
    var clicks: [Click] = []
    var keys: [Key] = []

    static var folder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Printou/Studio", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Arquivo de eventos de um vídeo, pelo nome (sobrevive a mover o vídeo para outra pasta).
    static func url(for video: URL) -> URL {
        let base = video.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression)
        return folder.appendingPathComponent(base).appendingPathExtension("json")
    }

    static func load(for video: URL) -> StudioEvents? {
        guard let data = try? Data(contentsOf: url(for: video)) else { return nil }
        return try? JSONDecoder().decode(StudioEvents.self, from: data)
    }

    func save(for video: URL) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.url(for: video), options: .atomic)
    }

    /// Posição do cursor no instante `t` (interpolação linear entre amostras).
    func position(at t: Double) -> CGPoint? {
        guard !moves.isEmpty else { return nil }
        var lo = 0, hi = moves.count - 1
        if t <= moves[lo].t { return CGPoint(x: moves[lo].x, y: moves[lo].y) }
        if t >= moves[hi].t { return CGPoint(x: moves[hi].x, y: moves[hi].y) }
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if moves[mid].t <= t { lo = mid } else { hi = mid }
        }
        let a = moves[lo], b = moves[hi]
        let f = (t - a.t) / max(1e-6, b.t - a.t)
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }
}

/// Grava mouse, cliques e teclas durante a gravação, descontando as pausas.
@MainActor
final class StudioEventRecorder {
    private(set) var events = StudioEvents()
    private let area: CGRect // coordenadas globais do Cocoa
    private var timer: Timer?
    private var clickMonitor: Any?
    private let keyTap = KeyTap()
    private var videoTimeBase = Date()
    private var pausedAt: Date?
    private var pausedTotal: TimeInterval = 0
    private var lastSample: CGPoint?

    init(area: CGRect) {
        self.area = area
        events.areaSize = area.size
    }

    private var now: Double {
        let reference = pausedAt ?? Date()
        return reference.timeIntervalSince(videoTimeBase) - pausedTotal
    }

    private func normalized(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - area.minX) / max(1, area.width), y: (area.maxY - p.y) / max(1, area.height))
    }

    func start() {
        videoTimeBase = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let p = NSEvent.mouseLocation
            let right = event.type == .rightMouseDown
            Task { @MainActor in
                guard let self, self.pausedAt == nil else { return }
                let n = self.normalized(p)
                self.events.clicks.append(.init(t: self.now, x: n.x, y: n.y, right: right))
            }
        }
        keyTap.onKeyDown = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.pausedAt == nil else { return }
                self.events.keys.append(.init(t: self.now))
            }
        }
        _ = keyTap.start() // sem a permissão, só não grava as teclas
    }

    private func sample() {
        guard pausedAt == nil else { return }
        let p = NSEvent.mouseLocation
        if let last = lastSample, abs(last.x - p.x) < 0.5, abs(last.y - p.y) < 0.5, events.moves.count > 1 { return }
        lastSample = p
        let n = normalized(p)
        events.moves.append(.init(t: now, x: n.x, y: n.y))
    }

    func pause() { if pausedAt == nil { pausedAt = Date() } }

    func resume() {
        guard let p = pausedAt else { return }
        pausedTotal += Date().timeIntervalSince(p)
        pausedAt = nil
    }

    /// Reiniciar: zera tudo.
    func reset() {
        events.moves.removeAll()
        events.clicks.removeAll()
        events.keys.removeAll()
        videoTimeBase = Date()
        pausedTotal = 0
        pausedAt = nil
    }

    func stop() -> StudioEvents {
        timer?.invalidate()
        timer = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        keyTap.stop()
        return events
    }
}
