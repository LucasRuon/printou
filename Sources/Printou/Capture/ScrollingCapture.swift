import AppKit
import ScreenCaptureKit
import SwiftUI

/// O usuário escolhe uma área e rola o conteúdo (ou deixa o Printou rolar sozinho);
/// o Printou tira fotos e vai juntando.
@MainActor
final class ScrollingCaptureSession {
    final class Model: ObservableObject {
        @Published var heightPoints = 0
        @Published var status = "Role devagar para baixo ou para o lado"
        @Published var autoScrolling = false
        @Published var horizontal = false
        @Published var preview: CGImage?
    }

    /// Tamanho (em pontos) da caixa onde a prévia ao vivo é encaixada.
    private static let previewBox = CGSize(width: 220, height: 420)

    private static var current: ScrollingCaptureSession?

    private let screen: NSScreen
    private let rect: CGRect // pontos, topo esquerdo da tela
    private var source: (content: SCShareableContent, excluded: Set<CGWindowID>)?
    private var failures = ReadFailures()

    struct ReadFailures {
        private var count = 0
        mutating func shouldStop(afterSuccess success: Bool) -> Bool {
            count = success ? 0 : count + 1
            return count >= 5
        }
    }
    private var stitcher = DirectionalStitcher()
    private var timer: Timer?
    private var busy = false
    private var active = true
    private var border: AreaBorderWindow?
    private var dim: AreaDimWindow?
    private var panel: NSPanel?
    private var previewPanel: NSPanel?
    private var previewBusy = false
    private var previewDirty = false
    private let model = Model()
    private var scale: CGFloat = 2

    init(screen: NSScreen, rect: CGRect) {
        self.screen = screen
        self.rect = rect
    }

    func start() {
        Self.current?.cancel()
        Self.current = self
        let cocoa = screen.cocoaRect(fromTopLeft: rect)
        // Escurece e trava o resto da tela; só a área continua rolável.
        let dim = AreaDimWindow(screen: screen, hole: cocoa, takesKey: true)
        dim.onEscape = { [weak self] in self?.cancel() }
        NSApp.activate(ignoringOtherApps: true)
        dim.makeKeyAndOrderFront(nil)
        self.dim = dim
        border = AreaBorderWindow(cocoaRect: cocoa, color: .systemBlue)
        border?.orderFrontRegardless()
        panel = makeControlPanel(ControlsView(model: model,
                                              auto: { [weak self] in self?.startAutoScroll() },
                                              done: { [weak self] in self?.finish() },
                                              cancel: { [weak self] in self?.cancel() }),
                                 near: cocoa, on: screen, onEscape: { [weak self] in self?.cancel() })
        previewPanel = makePreviewPanel(near: cocoa)
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard !busy, !model.autoScrolling else { return }
        Task { await captureOnce() }
    }

    /// Tira uma foto da área e tenta encaixá-la na imagem montada.
    @discardableResult
    private func captureOnce() async -> ScrollStitcher.AddResult? {
        guard !busy, active else { return nil }
        busy = true
        defer { busy = false }
        let image: CGImage
        do {
            if source == nil {
                // O inventário da seleção antecede os controles. As faixas escuras ficam fora do recorte.
                guard let border, let panel, let previewPanel else { return nil }
                let windows: [NSWindow] = [border, panel, previewPanel]
                let content = try await ScreenCapture.content()
                guard active else { return nil }
                source = (content, Set(windows.map { CGWindowID($0.windowNumber) }))
            }
            guard let source else { return nil }
            image = try await ScreenCapture.snapshot(screen: screen, content: source.content,
                                                     sourceRect: rect, excluding: source.excluded)
            _ = failures.shouldStop(afterSuccess: true)
        } catch {
            source = nil
            if active && failures.shouldStop(afterSuccess: false) {
                stop()
                HUD.error(error.localizedDescription)
            }
            return nil
        }
        scale = CGFloat(image.width) / rect.width
        let result = await Task.detached(priority: .userInitiated) { [stitcher] in
            var s = stitcher
            let r = s.add(image)
            return (s, r)
        }.value
        guard active else { return nil }
        stitcher = result.0
        switch result.1 {
        case .lost: model.status = "Perdi o alinhamento: role mais devagar"
        case .appended, .first:
            model.status = model.autoScrolling ? "Rolando sozinho…" : "Role devagar para baixo ou para o lado"
        case .unchanged: break
        }
        model.heightPoints = Int(CGFloat(stitcher.totalLength) / scale)
        model.horizontal = stitcher.direction == .horizontal
        switch result.1 {
        case .first, .appended: refreshPreview()
        default: break
        }
        return result.1
    }

    // MARK: Prévia ao vivo

    /// Painel com a imagem montada até agora, ao lado da área (à direita; à esquerda se não couber).
    private func makePreviewPanel(near cocoa: CGRect) -> NSPanel {
        let visible = screen.visibleFrame
        let box = CGSize(width: Self.previewBox.width, height: min(max(cocoa.height, 200), max(200, visible.height - 160)))
        let hosting = NSHostingView(rootView: PreviewView(model: model, box: box).padding(10))
        let size = hosting.fittingSize
        var x = cocoa.maxX + 18
        if x + size.width > visible.maxX - 8 {
            x = cocoa.minX - 18 - size.width
            if x < visible.minX + 8 { x = visible.maxX - size.width - 8 } // não coube em lado nenhum
        }
        let y = min(max(cocoa.maxY - size.height, visible.minY + 8), visible.maxY - size.height - 8)
        let panel = NSPanel(contentRect: CGRect(origin: CGPoint(x: x, y: y), size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = hosting
        panel.orderFrontRegardless()
        previewBoxPixels = CGSize(width: box.width * 2, height: box.height * 2)
        return panel
    }

    private var previewBoxPixels = CGSize(width: 440, height: 840)

    /// Redesenha a prévia fora da thread principal; se chegar quadro novo no meio, refaz em seguida.
    private func refreshPreview() {
        guard active else { return }
        if previewBusy { previewDirty = true; return }
        previewBusy = true
        previewDirty = false
        let snapshot = stitcher
        let box = previewBoxPixels
        Task {
            let image = await Task.detached(priority: .utility) { snapshot.preview(fitting: box) }.value
            previewBusy = false
            guard active else { return }
            if let image { model.preview = image }
            if previewDirty { refreshPreview() }
        }
    }

    // MARK: Rolagem automática

    private func startAutoScroll() {
        guard !model.autoScrolling else { return }
        // Enviar eventos de rolagem exige a permissão de Acessibilidade.
        guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
            model.status = "Permita o Printou em Acessibilidade para rolar sozinho"
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            return
        }
        model.autoScrolling = true
        model.status = "Rolando sozinho…"
        Task { await autoScrollLoop() }
    }

    private func autoScrollLoop() async {
        let center = CGPoint(x: screen.cgFrame.minX + rect.midX, y: screen.cgFrame.minY + rect.midY)
        CGWarpMouseCursorPosition(center)
        let horizontal = stitcher.direction == .horizontal
        let step = Int32(max(40, (horizontal ? rect.width : rect.height) * 0.45))
        var stuck = 0
        while active, model.autoScrolling {
            let result = await captureOnce()
            guard active, model.autoScrolling else { return }
            if result == nil {
                try? await Task.sleep(for: .milliseconds(200))
                continue
            }
            if result == .unchanged { stuck += 1 } else { stuck = 0 }
            if stuck >= 3 || stitcher.totalLength >= stitcher.maxLength {
                finish()
                return
            }
            if let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                   wheel1: horizontal ? 0 : -step, wheel2: horizontal ? -step : 0, wheel3: 0) {
                event.location = center
                event.post(tap: .cghidEventTap)
            }
            try? await Task.sleep(for: .milliseconds(380))
        }
    }

    // MARK: Fim

    func finish() {
        stop()
        guard let image = stitcher.render() else { HUD.error("Nada foi capturado."); return }
        CaptureCoordinator.shared.deliver(image, scale: scale)
    }

    func cancel() { stop() }

    private func stop() {
        active = false
        model.autoScrolling = false
        timer?.invalidate()
        timer = nil
        border?.orderOut(nil)
        panel?.orderOut(nil)
        previewPanel?.orderOut(nil)
        dim?.orderOut(nil)
        border = nil
        panel = nil
        previewPanel = nil
        dim = nil
        if Self.current === self { Self.current = nil }
    }

    private struct PreviewView: View {
        @ObservedObject var model: Model
        let box: CGSize

        var body: some View {
            VStack(spacing: 8) {
                Text("Prévia").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                ZStack {
                    if let image = model.preview {
                        Image(decorative: image, scale: 2)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: box.width, height: box.height, alignment: model.horizontal ? .center : .top)
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
        }
    }

    private struct ControlsView: View {
        @ObservedObject var model: Model
        let auto: () -> Void
        let done: () -> Void
        let cancel: () -> Void

        var body: some View {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.up.and.down.text.horizontal").font(.system(size: 16))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.status).font(.system(size: 12, weight: .medium))
                            Text("\(model.heightPoints) pt de \(model.horizontal ? "largura" : "altura")").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        .frame(width: 230, alignment: .leading)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)

                    if !model.autoScrolling {
                        Button("Rolar sozinho", systemImage: "arrow.down.circle", action: auto).glassButton()
                            .help("O Printou rola a página até o fim (precisa de Acessibilidade)")
                    }
                    Button("Cancelar", action: cancel).glassButton()
                    Button("Concluir", action: done).glassButton(prominent: true)
                }
                .controlSize(.large)
            }
        }
    }
}
