import Foundation
import os

/// Registro da captura no log do macOS: quanto o seletor demorou para aparecer.
/// Só números, nunca nome de arquivo, título de janela ou imagem. Para ler:
/// `/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou" AND category == "captura"'`
@MainActor
enum CaptureLog {
    private static let logger = Logger(subsystem: "app.printou.Printou", category: "captura")

    /// `ms`: do acionamento até o seletor em todos os monitores; `photos`: o que as fotos levaram.
    static func selectorReady(ms: Int, photos: Int, screens: Int) {
        logger.notice("seletor pronto ms=\(ms, privacy: .public) fotos=\(photos, privacy: .public) telas=\(screens, privacy: .public)")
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
}
