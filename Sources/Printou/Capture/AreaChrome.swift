import AppKit
import SwiftUI

/// Borda tracejada em volta da área sendo gravada ou rolada. Não recebe cliques
/// e fica fora da captura da própria operação.
final class AreaBorderWindow: NSWindow {
    init(cocoaRect: CGRect, color: NSColor) {
        let frame = cocoaRect.insetBy(dx: -4, dy: -4)
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .statusBar
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = BorderView(frame: CGRect(origin: .zero, size: frame.size), color: color)
    }

    private final class BorderView: NSView {
        let color: NSColor
        init(frame: CGRect, color: NSColor) { self.color = color; super.init(frame: frame) }
        required init?(coder: NSCoder) { fatalError() }
        override func draw(_ dirtyRect: NSRect) {
            let path = NSBezierPath(rect: bounds.insetBy(dx: 2, dy: 2))
            path.lineWidth = 2
            NSColor.white.withAlphaComponent(0.9).setStroke()
            path.stroke()
            path.setLineDash([6, 4], count: 2, phase: 0)
            color.setStroke()
            path.stroke()
        }
    }
}

final class EscapablePanel: KeyablePanel {
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// Painel flutuante com controles (Parar, Concluir…) perto da área.
@MainActor
func makeControlPanel<V: View>(_ view: V, near cocoaRect: CGRect, on screen: NSScreen, onEscape: (() -> Void)? = nil) -> NSPanel {
    let hosting = FirstMouseHostingView(rootView: view.padding(10))
    let size = hosting.fittingSize
    let visible = screen.visibleFrame
    var origin = CGPoint(x: cocoaRect.midX - size.width / 2, y: cocoaRect.minY - size.height - 14)
    if origin.y < visible.minY + 8 { origin.y = cocoaRect.maxY + 14 }
    if origin.y + size.height > visible.maxY - 8 { origin.y = visible.minY + 24 }
    origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)

    let panel = EscapablePanel(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
    panel.onEscape = onEscape
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .statusBar
    panel.isMovableByWindowBackground = true
    panel.worksWhenModal = true // os controles respondem mesmo com um diálogo aberto
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.contentView = hosting
    panel.orderFrontRegardless()
    return panel
}

extension View {
    /// Botão de vidro; `prominent` usa o vidro com a cor de destaque.
    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
    }
}

/// Contagem regressiva grande no centro da tela.
@MainActor
enum Countdown {
    static func run(seconds: Int) async {
        guard seconds > 0 else { return }
        let screen = NSScreen.withMouse()
        let model = CountdownModel(value: seconds)
        let hosting = NSHostingView(rootView: CountdownView(model: model))
        let size = CGSize(width: 160, height: 160)
        let panel = NSPanel(contentRect: CGRect(x: screen.frame.midX - 80, y: screen.frame.midY - 80, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = hosting
        panel.orderFrontRegardless()
        for v in stride(from: seconds, to: 0, by: -1) {
            model.value = v
            try? await Task.sleep(for: .seconds(1))
        }
        panel.orderOut(nil)
        try? await Task.sleep(for: .milliseconds(120)) // garante que o painel saiu da tela
    }

    final class CountdownModel: ObservableObject {
        @Published var value: Int
        init(value: Int) { self.value = value }
    }

    struct CountdownView: View {
        @ObservedObject var model: CountdownModel
        var body: some View {
            Text("\(model.value)")
                .font(.system(size: 84, weight: .bold, design: .rounded))
                .frame(width: 140, height: 140)
                .glassEffect(.regular, in: .circle)
                .frame(width: 160, height: 160)
                .contentTransition(.numericText())
                .animation(.snappy, value: model.value)
        }
    }
}

/// Escurece a tela inteira menos a área e bloqueia cliques fora dela.
/// São quatro faixas em volta da área, então nada cobre a área: cliques e rolagem chegam ao app.
@MainActor
final class AreaDimWindow {
    var onEscape: (() -> Void)?
    private var windows: [NSWindow] = []

    /// `hole` em coordenadas globais do Cocoa. `takesKey`: fica com o teclado (Esc cancela).
    init(screen: NSScreen, hole: CGRect, takesKey: Bool) {
        let f = screen.frame
        let h = hole.insetBy(dx: -3, dy: -3).intersection(f)
        let strips = [
            CGRect(x: f.minX, y: h.maxY, width: f.width, height: f.maxY - h.maxY), // acima
            CGRect(x: f.minX, y: f.minY, width: f.width, height: h.minY - f.minY), // abaixo
            CGRect(x: f.minX, y: h.minY, width: h.minX - f.minX, height: h.height), // esquerda
            CGRect(x: h.maxX, y: h.minY, width: f.maxX - h.maxX, height: h.height), // direita
        ].filter { $0.width > 0 && $0.height > 0 }
        for (i, r) in strips.enumerated() {
            let w = Strip(contentRect: r, styleMask: .borderless, backing: .buffered, defer: false)
            w.setFrame(r, display: false)
            w.canKey = takesKey && i == 0
            w.isOpaque = false
            w.backgroundColor = NSColor.black.withAlphaComponent(0.45)
            w.hasShadow = false
            w.level = NSWindow.Level(rawValue: 20) // acima dos apps, abaixo da barra de menus, da borda e dos controles
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let view = SwallowView()
            view.onEscape = { [weak self] in self?.onEscape?() }
            w.contentView = view
            w.onEscape = { [weak self] in self?.onEscape?() }
            windows.append(w)
        }
    }

    func orderFrontRegardless() { windows.forEach { $0.orderFrontRegardless() } }

    func makeKeyAndOrderFront(_ sender: Any?) {
        orderFrontRegardless()
        if let key = windows.first(where: { $0.canBecomeKey }) {
            key.makeKeyAndOrderFront(sender)
            key.makeFirstResponder(key.contentView)
        }
    }

    func orderOut(_ sender: Any?) { windows.forEach { $0.orderOut(sender) } }

    private final class Strip: NSWindow {
        var canKey = false
        var onEscape: (() -> Void)?
        override var canBecomeKey: Bool { canKey }
        override var worksWhenModal: Bool { true } // a captura responde mesmo com um diálogo aberto
        override func cancelOperation(_ sender: Any?) { onEscape?() }
    }

    /// Engole cliques e rolagem fora da área; Esc cancela.
    private final class SwallowView: NSView {
        var onEscape: (() -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { NSSound.beep() }
        override func rightMouseDown(with event: NSEvent) {}
        override func scrollWheel(with event: NSEvent) {}
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { onEscape?() } else { super.keyDown(with: event) }
        }
    }
}
