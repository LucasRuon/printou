import AppKit
import SwiftUI

/// Hosting view que aceita o primeiro clique mesmo sem a janela estar ativa.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Hosting view que não recebe cliques (para dicas sobre outras views).
final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Painel que pode virar janela-chave sem ativar o app (útil para Esc).
class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

extension Timer {
    /// Repete também com um diálogo modal ou um menu aberto (`scheduledTimer` só roda no modo padrão).
    static func repeating(every interval: TimeInterval, _ block: @escaping @Sendable (Timer) -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true, block: block)
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}

/// Adia uma ação na thread principal sem ocupar a fila principal: se a ação abrir um diálogo modal,
/// `DispatchQueue.main` e as Tasks continuam andando, e um novo print ainda responde.
enum MainLoop {
    static func run(after delay: TimeInterval = 0, _ action: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { action() } }
        RunLoop.main.add(timer, forMode: .common)
    }
}

/// Mensagens curtas e flutuantes ("Copiado", "Texto copiado"...).
@MainActor
enum HUD {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?
    private static var text: String?
    /// O texto do HUD na tela agora, se houver (usado pelo `--selftest-ui`).
    static var visibleText: String? { panel?.isVisible == true ? text : nil }

    static func show(_ text: String, symbol: String = "checkmark.circle.fill", duration: TimeInterval = 1.8,
                     action: (title: String, run: () -> Void)? = nil) {
        hideWork?.cancel()
        panel?.orderOut(nil)
        self.text = text

        let view = HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
            Text(text).font(.system(size: 14, weight: .medium)).lineLimit(3).frame(maxWidth: 420, alignment: .leading)
            if let action {
                Button(action.title) {
                    action.run()
                    panel?.orderOut(nil)
                }
                .buttonStyle(.glassProminent)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .padding(12) // espaço para a sombra e o brilho do vidro

        let hosting = FirstMouseHostingView(rootView: view)
        let size = hosting.fittingSize
        let screen = NSScreen.withMouse().visibleFrame
        let p = NSPanel(
            contentRect: CGRect(x: screen.midX - size.width / 2, y: screen.minY + 90, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = action == nil
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = hosting
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; p.animator().alphaValue = 1 }
        panel = p

        let work = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; p.animator().alphaValue = 0 }, completionHandler: {
                p.orderOut(nil)
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    static func error(_ text: String) { show(text, symbol: "exclamationmark.triangle.fill", duration: 3) }
}

/// Mostra o app no Dock e no ⌘Tab enquanto houver uma janela "normal" aberta (editor, ajustes).
@MainActor
enum AppPresence {
    private static var count = 0

    static func windowOpened() {
        count += 1
        if Settings.shared.showDockIcon, NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
    }

    static func windowClosed() {
        count = max(0, count - 1)
        if count == 0 { NSApp.setActivationPolicy(.accessory) }
    }
}

@MainActor
enum Permissions {
    static var hasScreenCapture: Bool { CGPreflightScreenCaptureAccess() }

    /// Pede a permissão de Gravação de Tela. Retorna `true` se já estiver concedida.
    static func ensureScreenCapture() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let asked = UserDefaults.standard.bool(forKey: "askedScreenCapture")
        UserDefaults.standard.set(true, forKey: "askedScreenCapture")
        if !asked, CGRequestScreenCaptureAccess() { return true }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "O Printou precisa de permissão para gravar a tela"
        alert.informativeText = "Abra Ajustes do Sistema › Privacidade e Segurança › Gravação de Tela e Áudio do Sistema, ative o Printou e abra o app de novo."
        alert.addButton(withTitle: "Abrir Ajustes")
        alert.addButton(withTitle: "Agora não")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return false
    }
}
