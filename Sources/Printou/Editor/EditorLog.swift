import AppKit
import os

/// Registro do editor no log do macOS: se a janela parar de responder, mostra o que a bloqueava.
/// Nunca leva nome de arquivo, texto digitado nem imagem. Para ler:
/// `/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou"'`
@MainActor
enum EditorLog {
    private static let logger = Logger(subsystem: "app.printou.Printou", category: "editor")

    /// Títulos fixos dos alertas do Printou. O que não estiver aqui sai só com a classe da janela.
    private static let knownTitles: Set<String> = [
        "Salvar as alterações?", "Nome do preset", "Limpar o histórico?", "Nome da captura", "Há uma gravação interrompida",
        "O Printou precisa de permissão para gravar a tela", "Usar ⇧⌘3, ⇧⌘4 e ⇧⌘5 no Printou?",
    ]

    /// Uma linha se o clique for numa janela do editor; folhas e painéis são outras janelas.
    static func click(_ event: NSEvent) {
        guard let window = event.window, let editor = window.windowController as? EditorWindowController else { return }
        let active = window.isKeyWindow ? "sim" : "nao"
        // A folha presa a este editor também o bloqueia.
        let modal = (NSApp.modalWindow ?? window.attachedSheet).map(describe) ?? "nenhum"
        let selector = NSApp.windows.contains { $0 is OverlayWindow && $0.isVisible } ? "sim" : "nao"
        logger.notice("clique janela=\(window.windowNumber, privacy: .public) ferramenta=\(editor.doc.tool.rawValue, privacy: .public) ativa=\(active, privacy: .public) modal=\(modal, privacy: .public) seletor=\(selector, privacy: .public)")
    }

    static func close(window: NSWindow, asked: Bool) {
        logger.notice("fechar janela=\(window.windowNumber, privacy: .public) resultado=\(asked ? "perguntou" : "fechou", privacy: .public)")
    }

    private static func describe(_ dialog: NSWindow) -> String {
        let name = String(describing: type(of: dialog))
        guard let title = fixedTitle(in: dialog.contentView) else { return name }
        return "\(name) \"\(title)\""
    }

    private static func fixedTitle(in view: NSView?) -> String? {
        guard let view else { return nil }
        if let field = view as? NSTextField, !field.isEditable, knownTitles.contains(field.stringValue) { return field.stringValue }
        for sub in view.subviews { if let title = fixedTitle(in: sub) { return title } }
        return nil
    }
}

/// Com um diálogo modal aberto, o AppKit descarta o clique no editor antes de `sendEvent` e dos monitores de eventos.
/// A retirada da fila é o único ponto em que todo clique passa, e passa uma vez.
final class PrintouApplication: NSApplication {
    override func nextEvent(matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode,
                            dequeue: Bool) -> NSEvent? {
        let event = super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: dequeue)
        if dequeue, let event, event.type == .leftMouseDown { EditorLog.click(event) }
        return event
    }
}
