import AppKit
import Carbon.HIToolbox

/// Pin an image above other windows. Drag to move, scroll to resize,
/// double-click or press Esc to close, and right-click for more options.
@MainActor
final class PinWindow: NSPanel {
    private static var open: [PinWindow] = []

    private let image: CGImage
    private let scale: CGFloat
    private let fileURL: URL?
    private let baseSize: CGSize
    private var zoom: CGFloat = 1

    private static var hiddenAll = false

    static func toggleAll() {
        guard !open.isEmpty else { HUD.show(String(localized: "No pinned images"), symbol: "pin.slash"); return }
        hiddenAll.toggle()
        for p in open { if hiddenAll { p.orderOut(nil) } else { p.orderFrontRegardless() } }
    }

    static func closeAll() { open.forEach { $0.closePin() } }

    static var hasLocked: Bool { open.contains { $0.locked } }
    static func unlockAll() { open.forEach { $0.setLocked(false) } }

    /// Locked images ignore clicks and fade when the pointer hovers over them.
    private(set) var locked = false
    private var hoverMonitor: Any?
    private var savedAlpha: CGFloat = 1

    func setLocked(_ on: Bool) {
        locked = on
        ignoresMouseEvents = on
        if on {
            savedAlpha = alphaValue
            hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                guard let self else { return }
                let inside = self.frame.contains(NSEvent.mouseLocation)
                let target: CGFloat = inside ? 0.08 : self.savedAlpha
                if abs(self.alphaValue - target) > 0.01 {
                    NSAnimationContext.runAnimationGroup { $0.duration = 0.15; self.animator().alphaValue = target }
                }
            }
            HUD.show(String(localized: "Image locked. Unlock it from the Printou menu."), symbol: "lock.fill")
        } else {
            if let hoverMonitor { NSEvent.removeMonitor(hoverMonitor) }
            hoverMonitor = nil
            alphaValue = savedAlpha
        }
    }

    @objc func lockFromMenu() { setLocked(true) }

    static func show(image: CGImage, scale: CGFloat, fileURL: URL?) {
        hiddenAll = false
        let pin = PinWindow(image: image, scale: scale, fileURL: fileURL)
        open.append(pin)
        pin.orderFrontRegardless()
        pin.makeKey()
    }

    private init(image: CGImage, scale: CGFloat, fileURL: URL?) {
        self.image = image
        self.scale = scale
        self.fileURL = fileURL
        var size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let visible = NSScreen.withMouse().visibleFrame
        let fit = min(1, visible.width * 0.6 / size.width, visible.height * 0.6 / size.height)
        size = CGSize(width: size.width * fit, height: size.height * fit)
        baseSize = size
        let origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        super.init(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = Settings.shared.pinShadow
        level = .floating
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = PinView(pin: self, image: image)
    }

    override var canBecomeKey: Bool { true }

    func closePin() {
        if locked { setLocked(false) }
        orderOut(nil)
        Self.open.removeAll { $0 === self }
    }

    func zoom(by delta: CGFloat) {
        zoom = min(4, max(0.15, zoom * (1 + delta)))
        let size = CGSize(width: baseSize.width * zoom, height: baseSize.height * zoom)
        let c = frame.center
        setFrame(CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height), display: true)
    }

    override func keyDown(with event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape { closePin() } else { super.keyDown(with: event) }
    }

    @objc func copyImage() { Output.copyToPasteboard(image, scale: scale); HUD.show(String(localized: "Copied")) }

    @objc func saveImage() {
        do {
            let url = try Output.write(image, scale: scale, toUserFolder: true)
            History.add(url)
            HUD.show(String(format: String(localized: "Saved to %@"), url.deletingLastPathComponent().lastPathComponent))
        } catch { HUD.error(error.localizedDescription) }
    }

    @objc func annotate() {
        let url = fileURL ?? (try? Output.write(image, scale: scale, toUserFolder: false))
        guard let url else { return }
        let item = CaptureItem(kind: .image, image: image, fileURL: url, scale: scale, isInUserFolder: fileURL != nil)
        EditorWindowController.open(item: item)
        closePin()
    }

    @objc func setOpacity(_ sender: NSMenuItem) { alphaValue = CGFloat(sender.tag) / 100 }
    @objc func resetSize() { zoom = 1; zoom(by: 0) }
    @objc func closeFromMenu() { closePin() }

    final class PinView: NSView {
        private unowned let pin: PinWindow
        private let image: CGImage
        private var hovering = false

        init(pin: PinWindow, image: CGImage) {
            self.pin = pin
            self.image = image
            super.init(frame: .zero)
            wantsLayer = true
            let s = Settings.shared
            layer?.cornerRadius = s.pinRounded ? 8 : 0
            layer?.masksToBounds = true
            layer?.contents = image
            layer?.contentsGravity = .resizeAspect
            layer?.borderWidth = s.pinBorder ? 1 : 0
            layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        }

        required init?(coder: NSCoder) { fatalError() }

        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { pin.closePin(); return }
            pin.makeKey()
            pin.performDrag(with: event)
        }

        override func scrollWheel(with event: NSEvent) {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 200 : event.scrollingDeltaY / 20
            pin.zoom(by: delta)
        }

        override func magnify(with event: NSEvent) { pin.zoom(by: event.magnification) }

        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            menu.addItem(withTitle: String(localized: "Copy"), action: #selector(PinWindow.copyImage), keyEquivalent: "").target = pin
            menu.addItem(withTitle: String(localized: "Save"), action: #selector(PinWindow.saveImage), keyEquivalent: "").target = pin
            menu.addItem(withTitle: String(localized: "Annotate"), action: #selector(PinWindow.annotate), keyEquivalent: "").target = pin
            menu.addItem(.separator())
            let opacity = NSMenuItem(title: String(localized: "Opacity"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for v in [100, 75, 50, 25] {
                let item = NSMenuItem(title: "\(v)%", action: #selector(PinWindow.setOpacity(_:)), keyEquivalent: "")
                item.tag = v
                item.target = pin
                item.state = Int((pin.alphaValue * 100).rounded()) == v ? .on : .off
                sub.addItem(item)
            }
            opacity.submenu = sub
            menu.addItem(opacity)
            menu.addItem(withTitle: String(localized: "Original Size"), action: #selector(PinWindow.resetSize), keyEquivalent: "").target = pin
            menu.addItem(withTitle: String(localized: "Lock (click through)"), action: #selector(PinWindow.lockFromMenu), keyEquivalent: "").target = pin
            menu.addItem(.separator())
            menu.addItem(withTitle: String(localized: "Close"), action: #selector(PinWindow.closeFromMenu), keyEquivalent: "").target = pin
            return menu
        }
    }
}
