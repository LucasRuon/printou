@preconcurrency import AVFoundation
import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - Teclas e cliques

/// Lê as teclas digitadas com um event tap só de escuta (precisa da permissão "Monitoramento de Entrada").
final class KeyTap {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    var onKeyDown: ((CGEvent) -> Void)?

    static var hasPermission: Bool { CGPreflightListenEventAccess() }

    func start() -> Bool {
        guard CGPreflightListenEventAccess() || CGRequestListenEventAccess() else { return false }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<KeyTap>.fromOpaque(refcon).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let t = me.tap { CGEvent.tapEnable(tap: t, enable: true) }
                } else if type == .keyDown {
                    me.onKeyDown?(event)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    deinit { stop() }
}

/// Converte um evento de tecla no texto que aparece na gravação.
enum KeystrokeFormatter {
    struct Stroke {
        var text: String
        var isShortcut: Bool
    }

    static func format(_ event: CGEvent) -> Stroke? {
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        var mods = ""
        if flags.contains(.maskControl) { mods += "⌃" }
        if flags.contains(.maskAlternate) { mods += "⌥" }
        if flags.contains(.maskShift) { mods += "⇧" }
        if flags.contains(.maskCommand) { mods += "⌘" }
        let isShortcut = flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate)

        let special: [Int: String] = [
            kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Space: "␣", kVK_Delete: "⌫",
            kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_DownArrow: "↓", kVK_UpArrow: "↑", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        ]
        if let s = special[code] { return Stroke(text: mods + s, isShortcut: isShortcut || !mods.isEmpty) }
        let name = Hotkey.keyName(UInt32(code))
        if name.hasPrefix("F"), name.count > 1 { return Stroke(text: mods + name, isShortcut: true) }

        if isShortcut { return Stroke(text: mods + name, isShortcut: true) }
        // Digitação comum: mostra o caractere de verdade (com maiúscula, acento etc.).
        let chars = NSEvent(cgEvent: event)?.characters ?? name.lowercased()
        guard !chars.isEmpty, chars.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return Stroke(text: chars, isShortcut: false)
    }
}

@MainActor
final class InputOverlayModel: ObservableObject {
    struct Click: Identifiable {
        let id = UUID()
        let point: CGPoint
        let right: Bool
    }

    @Published var clicks: [Click] = []
    @Published var keys = ""
    @Published var keysVisible = false
    private var lastWasTyping = false
    private var hideWork: DispatchWorkItem?

    func addClick(at p: CGPoint, right: Bool) {
        let c = Click(point: p, right: right)
        clicks.append(c)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            self?.clicks.removeAll { $0.id == c.id }
        }
    }

    func add(_ stroke: KeystrokeFormatter.Stroke, mode: KeystrokeMode) {
        switch mode {
        case .off: return
        case .shortcuts where !stroke.isShortcut: return
        default: break
        }
        if !stroke.isShortcut, lastWasTyping, keysVisible {
            keys = String((keys + stroke.text).suffix(32))
        } else {
            keys = stroke.text
        }
        lastWasTyping = !stroke.isShortcut
        keysVisible = true
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.3)) { self?.keysVisible = false }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }
}

/// Janela transparente sobre o monitor gravado que desenha os cliques e as teclas.
/// Ela é incluída de propósito na gravação.
@MainActor
final class InputOverlayWindow: NSWindow {
    let model = InputOverlayModel()
    private let keyTap = KeyTap()
    private var mouseMonitor: Any?
    private let screenFrame: CGRect

    /// `area` em pontos com origem no topo esquerdo da tela: as teclas aparecem embaixo dela.
    init(screen: NSScreen, area: CGRect) {
        screenFrame = screen.frame
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = NSHostingView(rootView: InputOverlayView(model: model, area: area))
    }

    /// Começa a escutar. Retorna `false` se as teclas não puderem ser lidas (sem permissão).
    func startListening(clicks: Bool, keys: KeystrokeMode) -> Bool {
        if clicks {
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return }
                let p = NSEvent.mouseLocation
                guard self.screenFrame.contains(p) else { return }
                let local = CGPoint(x: p.x - self.screenFrame.minX, y: self.screenFrame.maxY - p.y)
                self.model.addClick(at: local, right: event.type == .rightMouseDown)
            }
        }
        guard keys != .off else { return true }
        keyTap.onKeyDown = { [weak self] event in
            guard let stroke = KeystrokeFormatter.format(event) else { return }
            Task { @MainActor in self?.model.add(stroke, mode: keys) }
        }
        return keyTap.start()
    }

    func stopListening() {
        keyTap.stop()
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
    }
}

private struct InputOverlayView: View {
    @ObservedObject var model: InputOverlayModel
    let area: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(model.clicks) { click in
                ClickRipple(color: click.right ? .orange : .accentColor)
                    .position(click.point)
            }
            if model.keysVisible {
                Text(model.keys)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .glassEffect(.regular, in: .capsule)
                    .position(x: area.midX, y: area.maxY - 60)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.snappy(duration: 0.18), value: model.keys)
        .animation(.easeOut(duration: 0.2), value: model.keysVisible)
    }
}

private struct ClickRipple: View {
    let color: Color
    @State private var expanded = false

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.35))
            Circle().strokeBorder(color, lineWidth: 3)
        }
        .frame(width: 56, height: 56)
        .scaleEffect(expanded ? 1.1 : 0.35)
        .opacity(expanded ? 0 : 1)
        .onAppear { withAnimation(.easeOut(duration: 0.6)) { expanded = true } }
    }
}

// MARK: - Câmera

/// Bolha redonda com a câmera, por cima de tudo. Arraste para mover, role para mudar o tamanho.
/// Também entra na gravação.
@MainActor
final class CameraWindow: NSPanel {
    private let session: AVCaptureSession
    private var diameter: CGFloat = 200

    static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    init?(near cocoaRect: CGRect, deviceID: String? = nil) {
        let session = AVCaptureSession()
        guard let device = deviceID.flatMap(AVCaptureDevice.init(uniqueID:)) ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return nil }
        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)
        session.commitConfiguration()
        self.session = session

        let frame = CGRect(x: cocoaRect.maxX - 200 - 24, y: cocoaRect.minY + 24, width: 200, height: 200)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        worksWhenModal = true // dá para mover a câmera mesmo com um diálogo aberto
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = CameraView(frame: CGRect(origin: .zero, size: frame.size), window: self)
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.connection?.automaticallyAdjustsVideoMirroring = false
        preview.connection?.isVideoMirrored = true
        view.previewLayer = preview
        contentView = view

        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    func resize(by delta: CGFloat) {
        diameter = min(480, max(100, diameter * (1 + delta)))
        let c = frame.center
        setFrame(CGRect(x: c.x - diameter / 2, y: c.y - diameter / 2, width: diameter, height: diameter), display: true)
    }

    func shutdown() {
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
        orderOut(nil)
    }

    private final class CameraView: NSView {
        unowned let owner: CameraWindow
        var previewLayer: AVCaptureVideoPreviewLayer? {
            didSet {
                guard let previewLayer else { return }
                layer?.addSublayer(previewLayer)
                needsLayout = true
            }
        }

        init(frame: CGRect, window: CameraWindow) {
            owner = window
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.borderWidth = 3
            layer?.borderColor = NSColor.white.withAlphaComponent(0.85).cgColor
            autoresizingMask = [.width, .height]
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            layer?.cornerRadius = bounds.width / 2
            previewLayer?.frame = bounds
        }

        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { owner.performDrag(with: event) }

        override func scrollWheel(with event: NSEvent) {
            owner.resize(by: event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 200 : event.scrollingDeltaY / 20)
        }
    }
}
