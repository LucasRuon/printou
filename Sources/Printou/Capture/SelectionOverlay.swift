import AppKit
import Carbon.HIToolbox
import SwiftUI

enum SelectionPurpose: Equatable {
    case screenshot, text(lineBreaks: Bool?), record, scrolling, allInOne

    var allowsWindowMode: Bool { self == .screenshot }

    var hint: String {
        switch self {
        case .screenshot: String(localized: "Drag to select (hold Space to move, ⌥ from center, ⇧ for square) · Space: window · ↩: full screen · Esc: cancel")
        case .text: String(localized: "Drag over the text to copy · Esc: cancel")
        case .record: String(localized: "Drag to select a recording area · Click or ↩: full screen · Esc: cancel")
        case .scrolling: String(localized: "Drag to select a scrolling area · Esc: cancel")
        case .allInOne: String(localized: "Drag to select an area and choose an action · ↩: use selection · Esc: cancel")
        }
    }
}

enum SelectionResult {
    /// Rect in points from the top left of the display.
    case area(ScreenSnapshot, CGRect)
    case window(WindowInfo, ScreenSnapshot, transparent: Bool)
    case fullscreen(ScreenSnapshot)
}

/// Freeze every display while the user selects an area or window.
@MainActor
final class SelectionSession {
    let snapshots: [ScreenSnapshot]
    let windows: [WindowInfo]
    let purpose: SelectionPurpose
    let freeze: Bool
    /// Remembered area in points from the display's top left.
    let initialSelection: (displayID: CGDirectDisplayID, rect: CGRect)?
    /// In full-screen mode highlight the display under the pointer.
    let pickScreen: Bool
    var windowMode: Bool { didSet { redraw() } }
    private(set) var hoveredWindow: WindowInfo?
    /// Highlighted display in full-screen mode.
    private(set) var pickedDisplayID: CGDirectDisplayID?

    private var overlayWindows: [NSWindow] = []
    private var views: [SelectionView] = []
    private var continuation: CheckedContinuation<SelectionResult?, Never>?
    /// Log selector readiness once it appears on every display.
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

    /// Warm up ScreenCaptureKit and build the hint once on launch.
    /// A one-point capture on each display absorbs the initial ~100 ms overhead before the first shortcut.
    @discardableResult
    static func warmUp() -> Task<Void, Never>? {
        guard CGPreflightScreenCaptureAccess() else { return nil } // avoid prompting for permission during warm-up
        _ = PassthroughHostingView(rootView: SelectionHint(text: SelectionPurpose.screenshot.hint)).fittingSize
        nonisolated(unsafe) let screens = NSScreen.screens // only the display number is needed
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
        pickScreen ? String(localized: "Hover over a display · Click or ↩: capture · Esc: cancel") : purpose.hint
    }

    func run() async -> SelectionResult? {
        await withCheckedContinuation { c in
            continuation = c
            present()
        }
    }

    private func present() {
        NSCursor.crosshair.set() // before the first frame even if another app is active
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
            marks.end("window")
            let hint = PassthroughHostingView(rootView: SelectionHint(text: hintText))
            hint.sizingOptions = [.intrinsicContentSize]
            hint.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(hint)
            NSLayoutConstraint.activate([
                hint.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                hint.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -36),
            ])
            window.contentView = container
            marks.end("hint")

            overlayWindows.append(window)
            views.append(view)
            window.display() // draw immediately so an early click cannot fall through
            marks.end("draw")
            window.orderFrontRegardless()
            marks.end("front")
        }
        let built = ProcessInfo.processInfo.systemUptime
        // When activation follows without a click, AppKit restores the cursor from the selector's cursor rects.
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyCrosshair()
                if !(NSApp.keyWindow is OverlayWindow) { self?.takeFocus() }
            }
        }
        // A click before registration can activate the app underneath.
        // Reclaim input while the selector covers the screen.
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeFocus() }
        }
        marks.begin()
        takeFocus()
        retryFocus()
        marks.end("focus")
        updateHover(globalCG: globalMouseCG())
        updateScreenHover()
        applyCrosshair()
        marks.end("cursor")
        CATransaction.flush() // present now instead of waiting for the end of the run loop
        marks.end("flush")
        if let timing {
            CaptureLog.selectorReady(ms: CaptureLog.ms(since: timing.start), photos: timing.photosMs, screens: overlayWindows.count)
            CaptureLog.selectorStages(timing, built: built, shown: ProcessInfo.processInfo.systemUptime)
            CaptureLog.selectorDetail(marks.summary)
        }
    }

    /// UI tests can skip the next activation request to simulate a macOS refusal.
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

    /// If macOS declines activation, the selector receives no keyboard events and Esc cannot close it.
    /// Retry up to five times at 100 ms intervals.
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

    /// Highlight the display under the pointer in full-screen mode.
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
            // A modal dialog can keep the closed window alive and receiving mouse movement.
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
    override var worksWhenModal: Bool { true } // capture works even with a dialog open
}

final class SelectionView: NSView {
    private let snap: ScreenSnapshot
    private let session: SelectionSession // finish breaks the reference cycle with the session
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

    /// UI tests verify that pointer movement requests no redraws.
    private(set) var redrawRequests = 0
    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            if newValue { redrawRequests += 1 } // count requests even without a window, when needsDisplay always reads false
            super.needsDisplay = newValue
        }
    }

    /// Use a uniform layer color until something needs highlighting. This avoids rendering and uploading
    /// a screen-sized bitmap on the critical first frame. Once an area, window or display is highlighted,
    /// draw the whole overlay in draw(_:).
    override var wantsUpdateLayer: Bool {
        !session.pickScreen && !session.windowMode && !(selection.map { $0.width > 0 && $0.height > 0 } ?? false)
    }

    override func updateLayer() {
        layer?.contents = nil
        layer?.backgroundColor = NSColor.black.withAlphaComponent(session.freeze ? 0.08 : 0.2).cgColor
    }

    override func viewWillDraw() {
        super.viewWillDraw()
        if !wantsUpdateLayer { layer?.backgroundColor = .clear } // draw handles dimming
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

    // MARK: Events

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
        // Hold Space to move the whole selection.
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
            // Option anchors the center at the initial point.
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
            if dragStart != nil { spaceHeld = true; return } // Space moves the selection during a drag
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

    // MARK: Drawing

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
                drawLabel(String(format: String(localized: "Full Screen — %@"), snap.screen.localizedName), at: CGPoint(x: bounds.midX, y: bounds.midY), centered: true)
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

    /// Selection size in pixels (width × height), or nil without a selection.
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

/// Glass hint along the bottom of the frozen screen.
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
