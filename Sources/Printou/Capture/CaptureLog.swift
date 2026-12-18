import Foundation
import os

/// Log selector latency to the macOS unified log.
/// Log numbers only. Never log filenames, window titles or images. Inspect with
/// `/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou" AND category == "capture"'`
@MainActor
enum CaptureLog {
    private static let logger = Logger(subsystem: "app.printou.Printou", category: "capture")
    private static let stagesLogger = Logger(subsystem: "app.printou.Printou", category: "capture-stages")

    /// Elapsed milliseconds until the selector appears on all displays and time spent taking snapshots.
    static func selectorReady(ms: Int, photos: Int, screens: Int) {
        logger.notice("selector ready ms=\(ms, privacy: .public) photos=\(photos, privacy: .public) screens=\(screens, privacy: .public)")
    }

    /// Break down latency by stage in milliseconds, from dispatch through preparation,
    /// ScreenCaptureKit enumeration, snapshots, window creation and presentation.
    static func selectorStages(_ timing: SelectorTiming, built: TimeInterval, shown: TimeInterval) {
        func ms(_ a: TimeInterval, _ b: TimeInterval) -> Int { max(0, Int(((b - a) * 1000).rounded())) }
        stagesLogger.notice("""
            stages start=\(ms(timing.start, timing.taskStart), privacy: .public) list=\(ms(timing.taskStart, timing.contentEnd), privacy: .public) \
            photos=\(ms(timing.contentEnd, timing.photosEnd), privacy: .public) build=\(ms(timing.photosEnd, built), privacy: .public) \
            show=\(ms(built, shown), privacy: .public)
            """)
    }

    /// Aggregate presentation timings across displays, e.g. `window=12 hint=30`.
    static func selectorDetail(_ summary: String) {
        stagesLogger.notice("detail \(summary, privacy: .public)")
    }

    /// Whole milliseconds since `start` on the system uptime clock.
    nonisolated static func ms(since start: TimeInterval) -> Int {
        max(0, Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded()))
    }
}

/// Selector start time and snapshot duration.
struct SelectorTiming {
    let start: TimeInterval
    let photosMs: Int
    var taskStart: TimeInterval = 0
    var contentEnd: TimeInterval = 0
    var photosEnd: TimeInterval = 0
}

/// Accumulate named stage timings in first-seen order.
struct StageMarks {
    private var last = ProcessInfo.processInfo.systemUptime
    private var totals: [(String, TimeInterval)] = []

    mutating func begin() { last = ProcessInfo.processInfo.systemUptime }

    mutating func end(_ name: String) {
        let now = ProcessInfo.processInfo.systemUptime
        if let i = totals.firstIndex(where: { $0.0 == name }) { totals[i].1 += now - last } else { totals.append((name, now - last)) }
        last = now
    }

    var summary: String { totals.map { "\($0.0)=\(Int(($0.1 * 1000).rounded()))" }.joined(separator: " ") }
}
