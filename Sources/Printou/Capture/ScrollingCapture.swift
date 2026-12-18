import AppKit
import ScreenCaptureKit
import SwiftUI

/// Capture successive frames as the user or Printou scrolls the selected area
/// and stitch them together.
@MainActor
final class ScrollingCaptureSession {
    final class Model: ObservableObject {
        @Published var heightPoints = 0
        @Published var status = String(localized: "Scroll slowly down or sideways")
        @Published var autoScrolling = false
        @Published var horizontal = false
        @Published var preview: CGImage?
    }

    /// Live preview bounding box in points.
    private static let previewBox = CGSize(width: 220, height: 420)

    private static var current: ScrollingCaptureSession?

    private let screen: NSScreen
    private let rect: CGRect // points from the display's top left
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
        // Dim and lock the rest of the screen so only the selected area scrolls.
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
        timer = Timer.repeating(every: 0.2) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard !busy, !model.autoScrolling else { return }
        Task { await captureOnce() }
    }

    /// Capture the area and try to append it to the composite.
    @discardableResult
    private func captureOnce() async -> ScrollStitcher.AddResult? {
        guard !busy, active else { return nil }
        busy = true
        defer { busy = false }
        let image: CGImage
        do {
            if source == nil {
                // The selection inventory predates the controls. The dimming strips lie outside the crop.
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
        case .lost: model.status = String(localized: "Lost alignment. Scroll more slowly.")
        case .appended, .first:
            model.status = model.autoScrolling ? String(localized: "Scrolling automatically…") : String(localized: "Scroll slowly down or sideways")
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

    // MARK: Live preview

    /// Place the preview to the right of the area or to the left if needed.
    private func makePreviewPanel(near cocoa: CGRect) -> NSPanel {
        let visible = screen.visibleFrame
        let box = CGSize(width: Self.previewBox.width, height: min(max(cocoa.height, 200), max(200, visible.height - 160)))
        let hosting = NSHostingView(rootView: PreviewView(model: model, box: box).padding(10))
        let size = hosting.fittingSize
        var x = cocoa.maxX + 18
        if x + size.width > visible.maxX - 8 {
            x = cocoa.minX - 18 - size.width
            if x < visible.minX + 8 { x = visible.maxX - size.width - 8 } // neither side fits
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

    /// Render off the main thread. Repeat if another frame arrived during rendering.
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

    // MARK: Automatic scrolling

    private func startAutoScroll() {
        guard !model.autoScrolling else { return }
        // Posting scroll events requires Accessibility permission.
        guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
            model.status = String(localized: "Allow Printou in Accessibility to scroll automatically")
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            return
        }
        model.autoScrolling = true
        model.status = String(localized: "Scrolling automatically…")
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

    // MARK: Completion

    func finish() {
        stop()
        guard let image = stitcher.render() else { HUD.error(String(localized: "Nothing was captured.")); return }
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
                Text(String(localized: "Preview")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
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
                            Text(String(format: model.horizontal ? String(localized: "%lld pt wide") : String(localized: "%lld pt high"), model.heightPoints)).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        .frame(width: 230, alignment: .leading)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)

                    if !model.autoScrolling {
                        Button(String(localized: "Auto-scroll"), systemImage: "arrow.down.circle", action: auto).glassButton()
                            .help(String(localized: "Scroll to the end of the page automatically (requires Accessibility)"))
                    }
                    Button(String(localized: "Cancel"), action: cancel).glassButton()
                    Button(String(localized: "Done"), action: done).glassButton(prominent: true)
                }
                .controlSize(.large)
            }
        }
    }
}
