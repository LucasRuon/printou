import Foundation

/// Um pedaço da gravação entre dois cortes. Os pedaços cobrem o vídeo inteiro, sem sobrar nem faltar tempo.
struct TimelinePiece: Identifiable, Equatable {
    var id = UUID()
    var start: Double
    var end: Double
    var removed = false

    var duration: Double { end - start }
}

/// Linha do tempo de cortes do editor de vídeo: divide no cursor, remove e restaura pedaços.
/// Os tempos são sempre os do vídeo original.
struct EditTimeline: Equatable {
    /// Pedaço mínimo que uma divisão pode deixar de cada lado.
    static let minimumPiece = 0.15

    private(set) var pieces: [TimelinePiece]

    init(duration: Double) {
        pieces = [TimelinePiece(start: 0, end: max(0.1, duration))]
    }

    var hasEdits: Bool { pieces.count > 1 || pieces.contains { $0.removed } }
    var hasRemoved: Bool { pieces.contains { $0.removed } }
    var duration: Double { pieces.last?.end ?? 0 }

    func piece(at t: Double) -> TimelinePiece? {
        pieces.first { t >= $0.start && t < $0.end } ?? (t >= duration ? pieces.last : nil)
    }

    func piece(id: UUID?) -> TimelinePiece? { pieces.first { $0.id == id } }

    /// Divide o pedaço que contém `t`. Devolve o pedaço da direita, ou `nil` se `t` está perto demais de uma borda.
    @discardableResult
    mutating func split(at t: Double) -> UUID? {
        guard let i = pieces.firstIndex(where: { t > $0.start + Self.minimumPiece && t < $0.end - Self.minimumPiece }) else { return nil }
        let left = pieces[i]
        let right = TimelinePiece(start: t, end: left.end, removed: left.removed)
        pieces[i].end = t
        pieces.insert(right, at: i + 1)
        return right.id
    }

    mutating func toggleRemoved(id: UUID) {
        guard let i = pieces.firstIndex(where: { $0.id == id }) else { return }
        pieces[i].removed.toggle()
    }

    mutating func restoreAll() {
        for i in pieces.indices { pieces[i].removed = false }
    }

    /// Volta a um vídeo inteiro, sem divisões.
    mutating func reset() { self = EditTimeline(duration: duration) }

    /// Trechos que ficam no vídeo final, dentro de `window` (o corte de início e fim). Trechos vizinhos viram um só.
    func keptRanges(in window: ClosedRange<Double>? = nil) -> [ClosedRange<Double>] {
        var result: [ClosedRange<Double>] = []
        for p in pieces where !p.removed {
            let lo = max(p.start, window?.lowerBound ?? 0), hi = min(p.end, window?.upperBound ?? duration)
            guard hi - lo > 0.001 else { continue }
            if let last = result.last, abs(last.upperBound - lo) < 0.001 {
                result[result.count - 1] = last.lowerBound...hi
            } else {
                result.append(lo...hi)
            }
        }
        return result
    }

    /// Se `t` cai num pedaço removido, o instante em que a reprodução deve pular (o fim desse pedaço, ou dos vizinhos removidos).
    func skipTarget(from t: Double) -> Double? {
        guard let p = piece(at: t), p.removed else { return nil }
        var end = p.end
        for q in pieces where q.start >= p.end - 0.0001 {
            guard q.removed, abs(q.start - end) < 0.001 else { break }
            end = q.end
        }
        return end
    }
}

// MARK: Zoom e eventos depois dos cortes

extension Array where Element == ZoomSegment {
    /// Leva os zooms (tempo do vídeo original) para o vídeo final, que só tem os trechos `ranges` emendados.
    /// Um zoom que atravessa um corte continua como um só.
    func remapped(keeping ranges: [ClosedRange<Double>]) -> [ZoomSegment] {
        var result: [ZoomSegment] = []
        var offset = 0.0
        for r in ranges {
            for s in self {
                let lo = Swift.max(s.start, r.lowerBound), hi = Swift.min(s.end, r.upperBound)
                guard hi - lo > 0.05 else { continue }
                var m = s
                m.start = lo - r.lowerBound + offset
                m.end = hi - r.lowerBound + offset
                if let i = result.lastIndex(where: { $0.id == s.id }), abs(result[i].end - m.start) < 0.001 {
                    result[i].end = m.end
                } else {
                    result.append(m)
                }
            }
            offset += r.upperBound - r.lowerBound
        }
        return result.sorted { $0.start < $1.start }
    }
}

extension StudioEvents {
    func remapped(keeping ranges: [ClosedRange<Double>]) -> StudioEvents {
        var e = self
        e.moves = []; e.clicks = []; e.keys = []
        var offset = 0.0
        for r in ranges {
            let shift = r.lowerBound - offset
            e.moves += moves.filter { r.contains($0.t) }.map { .init(t: $0.t - shift, x: $0.x, y: $0.y) }
            e.clicks += clicks.filter { r.contains($0.t) }.map { .init(t: $0.t - shift, x: $0.x, y: $0.y, right: $0.right) }
            e.keys += keys.filter { r.contains($0.t) }.map { .init(t: $0.t - shift) }
            offset += r.upperBound - r.lowerBound
        }
        return e
    }
}
