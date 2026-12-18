import Foundation

/// Segments between cuts cover the original recording without gaps or overlap.
struct TimelinePiece: Identifiable, Equatable {
    var id = UUID()
    var start: Double
    var end: Double
    var removed = false

    var duration: Double { end - start }
}

/// Split at the playhead, remove segments or restore them.
/// All times refer to the original video.
struct EditTimeline: Equatable {
    /// Minimum duration on either side of a split.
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

    /// Return the right-hand segment after splitting at t, or nil too close to an edge.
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

    /// Restore the original uncut video.
    mutating func reset() { self = EditTimeline(duration: duration) }

    /// Merge adjacent retained segments within the trim window.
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

    /// If t falls inside a removed span, skip to the end of the contiguous removed segments.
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

// MARK: Zoom and events after cuts

extension Array where Element == ZoomSegment {
    /// Map zooms from original time to the retained ranges of the final video.
    /// Keep a zoom spanning a cut as one continuous zoom.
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
