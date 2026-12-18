import AppKit
import Carbon.HIToolbox
import SwiftUI

enum SelectionPurpose: Equatable {
    case screenshot, text(lineBreaks: Bool?), record, scrolling, allInOne

    var allowsWindowMode: Bool { self == .screenshot }

    var hint: String {
        switch self {
        case .screenshot: "Arraste para selecionar (segure Espaço para mover, ⌥ do centro, ⇧ quadrado) · Espaço: janela · ↩: tela inteira · Esc: cancelar"
        case .text: "Arraste sobre o texto que quer copiar · Esc: cancelar"
        case .record: "Arraste a área para gravar · clique ou ↩: tela inteira · Esc: cancelar"
        case .scrolling: "Arraste a área que vai rolar · Esc: cancelar"
        case .allInOne: "Arraste a área e escolha o que fazer · ↩: usar a seleção · Esc: cancelar"
        }
    }
}

enum SelectionResult {
    /// Retângulo em pontos, com origem no topo esquerdo da tela.
    case area(ScreenSnapshot, CGRect)
    case window(WindowInfo, ScreenSnapshot, transparent: Bool)
    case fullscreen(ScreenSnapshot)
}

/// Mostra a tela congelada em todos os monitores e espera o usuário escolher uma área ou janela.
@MainActor
final class SelectionSession {
    let snapshots: [ScreenSnapshot]
    let windows: [WindowInfo]
    let purpose: SelectionPurpose
    let freeze: Bool
    /// Seleção inicial (lembrar última área), em pontos com origem no topo esquerdo da tela.
    let initialSelection: (displayID: CGDirectDisplayID, rect: CGRect)?
    /// Modo "tela inteira": escolhe uma tela inteira (a que está com o mouse fica em destaque).
    let pickScreen: Bool
    var windowMode: Bool { didSet { redraw() } }
    private(set) var hoveredWindow: WindowInfo?
    /// Monitor em destaque no modo "tela inteira".
    private(set) var pickedDisplayID: CGDirectDisplayID?

    private var overlayWindows: [NSWindow] = []
    private var views: [SelectionView] = []
    private var continuation: CheckedContinuation<SelectionResult?, Never>?
    /// Grava `seletor pronto` quando o seletor está em todos os monitores.
    private let timing: SelectorTiming?
    private var activeObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?

    init(snapshots: [ScreenSnapshot], windows: [WindowInfo], purpose: SelectionPurpose, startInWindowMode: Bool,
         freeze: Bool = true, initialSelection: (displayID: CGDirectDisplayID, rect: CGRect)? = nil,
         pickScreen: Bool = false, timing: SelectorTiming? = nil) {
        self.timing = timing
        self.snapshots = snapshots
        self.windows = windows
        self.purpose = purpose
        self.freeze = freeze
        self.initialSelection = initialSelection
        self.pickScreen = pickScreen
        self.windowMode = startInWindowMode && purpose.allowsWindowMode && !pickScreen
    }

    /// Na abertura do app: liga o ScreenCaptureKit e monta a dica uma vez, para o primeiro seletor não partir a frio.
    /// A primeira foto de cada monitor custa ~100 ms a mais; uma de 1 ponto em cada um tira esse custo do primeiro atalho.
    @discardableResult
    static func warmUp() -> Task<Void, Never>? {
        guard CGPreflightScreenCaptureAccess() else { return nil } // sem permissão, nada de pedir agora
        _ = PassthroughHostingView(rootView: SelectionHint(text: SelectionPurpose.screenshot.hint)).fittingSize
        nonisolated(unsafe) let screens = NSScreen.screens // a foto só lê o número do monitor
        return Task {
            guard let content = try? await ScreenCapture.content() else { return }
            _ = try? await ScreenCapture.concurrently(screens.indices) { i in
                try await ScreenCapture.snapshot(screen: screens[i], content: content, sourceRect: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
        }
    }

    var pickedSnapshot: ScreenSnapshot? {
        snapshots.first { $0.screen.displayID == pickedDisplayID }
    }

    private var hintText: String {
        pickScreen ? "Passe o mouse sobre a tela que quer · clique ou ↩: capturar · Esc: cancelar" : purpose.hint
    }

    func run() async -> SelectionResult? {
        await withCheckedContinuation { c in
            continuation = c
            present()
        }
    }

    private func present() {
        NSCursor.crosshair.set() // antes do primeiro quadro, mesmo com outro app na frente
        var marks = StageMarks()
        for snap in snapshots {
            marks.begin()
            let window = OverlayWindow(contentRect: snap.screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.setFrame(snap.screen.frame, display: false)
            window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            window.isOpaque = freeze
            window.backgroundColor = freeze ? .black : .clear
            window.hasShadow = false
            window.acceptsMouseMovedEvents = true
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

            let container = NSView(frame: CGRect(origin: .zero, size: snap.screen.frame.size))
            container.wantsLayer = true
            if freeze {
                container.layer?.contents = snap.image
                container.layer?.contentsGravity = .resize
            }
            let view = SelectionView(snapshot: snap, session: self)
            if let initial = initialSelection, initial.displayID == snap.screen.displayID {
                view.preselect(initial.rect)
            }
            view.frame = container.bounds
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
            marks.end("janela")
            let hint = PassthroughHostingView(rootView: SelectionHint(text: hintText))
            hint.sizingOptions = [.intrinsicContentSize]
            hint.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(hint)
            NSLayoutConstraint.activate([
                hint.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                hint.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -36),
            ])
            window.contentView = container
            marks.end("dica")

            overlayWindows.append(window)
            views.append(view)
            window.display() // o primeiro quadro já pronto: sem ele, o clique que chega cedo atravessa a janela
            marks.end("desenho")
            window.orderFrontRegardless()
            marks.end("frente")
        }
        let built = ProcessInfo.processInfo.systemUptime
        // A ativação chega depois, sem clique: aí o AppKit refaz o cursor pelas áreas de cursor do seletor.
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyCrosshair()
                if !(NSApp.keyWindow is OverlayWindow) { self?.takeFocus() }
            }
        }
        // Um clique que chega antes de o sistema registrar o seletor cai no app de baixo e o traz para a frente;
        // o seletor cobre a tela, então volta a ficar com o mouse e o teclado.
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeFocus() }
        }
        marks.begin()
        takeFocus()
        retryFocus()
        marks.end("foco")
        updateHover(globalCG: globalMouseCG())
        updateScreenHover()
        applyCrosshair()
        marks.end("cursor")
        CATransaction.flush() // põe as janelas na tela agora, não no fim da volta do laço
        marks.end("flush")
        if let timing {
            CaptureLog.selectorReady(ms: CaptureLog.ms(since: timing.start), photos: timing.photosMs, screens: overlayWindows.count)
            CaptureLog.selectorStages(timing, built: built, shown: ProcessInfo.processInfo.systemUptime)
            CaptureLog.selectorDetail(marks.summary)
        }
    }

    /// Só o `--selftest-ui` liga: o próximo pedido de frente não é feito, como se o macOS o recusasse.
    nonisolated(unsafe) static var skipNextActivation = false

    private func takeFocus() {
        guard continuation != nil else { return }
        if Self.skipNextActivation {
            Self.skipNextActivation = false
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let mouseScreen = NSScreen.withMouse()
        if let index = snapshots.firstIndex(where: { $0.screen == mouseScreen }) {
            overlayWindows[index].makeKeyAndOrderFront(nil)
            overlayWindows[index].makeFirstResponder(views[index])
        }
    }

    /// O macOS pode recusar trazer o Printou para a frente; sem a frente, o seletor fica sem teclado e o Esc não fecha.
    /// Confere a cada 100 ms, até 5 vezes, e pede de novo.
    private func retryFocus(attempt: Int = 1) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.continuation != nil else { return }
                if NSApp.isActive, NSApp.keyWindow is OverlayWindow { return }
                self.takeFocus()
                if attempt < 5 { self.retryFocus(attempt: attempt + 1) }
            }
        }
    }

    private func applyCrosshair() {
        guard continuation != nil else { return }
        for (window, view) in zip(overlayWindows, views) { window.invalidateCursorRects(for: view) }
        NSCursor.crosshair.set()
    }

    /// Destaca a tela que está com o mouse (modo "tela inteira").
    func updateScreenHover() {
        guard pickScreen else { return }
        let id = NSScreen.withMouse().displayID
        if id != pickedDisplayID {
            pickedDisplayID = id
            redraw()
        }
    }

    func finish(_ result: SelectionResult?) {
        guard let continuation else { return }
        self.continuation = nil
        for observer in [activeObserver, resignObserver].compactMap({ $0 }) { NotificationCenter.default.removeObserver(observer) }
        activeObserver = nil
        resignObserver = nil
        for w in overlayWindows {
            w.orderOut(nil)
            // Com um diálogo modal aberto, a janela fechada ainda vive e recebe o movimento do mouse.
            w.contentView = nil
        }
        overlayWindows.removeAll()
        views.removeAll()
        NSCursor.arrow.set()
        continuation.resume(returning: result)
    }

    func updateHover(globalCG p: CGPoint) {
        guard windowMode else { return }
        let w = WindowInfo.frontmost(in: windows, at: p)
        if w?.id != hoveredWindow?.id {
            hoveredWindow = w
            redraw()
        }
    }

    func redraw() { views.forEach { $0.needsDisplay = true } }

    private func globalMouseCG() -> CGPoint {
        let p = NSEvent.mouseLocation
        return CGPoint(x: p.x, y: NSScreen.primaryHeight - p.y)
    }
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override var worksWhenModal: Bool { true } // a captura responde mesmo com um diálogo aberto
}

final class SelectionView: NSView {
    private let snap: ScreenSnapshot
    private let session: SelectionSession // o ciclo com a sessão acaba em `finish`
    private var dragStart: CGPoint?
    private var selection: CGRect?
    private var spaceHeld = false
    private var lastDrag: CGPoint = .zero
    private var mouse: CGPoint = .zero

    init(snapshot: ScreenSnapshot, session: SelectionSession) {
        self.snap = snapshot
        self.session = session
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = .clear
        let p = NSEvent.mouseLocation
        if snapshot.screen.frame.contains(p) {
            mouse = CGPoint(x: p.x - snapshot.screen.frame.minX, y: snapshot.screen.frame.maxY - p.y)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func preselect(_ rect: CGRect) {
        let r = rect.intersection(CGRect(origin: .zero, size: snap.screen.frame.size))
        if r.width > 4, r.height > 4 { selection = r }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    /// Pedidos de redesenho desde a criação; o autoteste confere que mover o mouse não pede nenhum.
    private(set) var redrawRequests = 0
    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            if newValue { redrawRequests += 1 } // o pedido, mesmo sem janela (aí `needsDisplay` lê sempre `false`)
            super.needsDisplay = newValue
        }
    }

    /// Sem nada a marcar, a película uniforme vai como cor da camada: nada de desenhar e enviar uma imagem
    /// do tamanho da tela no primeiro quadro, o trecho mais caro de abrir o seletor. Com seleção, janela ou tela
    /// em destaque, `draw(_:)` volta a desenhar tudo.
    override var wantsUpdateLayer: Bool {
        !session.pickScreen && !session.windowMode && !(selection.map { $0.width > 0 && $0.height > 0 } ?? false)
    }

    override func updateLayer() {
        layer?.contents = nil
        layer?.backgroundColor = NSColor.black.withAlphaComponent(session.freeze ? 0.08 : 0.2).cgColor
    }

    override func viewWillDraw() {
        super.viewWillDraw()
        if !wantsUpdateLayer { layer?.backgroundColor = .clear } // a película fica por conta do desenho
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private func toGlobalCG(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x + snap.screen.cgFrame.minX, y: p.y + snap.screen.cgFrame.minY)
    }

    private func viewRect(forGlobal r: CGRect) -> CGRect {
        r.offsetBy(dx: -snap.screen.cgFrame.minX, dy: -snap.screen.cgFrame.minY)
    }

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
    }

    // MARK: Eventos

    override func mouseEntered(with event: NSEvent) {
        session.updateScreenHover()
    }

    override func mouseMoved(with event: NSEvent) {
        mouse = point(event)
        NSCursor.crosshair.set()
        session.updateHover(globalCG: toGlobalCG(mouse))
        session.updateScreenHover()
    }

    override func mouseDown(with event: NSEvent) {
        NSCursor.crosshair.set()
        window?.makeKey()
        window?.makeFirstResponder(self)
        let p = point(event)
        if session.pickScreen {
            session.finish(.fullscreen(snap))
            return
        }
        if session.windowMode {
            session.updateHover(globalCG: toGlobalCG(p))
            if let w = session.hoveredWindow { session.finish(.window(w, snap, transparent: event.modifierFlags.contains(.shift))) }
            return
        }
        dragStart = p
        lastDrag = p
        selection = CGRect(origin: p, size: .zero)
    }

    override func mouseDragged(with event: NSEvent) {
        guard var start = dragStart else { return }
        var p = point(event)
        defer { lastDrag = p }
        // Espaço segurado: move a seleção inteira.
        if spaceHeld, let sel = selection {
            var d = CGPoint(x: p.x - lastDrag.x, y: p.y - lastDrag.y)
            d.x = min(max(d.x, -sel.minX), bounds.maxX - sel.maxX)
            d.y = min(max(d.y, -sel.minY), bounds.maxY - sel.maxY)
            start = CGPoint(x: start.x + d.x, y: start.y + d.y)
            dragStart = start
            selection = sel.offsetBy(dx: d.x, dy: d.y)
            mouse = p
            needsDisplay = true
            return
        }
        if event.modifierFlags.contains(.shift) {
            let side = max(abs(p.x - start.x), abs(p.y - start.y))
            p = CGPoint(x: start.x + (p.x >= start.x ? side : -side), y: start.y + (p.y >= start.y ? side : -side))
        }
        mouse = p
        if event.modifierFlags.contains(.option) {
            // ⌥: o ponto inicial vira o centro.
            let dx = abs(p.x - start.x), dy = abs(p.y - start.y)
            selection = CGRect(x: start.x - dx, y: start.y - dy, width: 2 * dx, height: 2 * dy).intersection(bounds)
        } else {
            selection = CGRect(p1: start, p2: p).intersection(bounds)
        }
        needsDisplay = true
    }

    override func keyUp(with event: NSEvent) {
        if Int(event.keyCode) == kVK_Space { spaceHeld = false }
    }

    override func mouseUp(with event: NSEvent) {
        spaceHeld = false
        guard let sel = selection else { return }
        dragStart = nil
        if sel.width < 4 || sel.height < 4 {
            selection = nil
            needsDisplay = true
            if session.purpose == .record { session.finish(.fullscreen(snap)) }
            return
        }
        session.finish(.area(snap, sel.integral))
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Escape:
            session.finish(nil)
        case kVK_Space:
            if dragStart != nil { spaceHeld = true; return } // durante o arraste, Espaço move a seleção
            guard !event.isARepeat, session.purpose.allowsWindowMode, !session.pickScreen else { return }
            selection = nil
            dragStart = nil
            session.windowMode.toggle()
            session.updateHover(globalCG: toGlobalCG(mouse))
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if session.pickScreen {
                session.finish(.fullscreen(session.pickedSnapshot ?? snap))
                return
            }
            if let sel = selection, sel.width >= 4, sel.height >= 4 {
                session.finish(.area(snap, sel.integral))
                return
            }
            if session.purpose == .screenshot || session.purpose == .record {
                let screen = NSScreen.withMouse()
                let target = session.snapshots.first { $0.screen == screen } ?? snap
                session.finish(.fullscreen(target))
            }
        default:
            break
        }
    }

    // MARK: Desenho

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let dim = NSColor.black.withAlphaComponent(0.42).cgColor

        if session.pickScreen {
            if session.pickedDisplayID == snap.screen.displayID {
                ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.18).cgColor)
                ctx.fill(bounds)
                ctx.setStrokeColor(NSColor.systemBlue.cgColor)
                ctx.setLineWidth(3)
                ctx.stroke(bounds.insetBy(dx: 1.5, dy: 1.5))
                drawLabel("Tela inteira — \(snap.screen.localizedName)", at: CGPoint(x: bounds.midX, y: bounds.midY), centered: true)
            } else {
                ctx.setFillColor(dim)
                ctx.fill(bounds)
            }
            return
        }

        if session.windowMode {
            if let w = session.hoveredWindow {
                let r = viewRect(forGlobal: w.frame)
                let path = CGMutablePath()
                path.addRect(bounds)
                path.addRect(r)
                ctx.addPath(path)
                ctx.setFillColor(dim)
                ctx.fillPath(using: .evenOdd)
                ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.18).cgColor)
                ctx.fill(r)
                ctx.setStrokeColor(NSColor.systemBlue.cgColor)
                ctx.setLineWidth(3)
                ctx.stroke(r.insetBy(dx: 1.5, dy: 1.5))
                let name = [w.ownerName, w.title].filter { !$0.isEmpty }.joined(separator: " — ")
                if r.intersects(bounds), !name.isEmpty {
                    drawLabel(name, at: CGPoint(x: max(r.midX, 0), y: max(r.midY, 0)), centered: true)
                }
            } else {
                ctx.setFillColor(dim)
                ctx.fill(bounds)
            }
            return
        }

        if let sel = selection, sel.width > 0, sel.height > 0 {
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(sel)
            ctx.addPath(path)
            ctx.setFillColor(dim)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(sel.insetBy(dx: -0.5, dy: -0.5))
            let label = sizeLabel ?? ""
            var origin = CGPoint(x: sel.maxX + 8, y: sel.maxY + 8)
            if origin.y + 26 > bounds.maxY { origin.y = sel.maxY - 30 }
            if origin.x + 110 > bounds.maxX { origin.x = sel.maxX - 118 }
            drawLabel(label, at: origin, centered: false)
        } else {
            ctx.setFillColor(NSColor.black.withAlphaComponent(session.freeze ? 0.08 : 0.2).cgColor)
            ctx.fill(bounds)
        }
    }

    /// Rótulo do tamanho da seleção em pixels, `<largura> × <altura>`; `nil` sem seleção.
    var sizeLabel: String? {
        guard let sel = selection, sel.width > 0, sel.height > 0 else { return nil }
        return "\(Int((sel.width * snap.scale).rounded())) × \(Int((sel.height * snap.scale).rounded()))"
    }

    private func drawLabel(_ text: String, at point: CGPoint, centered: Bool) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        var r = CGRect(x: point.x, y: point.y, width: size.width + 14, height: size.height + 8)
        if centered { r.origin.x -= r.width / 2; r.origin.y -= r.height / 2 }
        let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
        NSColor.black.withAlphaComponent(0.72).setFill()
        path.fill()
        str.draw(at: CGPoint(x: r.minX + 7, y: r.minY + 4))
    }
}

/// Dica de vidro na parte de baixo da tela congelada.
private struct SelectionHint: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 18).padding(.vertical, 10)
            .glassEffect(.regular, in: .capsule)
            .padding(10)
    }
}
