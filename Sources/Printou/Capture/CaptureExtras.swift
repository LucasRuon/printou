import AppKit
import ScreenCaptureKit
import SwiftUI

// MARK: - Window and editor backgrounds

enum Backgrounds {
    static func colors(_ style: WindowBackground) -> [CGColor] {
        switch style {
        case .sunset: [CGColor(red: 0.99, green: 0.55, blue: 0.35, alpha: 1), CGColor(red: 0.85, green: 0.25, blue: 0.55, alpha: 1)]
        case .ocean: [CGColor(red: 0.25, green: 0.75, blue: 0.95, alpha: 1), CGColor(red: 0.2, green: 0.3, blue: 0.85, alpha: 1)]
        case .forest: [CGColor(red: 0.55, green: 0.85, blue: 0.5, alpha: 1), CGColor(red: 0.1, green: 0.5, blue: 0.45, alpha: 1)]
        case .graphite: [CGColor(gray: 0.35, alpha: 1), CGColor(gray: 0.12, alpha: 1)]
        case .transparent, .desktop, .custom: [CGColor(gray: 0.5, alpha: 1), CGColor(gray: 0.3, alpha: 1)]
        }
    }

    /// Fill `rect` in a context with a top-left origin.
    @MainActor
    static func fill(_ style: WindowBackground, rect: CGRect, in ctx: CGContext, screen: NSScreen?) {
        let picture: CGImage? = switch style {
        case .desktop: DesktopIcons.wallpaperImage(for: screen ?? NSScreen.withMouse())
        case .custom: customImage()
        default: nil
        }
        if let wallpaper = picture {
            // Aspect fill, cropping the excess.
            let s = max(rect.width / CGFloat(wallpaper.width), rect.height / CGFloat(wallpaper.height))
            let size = CGSize(width: CGFloat(wallpaper.width) * s, height: CGFloat(wallpaper.height) * s)
            ctx.saveGState()
            ctx.clip(to: rect)
            drawImageTopLeft(wallpaper, in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                                                   width: size.width, height: size.height), ctx: ctx)
            ctx.restoreGState()
            return
        }
        let c = colors(style == .desktop || style == .custom ? .ocean : style)
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: c as CFArray, locations: [0, 1]) else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.drawLinearGradient(gradient, start: rect.origin, end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
        ctx.restoreGState()
    }
}

extension Backgrounds {
    /// Image selected in Settings › Wallpaper.
    static func customImage() -> CGImage? {
        let path = Settings.shared.customWallpaperPath
        guard !path.isEmpty, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}

enum WindowBackdrop {
    /// Place the captured window on the user's chosen background with padding.
    @MainActor
    static func compose(_ image: CGImage, scale: CGFloat, screen: NSScreen?) -> CGImage? {
        let s = Settings.shared
        guard s.windowBackground != .transparent else { return nil }
        let pad = Int(CGFloat(s.windowPadding) * scale)
        let w = image.width + 2 * pad, h = image.height + 2 * pad
        guard let ctx = makeTopLeftContext(width: w, height: h) else { return nil }
        Backgrounds.fill(s.windowBackground, rect: CGRect(x: 0, y: 0, width: w, height: h), in: ctx, screen: screen)
        drawImageTopLeft(image, in: CGRect(x: pad, y: pad, width: image.width, height: image.height), ctx: ctx)
        return ctx.makeImage()
    }
}

// MARK: - Hide desktop icons

/// Cover desktop icons with a window showing the wallpaper.
@MainActor
enum DesktopIcons {
    private static var windows: [NSWindow] = []
    private static var persistent = false

    static func toggle() {
        if persistent {
            persistent = false
            remove()
            HUD.show(String(localized: "Desktop icons visible"), symbol: "eye")
        } else {
            persistent = true
            if windows.isEmpty { cover() }
            HUD.show(String(localized: "Desktop icons hidden"), symbol: "eye.slash")
        }
    }

    /// Hide before capture if requested. Return true only when newly hidden.
    static func hideForCapture() async -> Bool {
        guard Settings.shared.hideDesktopIcons, windows.isEmpty else { return false }
        cover()
        try? await Task.sleep(for: .milliseconds(150))
        return true
    }

    static func restoreAfterCapture() {
        guard !persistent else { return }
        remove()
    }

    private static func cover() {
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.setFrame(screen.frame, display: false)
            w.level = level
            w.ignoresMouseEvents = true
            w.isReleasedWhenClosed = false
            w.hasShadow = false
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            let view = NSView()
            view.wantsLayer = true
            let custom = Settings.shared.windowBackground == .custom ? Backgrounds.customImage() : nil
            if let img = custom ?? wallpaperImage(for: screen) {
                view.layer?.contents = img
                view.layer?.contentsGravity = .resizeAspectFill
            } else {
                let color = NSWorkspace.shared.desktopImageOptions(for: screen)?[.fillColor] as? NSColor
                view.layer?.backgroundColor = (color ?? .darkGray).cgColor
            }
            w.contentView = view
            w.orderFrontRegardless()
            windows.append(w)
        }
        // Recordings only include explicitly selected Printou windows.
        ScreenCapture.includedWindowIDs = Set(windows.map { CGWindowID($0.windowNumber) })
    }

    private static func remove() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        ScreenCapture.includedWindowIDs = []
    }

    static func wallpaperImage(for screen: NSScreen) -> CGImage? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}

// MARK: - All-in-One

/// After area selection, show a glass bar with the available actions.
@MainActor
enum AllInOneBar {
    private static var panel: NSPanel?
    private static var backdrop: ChoiceBackdropWindow?
    private static var keyMonitor: Any?

    /// `frozen` supplies the snapshot to dim around the selection while choosing.
    static func show(screen: NSScreen, rect: CGRect, image: CGImage, scale: CGFloat, content: SCShareableContent?, frozen: CGImage?) {
        close()
        let cocoa = screen.cocoaRect(fromTopLeft: rect)
        let backdrop = ChoiceBackdropWindow(screen: screen, selection: rect, frozen: frozen, onCancel: { close() })
        self.backdrop = backdrop
        NSApp.activate(ignoringOtherApps: true)
        backdrop.makeKeyAndOrderFront(nil)
        // Handle Esc even if another Printou window has focus.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { close(); return nil }
            return event
        }
        let c = CaptureCoordinator.shared
        let run: (@escaping () -> Void) -> () -> Void = { action in { close(); action() } }
        let actions: [(String, String, () -> Void)] = [
            (String(localized: "Capture"), "camera", run { c.deliver(image, scale: scale) }),
            (String(localized: "Copy"), "doc.on.doc", run { c.deliver(image, scale: scale, after: AfterCapture(copy: true)) }),
            (String(localized: "Save"), "square.and.arrow.down", run { c.deliver(image, scale: scale, after: AfterCapture(save: true)) }),
            (String(localized: "Annotate"), "pencil.tip.crop.circle", run { c.deliver(image, scale: scale, after: AfterCapture(annotate: true)) }),
            (String(localized: "Pin"), "pin", run { c.deliver(image, scale: scale, after: AfterCapture(pin: true)) }),
            (String(localized: "Text"), "text.viewfinder", run { Task { await TextRecognizer.recognizeAndCopy(image, keepLineBreaks: Settings.shared.ocrKeepLineBreaks) } }),
            (String(localized: "Record"), "record.circle", run { Task { if let content { await RecordingController.shared.start(screen: screen, rect: rect, content: content) } } }),
            (String(localized: "GIF"), "photo.stack", run { Task { if let content { await RecordingController.shared.start(screen: screen, rect: rect, content: content, asGIF: true) } } }),
            (String(localized: "Scroll"), "arrow.up.and.down.text.horizontal", run { if content != nil { ScrollingCaptureSession(screen: screen, rect: rect).start() } }),
        ]
        let panel = makeControlPanel(Bar(actions: actions, cancel: { close() }), near: cocoa, on: screen, onEscape: { close() })
        panel.level = NSWindow.Level(rawValue: backdrop.level.rawValue + 1)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    static func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel?.orderOut(nil)
        backdrop?.orderOut(nil)
        panel = nil
        backdrop = nil
    }

    /// Overlay the frozen screen and dim everything outside the selection.
    /// Esc or a click outside the selection cancels.
    private final class ChoiceBackdropWindow: NSWindow {
        private let onCancel: () -> Void

        init(screen: NSScreen, selection: CGRect, frozen: CGImage?, onCancel: @escaping () -> Void) {
            self.onCancel = onCancel
            super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            setFrame(screen.frame, display: false)
            level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            isOpaque = frozen != nil
            backgroundColor = frozen != nil ? .black : .clear
            hasShadow = false
            isReleasedWhenClosed = false
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let container = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
            container.wantsLayer = true
            if let frozen {
                container.layer?.contents = frozen
                container.layer?.contentsGravity = .resize
            }
            let view = BackdropView(selection: selection, onCancel: onCancel)
            view.frame = container.bounds
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
            contentView = container
            makeFirstResponder(view)
        }

        override var canBecomeKey: Bool { true }
        override var worksWhenModal: Bool { true } // capture works even with a dialog open
        override func cancelOperation(_ sender: Any?) { onCancel() }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { onCancel() } else { super.keyDown(with: event) }
        }
    }

    private final class BackdropView: NSView {
        let selection: CGRect
        let onCancel: () -> Void

        init(selection: CGRect, onCancel: @escaping () -> Void) {
            self.selection = selection
            self.onCancel = onCancel
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(selection)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.42).cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(selection.insetBy(dx: -0.5, dy: -0.5))
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { onCancel() } else { super.keyDown(with: event) }
        }

        override func mouseDown(with event: NSEvent) {
            let p = convert(event.locationInWindow, from: nil)
            if !selection.contains(p) { onCancel() }
        }
    }

    private struct Bar: View {
        let actions: [(String, String, () -> Void)]
        let cancel: () -> Void

        var body: some View {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(actions.indices, id: \.self) { i in
                        let a = actions[i]
                        Button(action: a.2) {
                            VStack(spacing: 4) {
                                Image(systemName: a.1).font(.system(size: 17))
                                Text(a.0).font(.system(size: 10, weight: .medium))
                            }
                            .frame(width: 58, height: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Divider().frame(height: 34)
                    Button(action: cancel) { Image(systemName: "xmark").frame(width: 34, height: 50) }
                        .buttonStyle(.plain)
                        .help(String(localized: "Cancel (Esc)"))
                }
                .padding(.horizontal, 10).padding(.vertical, 4)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
            }
        }
    }
}
