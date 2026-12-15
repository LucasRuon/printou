@preconcurrency import AVFoundation
import AppKit
import ScreenCaptureKit
import SwiftUI

enum CaptureDevices {
    static var microphones: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
    }

    static var cameras: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                         mediaType: .video, position: .unspecified).devices
    }
}

/// Estado da gravação: barra de opções, início, pausa (em trechos), borda, teclas, cliques, câmera, fim.
@MainActor
final class RecordingController: ObservableObject {
    static let shared = RecordingController()

    @Published private(set) var isRecording = false
    @Published private(set) var isPaused = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var cameraOn = false
    @Published private(set) var asGIF = false
    var onStateChange: (() -> Void)?

    // Sessão atual
    private var recorder: ScreenRecorder?
    private var segments: [URL] = []
    private var options = ScreenRecorder.Options()
    private var recordedScreen: NSScreen?
    private var recordedRect: CGRect?
    private var recordedCocoaRect: CGRect = .zero
    private var segmentStart = Date()
    private var accumulated: TimeInterval = 0
    private var timer: Timer?
    private var stopping = false
    private var scale: CGFloat = 2
    private var nextIsGIF = false
    private var manifest: RecordingManifest?
    private var diskWarned = false
    private var tickCount = 0

    // Janelas
    private var border: AreaBorderWindow?
    private var panel: NSPanel?
    private var inputOverlay: InputOverlayWindow?
    private var camera: CameraWindow?
    private var dimWindow: AreaDimWindow?
    private var prepPanel: NSPanel?
    private var cursorHider: CursorHider?
    private var studio: StudioEventRecorder?

    var elapsedText: String {
        let s = Int(elapsed)
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    func toggle(gif: Bool = false) {
        if isRecording {
            stop()
        } else {
            nextIsGIF = gif
            CaptureCoordinator.shared.captureArea(purpose: .record)
        }
    }

    // MARK: Barra antes de gravar

    /// Depois de escolher a área: mostra as opções (microfone, áudio, câmera…) e espera ↩ ou ⌥↩.
    func prepare(screen: NSScreen, rect: CGRect?) {
        let gif = nextIsGIF
        nextIsGIF = false
        guard Settings.shared.recShowPrepBar else {
            Task { await start(screen: screen, rect: rect, asGIF: gif) }
            return
        }
        closePrep()
        let area = rect ?? CGRect(origin: .zero, size: screen.frame.size)
        let cocoa = screen.cocoaRect(fromTopLeft: area)
        if rect != nil {
            dimWindow = AreaDimWindow(screen: screen, hole: cocoa, takesKey: false)
            dimWindow?.orderFrontRegardless()
            border = AreaBorderWindow(cocoaRect: cocoa, color: .systemRed)
            border?.orderFrontRegardless()
        }
        let anchor = rect == nil ? CGRect(x: screen.frame.midX, y: screen.frame.midY, width: 0, height: 0) : cocoa
        let view = PrepBar(settings: .shared, preferGIF: gif,
                           start: { [weak self] gif in
                               self?.closePrep(keepDim: true)
                               Task { await self?.start(screen: screen, rect: rect, asGIF: gif) }
                           },
                           cancel: { [weak self] in self?.closePrep() })
        let p = makeControlPanel(view, near: anchor, on: screen, onEscape: { [weak self] in self?.closePrep() })
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        prepPanel = p
    }

    private func closePrep(keepDim: Bool = false) {
        prepPanel?.orderOut(nil)
        prepPanel = nil
        if !keepDim {
            dimWindow?.orderOut(nil)
            dimWindow = nil
            border?.orderOut(nil)
            border = nil
        }
    }

    // MARK: Início

    func start(screen: NSScreen, rect: CGRect?, content: SCShareableContent? = nil, asGIF: Bool? = nil) async {
        guard !isRecording else { return }
        self.asGIF = asGIF ?? nextIsGIF
        nextIsGIF = false
        let s = Settings.shared
        options = ScreenRecorder.Options(fps: s.recordFPS, showsCursor: s.recordShowCursor,
                                         systemAudio: s.recordSystemAudio && !self.asGIF,
                                         microphone: s.recordMicrophone && !self.asGIF,
                                         microphoneID: s.recMicrophoneID.isEmpty ? nil : s.recMicrophoneID,
                                         maxHeight: s.recMaxResolution.maxHeight, scaleTo1x: s.recScaleRetinaTo1x,
                                         mono: s.recMono)
        if let free = DiskSpace.available(), free < DiskSpace.minimumToStart {
            HUD.error("Pouco espaço em disco (\(DiskSpace.text(free)) livres). Libere espaço para gravar.")
            return
        }
        if options.microphone, !(await AVCaptureDevice.requestAccess(for: .audio)) {
            options.microphone = false
            HUD.error("Sem acesso ao microfone: gravando sem ele")
        }

        let area = rect ?? CGRect(origin: .zero, size: screen.frame.size)
        let cocoa = screen.cocoaRect(fromTopLeft: area)
        recordedScreen = screen
        recordedRect = rect
        recordedCocoaRect = cocoa
        scale = screen.backingScaleFactor

        // Janelas que entram na gravação.
        if s.showClicks || s.keystrokeMode != .off {
            let overlay = InputOverlayWindow(screen: screen, area: area)
            overlay.orderFrontRegardless()
            if !overlay.startListening(clicks: s.showClicks, keys: s.keystrokeMode) {
                HUD.error("Para mostrar as teclas, ative o Printou em Ajustes › Privacidade › Monitoramento de Entrada")
            }
            inputOverlay = overlay
        }
        if s.recordCamera { await openCamera() }
        if rect != nil {
            if s.recDimScreen, dimWindow == nil {
                dimWindow = AreaDimWindow(screen: screen, hole: cocoa, takesKey: false)
                dimWindow?.orderFrontRegardless()
            }
            if border == nil {
                border = AreaBorderWindow(cocoaRect: cocoa, color: .systemRed)
                border?.orderFrontRegardless()
            }
        }
        if s.recCountdown { await Countdown.run(seconds: 3) }

        segments = []
        accumulated = 0
        diskWarned = false
        tickCount = 0
        manifest = RecordingManifest(segments: [], asGIF: self.asGIF, scale: Double(scale))
        do {
            try await beginSegment()
        } catch {
            closeOverlays()
            manifest?.remove()
            manifest = nil
            HUD.error("Não consegui iniciar a gravação: \(error.localizedDescription)")
            return
        }
        isRecording = true
        isPaused = false
        elapsed = 0
        if !self.asGIF {
            studio = StudioEventRecorder(area: cocoa)
            studio?.start()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        if s.recHideCursorIdle || s.recHideCursorTyping, options.showsCursor {
            cursorHider = CursorHider(idle: s.recHideCursorIdle, typing: s.recHideCursorTyping) { [weak self] visible in
                Task { await self?.recorder?.setShowsCursor(visible) }
            }
        }
        if s.recShowControls {
            let anchor = rect == nil ? CGRect(x: screen.frame.midX, y: screen.visibleFrame.minY + 40, width: 0, height: 0) : cocoa
            panel = makeControlPanel(ControlsView(controller: self), near: anchor, on: screen)
        }
        onStateChange?()
    }

    private func tick() {
        elapsed = accumulated + (isPaused ? 0 : Date().timeIntervalSince(segmentStart))
        onStateChange?()
        tickCount += 1
        if tickCount % 10 == 0 { checkDisk() } // a cada ~5 s
    }

    /// Avisa quando o disco está acabando e encerra antes de perder a gravação.
    private func checkDisk() {
        guard isRecording, !isPaused, !stopping, let free = DiskSpace.available() else { return }
        if free < DiskSpace.critical {
            HUD.error("Disco quase cheio (\(DiskSpace.text(free)) livres): gravação encerrada e salva")
            stop()
        } else if free < DiskSpace.warning, !diskWarned {
            diskWarned = true
            HUD.error("Pouco espaço em disco: \(DiskSpace.text(free)) livres")
        }
    }

    /// Começa um trecho novo (início, depois de pausar ou ao reiniciar).
    private func beginSegment() async throws {
        guard let screen = recordedScreen else { return }
        let url = Output.uniqueURL(in: Output.tempFolder, name: Output.baseName() + " trecho", ext: "mp4")
        let recorder = ScreenRecorder(outputURL: url)
        let (fresh, included) = try await includedWindows()
        guard let display = ScreenCapture.display(for: screen, in: fresh) else { throw CaptureError.displayNotFound }
        try await recorder.start(display: display, rect: recordedRect, content: fresh, options: options, including: included)
        self.recorder = recorder
        segments.append(url)
        manifest?.segments = segments.map(\.path)
        manifest?.save()
        segmentStart = Date()
    }

    /// Conteúdo atualizado e as janelas do Printou que devem aparecer no vídeo.
    private func includedWindows() async throws -> (SCShareableContent, [SCWindow]) {
        try await Task.sleep(for: .milliseconds(150)) // dá tempo de o servidor de janelas registrar as janelas novas
        let content = try await ScreenCapture.content()
        var ids = Set([inputOverlay?.windowNumber, camera?.windowNumber].compactMap { $0 }.map { CGWindowID($0) })
        ids.formUnion(ScreenCapture.includedWindowIDs)
        return (content, content.windows.filter { ids.contains($0.windowID) })
    }

    // MARK: Pausar, reiniciar, câmera

    func togglePause() {
        guard isRecording, !stopping else { return }
        Task {
            if isPaused {
                do {
                    try await beginSegment()
                    isPaused = false
                    studio?.resume()
                } catch {
                    HUD.error("Não consegui retomar: \(error.localizedDescription)")
                }
            } else {
                accumulated += Date().timeIntervalSince(segmentStart)
                isPaused = true
                studio?.pause()
                try? await recorder?.stop()
                recorder = nil
            }
            tick()
        }
    }

    func restart() {
        guard isRecording, !stopping else { return }
        Task {
            try? await recorder?.stop()
            recorder = nil
            segments.forEach { try? FileManager.default.removeItem(at: $0) }
            segments = []
            manifest?.segments = []
            accumulated = 0
            studio?.reset()
            do {
                try await beginSegment()
                isPaused = false
                HUD.show("Gravação reiniciada", symbol: "arrow.counterclockwise")
            } catch {
                HUD.error("Não consegui reiniciar: \(error.localizedDescription)")
            }
            tick()
        }
    }

    private func openCamera() async {
        guard await CameraWindow.requestAccess() else {
            HUD.error("Sem acesso à câmera: ative o Printou em Ajustes › Privacidade › Câmera")
            return
        }
        let id = Settings.shared.recCameraID
        guard let cam = CameraWindow(near: recordedCocoaRect, deviceID: id.isEmpty ? nil : id) else {
            HUD.error("Nenhuma câmera encontrada")
            return
        }
        cam.orderFrontRegardless()
        camera = cam
        cameraOn = true
    }

    func toggleCamera() {
        Task {
            if let camera {
                camera.shutdown()
                self.camera = nil
                cameraOn = false
            } else {
                await openCamera()
            }
            if isRecording, let recorder, let (_, included) = try? await includedWindows() {
                try? await recorder.updateIncludedWindows(included)
            }
        }
    }

    // MARK: Fim

    private func closeOverlays() {
        cursorHider = nil
        inputOverlay?.stopListening()
        inputOverlay?.orderOut(nil)
        inputOverlay = nil
        camera?.shutdown()
        camera = nil
        cameraOn = false
        border?.orderOut(nil)
        border = nil
        panel?.orderOut(nil)
        panel = nil
        dimWindow?.orderOut(nil)
        dimWindow = nil
    }

    func stop() {
        guard isRecording, !stopping else { return }
        stopping = true
        timer?.invalidate()
        timer = nil
        let current = recorder
        Task {
            defer {
                manifest?.remove()
                manifest = nil
                stopping = false
                isRecording = false
                isPaused = false
                recorder = nil
                onStateChange?()
            }
            if let current { try? await current.stop() }
            let events = studio?.stop()
            studio = nil
            closeOverlays()
            let parts = segments.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !parts.isEmpty else {
                HUD.error("A gravação falhou: nenhum arquivo foi gerado")
                return
            }
            var final = parts[0]
            if parts.count > 1 {
                let dest = Output.uniqueURL(in: Output.tempFolder, name: Output.baseName(), ext: "mp4")
                do {
                    HUD.show("Juntando os trechos…", symbol: "hourglass")
                    try await VideoExporter.concatenate(parts, to: dest)
                    parts.forEach { try? FileManager.default.removeItem(at: $0) }
                    final = dest
                } catch {
                    HUD.error("Não consegui juntar os trechos: \(error.localizedDescription)")
                }
            } else {
                // Tira o " trecho" do nome.
                let clean = Output.uniqueURL(in: Output.tempFolder,
                                             name: final.deletingPathExtension().lastPathComponent.replacingOccurrences(of: " trecho", with: ""),
                                             ext: "mp4")
                if (try? FileManager.default.moveItem(at: final, to: clean)) != nil { final = clean }
            }
            events?.save(for: final) // base do zoom automático no editor de vídeo
            await CaptureCoordinator.shared.deliverVideo(final, scale: scale, asGIF: asGIF)
        }
    }

    func streamDidStopUnexpectedly(_ error: Error) {
        guard isRecording, !stopping, !isPaused else { return }
        HUD.error("A gravação parou: \(error.localizedDescription)")
        stop()
    }

    // MARK: Views

    private struct ControlsView: View {
        @ObservedObject var controller: RecordingController

        var body: some View {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        if controller.asGIF { Text("GIF").font(.system(size: 11, weight: .bold)) }
                        Circle().fill(controller.isPaused ? .orange : .red).frame(width: 10, height: 10)
                        Text(controller.isPaused ? "Pausado · \(controller.elapsedText)" : controller.elapsedText)
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    }
                    .padding(.horizontal, 16).frame(height: 36)
                    .glassEffect(.regular, in: .capsule)

                    Button { controller.togglePause() } label: {
                        Image(systemName: controller.isPaused ? "play.fill" : "pause.fill")
                    }
                    .glassButton()
                    .help(controller.isPaused ? "Retomar" : "Pausar")

                    Button { controller.restart() } label: { Image(systemName: "arrow.counterclockwise") }
                        .glassButton()
                        .help("Reiniciar a gravação")

                    Button { controller.toggleCamera() } label: {
                        Image(systemName: controller.cameraOn ? "video.fill" : "video.slash")
                    }
                    .glassButton()
                    .help(controller.cameraOn ? "Desligar câmera" : "Ligar câmera")

                    Button { controller.stop() } label: { Label("Parar", systemImage: "stop.fill") }
                        .buttonStyle(.glassProminent)
                        .tint(.red)
                }
                .controlSize(.large)
            }
        }
    }

    /// Opções antes de gravar (como no CleanShot): ↩ grava vídeo, ⌥↩ grava GIF, Esc cancela.
    private struct PrepBar: View {
        @ObservedObject var settings: Settings
        let preferGIF: Bool
        let start: (Bool) -> Void
        let cancel: () -> Void

        private var micName: String {
            guard settings.recordMicrophone else { return "Sem microfone" }
            return CaptureDevices.microphones.first { $0.uniqueID == settings.recMicrophoneID }?.localizedName ?? "Microfone padrão"
        }

        var body: some View {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        Menu {
                            Button("Sem microfone") { settings.recordMicrophone = false }
                            Divider()
                            Button("Microfone padrão do sistema") { settings.recordMicrophone = true; settings.recMicrophoneID = "" }
                            ForEach(CaptureDevices.microphones, id: \.uniqueID) { d in
                                Button(d.localizedName) { settings.recordMicrophone = true; settings.recMicrophoneID = d.uniqueID }
                            }
                        } label: {
                            Label(micName, systemImage: settings.recordMicrophone ? "mic.fill" : "mic.slash")
                        }
                        .menuStyle(.button).buttonStyle(.plain).fixedSize()
                        .help("Microfone")

                        toggle("speaker.wave.2.fill", "speaker.slash", $settings.recordSystemAudio, "Áudio do sistema")

                        Menu {
                            Button("Sem câmera") { settings.recordCamera = false }
                            Divider()
                            ForEach(CaptureDevices.cameras, id: \.uniqueID) { d in
                                Button(d.localizedName) { settings.recordCamera = true; settings.recCameraID = d.uniqueID }
                            }
                        } label: {
                            Image(systemName: settings.recordCamera ? "video.fill" : "video.slash")
                        }
                        .menuStyle(.button).buttonStyle(.plain).fixedSize()
                        .help("Câmera")

                        toggle("cursorarrow.click.2", "cursorarrow", $settings.showClicks, "Destacar cliques")
                        Button {
                            settings.keystrokeMode = settings.keystrokeMode == .off ? .shortcuts : .off
                        } label: {
                            Image(systemName: settings.keystrokeMode == .off ? "keyboard" : "keyboard.fill")
                                .opacity(settings.keystrokeMode == .off ? 0.45 : 1)
                                .frame(width: 30, height: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Mostrar teclas")
                    }
                    .padding(.horizontal, 12).frame(height: 40)
                    .glassEffect(.regular, in: .capsule)

                    Button { start(false) } label: { Label("Gravar vídeo", systemImage: "record.circle") }
                        .buttonStyle(.glassProminent).tint(.red)
                        .keyboardShortcut(preferGIF ? KeyboardShortcut(.return, modifiers: .option) : .defaultAction)
                    Button { start(true) } label: { Text("GIF") }
                        .glassButton()
                        .keyboardShortcut(preferGIF ? .defaultAction : KeyboardShortcut(.return, modifiers: .option))
                        .help(preferGIF ? "↩" : "⌥↩")
                    Button(action: cancel) { Image(systemName: "xmark") }
                        .glassButton()
                        .keyboardShortcut(.cancelAction)
                        .help("Cancelar (Esc)")
                }
                .controlSize(.large)
            }
        }

        private func toggle(_ on: String, _ off: String, _ value: Binding<Bool>, _ help: String) -> some View {
            Button { value.wrappedValue.toggle() } label: {
                Image(systemName: value.wrappedValue ? on : off)
                    .opacity(value.wrappedValue ? 1 : 0.45)
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(help)
        }
    }
}

/// Esconde o cursor da gravação quando ele está parado e/ou enquanto você digita.
@MainActor
final class CursorHider {
    private let idle: Bool
    private let typing: Bool
    private let setVisible: (Bool) -> Void
    private var visible = true
    private var lastMove = Date()
    private var mouseMonitor: Any?
    private var timer: Timer?
    private let keyTap = KeyTap()

    init(idle: Bool, typing: Bool, setVisible: @escaping (Bool) -> Void) {
        self.idle = idle
        self.typing = typing
        self.setVisible = setVisible
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.moved() }
        }
        if idle {
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.visible, Date().timeIntervalSince(self.lastMove) > 2 else { return }
                    self.update(false)
                }
            }
        }
        if typing {
            keyTap.onKeyDown = { [weak self] _ in Task { @MainActor in self?.update(false) } }
            _ = keyTap.start()
        }
    }

    private func moved() {
        lastMove = Date()
        update(true)
    }

    private func update(_ v: Bool) {
        guard v != visible else { return }
        visible = v
        setVisible(v)
    }

    deinit {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        timer?.invalidate()
        keyTap.stop()
    }
}
