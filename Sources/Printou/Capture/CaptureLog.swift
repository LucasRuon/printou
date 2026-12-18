import Foundation
import os

/// Registro da captura no log do macOS: quanto o seletor demorou para aparecer.
/// Só números, nunca nome de arquivo, título de janela ou imagem. Para ler:
/// `/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou" AND category == "captura"'`
@MainActor
enum CaptureLog {
    private static let logger = Logger(subsystem: "app.printou.Printou", category: "captura")
    private static let stagesLogger = Logger(subsystem: "app.printou.Printou", category: "captura-etapas")

    /// `ms`: do acionamento até o seletor em todos os monitores; `photos`: o que as fotos levaram.
    static func selectorReady(ms: Int, photos: Int, screens: Int) {
        logger.notice("seletor pronto ms=\(ms, privacy: .public) fotos=\(photos, privacy: .public) telas=\(screens, privacy: .public)")
    }

    /// Onde foi o tempo até o seletor, em ms de cada etapa: do acionamento ao início da preparação,
    /// a lista do ScreenCaptureKit, as fotos, montar as janelas e mostrá-las.
    static func selectorStages(_ timing: SelectorTiming, built: TimeInterval, shown: TimeInterval) {
        func ms(_ a: TimeInterval, _ b: TimeInterval) -> Int { max(0, Int(((b - a) * 1000).rounded())) }
        stagesLogger.notice("""
            etapas inicio=\(ms(timing.start, timing.taskStart), privacy: .public) lista=\(ms(timing.taskStart, timing.contentEnd), privacy: .public) \
            fotos=\(ms(timing.contentEnd, timing.photosEnd), privacy: .public) montar=\(ms(timing.photosEnd, built), privacy: .public) \
            mostrar=\(ms(built, shown), privacy: .public)
            """)
    }

    /// Detalhe de montar e mostrar o seletor, somado entre os monitores: `janela=12 dica=30 ...`.
    static func selectorDetail(_ summary: String) {
        stagesLogger.notice("detalhe \(summary, privacy: .public)")
    }

    /// Milissegundos inteiros desde `start` (`systemUptime`).
    nonisolated static func ms(since start: TimeInterval) -> Int {
        max(0, Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded()))
    }
}

/// Início da medição do seletor e o tempo das fotos.
struct SelectorTiming {
    let start: TimeInterval
    let photosMs: Int
    var taskStart: TimeInterval = 0
    var contentEnd: TimeInterval = 0
    var photosEnd: TimeInterval = 0
}

/// Soma o tempo de cada trecho nomeado, na ordem em que aparecem.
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
