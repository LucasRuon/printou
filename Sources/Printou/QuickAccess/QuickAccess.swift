import AppKit
import Quartz
import SwiftUI
import UniformTypeIdentifiers

/// Floating thumbnails in the corner after each capture.
@MainActor
final class QuickAccess {
    static let shared = QuickAccess()

    private var cards: [Card] = []
    private var hidden = false
    private let margin: CGFloat = 20
    private let spacing: CGFloat = 12

    func show(_ item: CaptureItem) {
        if hidden { toggleVisibility() }
        if let existing = cards.first(where: { $0.item.id == item.id }) {
            existing.panel.orderFrontRegardless()
            return
        }
        let card = Card(item: item, owner: self)
        cards.insert(card, at: 0)
        layout(newCard: card)
    }

    func close(_ card: Card) {
        card.timer?.invalidate()
        cards.removeAll { $0 === card }
        let panel = card.panel
        let dx: CGFloat = Settings.shared.qaPosition == .left ? -40 : 40
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 0
            panel.animator().setFrame(panel.frame.offsetBy(dx: dx, dy: 0), display: true)
        }, completionHandler: { panel.orderOut(nil) })
        layout(newCard: nil)
    }

    func closeAll() { cards.forEach(close) }

    func saveAll() {
        let unsaved = cards.filter { !$0.item.isInUserFolder }
        unsaved.forEach { $0.saveToFolder(silent: true) }
        HUD.show(unsaved.isEmpty ? String(localized: "Everything was already saved") : String(format: String(localized: "Saved %@ capture(s)"), String(unsaved.count)))
    }

    func toggleVisibility() {
        hidden.toggle()
        for card in cards {
            if hidden { card.panel.orderOut(nil) } else { card.panel.orderFrontRegardless() }
        }
    }

    private func layout(newCard: Card?) {
        let s = Settings.shared
        let screen = (s.qaFollowActiveScreen ? NSScreen.withMouse() : (NSScreen.screens.first ?? NSScreen.withMouse())).visibleFrame
        let left = s.qaPosition == .left
        var y = screen.minY + margin
        var overflow: [Card] = []
        for card in cards {
            let size = card.size
            let x = left ? screen.minX + margin : screen.maxX - margin - size.width
            let target = CGRect(x: x, y: y, width: size.width, height: size.height)
            y += size.height + spacing
            if target.maxY > screen.maxY { overflow.append(card); continue }
            if card === newCard {
                card.panel.setFrame(target.offsetBy(dx: left ? -size.width - margin : size.width + margin, dy: 0), display: false)
                card.panel.alphaValue = 1
                if !hidden { card.panel.orderFrontRegardless() }
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                card.panel.animator().setFrame(target, display: true)
            }
        }
        overflow.forEach(close)
    }

    // MARK: Card

    @MainActor
    final class Card {
        let item: CaptureItem
        let panel: NSPanel
        let size: CGSize
        var timer: Timer?
        private var hovering = false
        private weak var owner: QuickAccess?

        init(item: CaptureItem, owner: QuickAccess) {
            self.item = item
            self.owner = owner
            let img = item.image
            let aspect = img.map { CGFloat($0.width) / CGFloat(max(1, $0.height)) } ?? 1.6
            let factor = CGFloat(min(1.6, max(0.6, Settings.shared.qaSize)))
            let maxW: CGFloat = 240 * factor, maxH: CGFloat = 170 * factor
            let image: CGSize = aspect > maxW / maxH
                ? CGSize(width: maxW, height: max(70, maxW / aspect))
                : CGSize(width: max(130, maxH * aspect), height: maxH)
            size = CGSize(width: image.width + 12, height: image.height + 12) // glass frame
            panel = KeyablePanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false // glass already has a shadow
            panel.level = .floating
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = FirstMouseHostingView(rootView: CardView(item: item, size: size, card: self))
            restartTimer()
        }

        func setHovering(_ h: Bool) {
            hovering = h
            restartTimer()
        }

        private func restartTimer() {
            timer?.invalidate()
            let s = Settings.shared
            guard s.qaAutoClose, !hovering else { return }
            timer = Timer.scheduledTimer(withTimeInterval: max(2, s.qaAutoCloseInterval), repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if Settings.shared.qaAutoCloseAction == .saveAndClose, !self.item.isInUserFolder {
                        self.saveToFolder(silent: true)
                    }
                    self.close()
                }
            }
        }

        // Actions
        func close() { owner?.close(self) }

        func copy() {
            if item.kind != .image {
                Output.copyFileToPasteboard(item.fileURL)
            } else if let img = item.image {
                Output.copyToPasteboard(img, scale: item.scale, fileURL: item.fileURL)
            }
            HUD.show(String(localized: "Copied"))
            close()
        }

        func save() {
            if item.isInUserFolder {
                NSWorkspace.shared.activateFileViewerSelecting([item.fileURL])
                return
            }
            // Option reverses the configured behavior.
            let ask = Settings.shared.qaSaveAsks != NSEvent.modifierFlags.contains(.option)
            if ask { saveAs() } else { saveToFolder(silent: false) }
        }

        func saveToFolder(silent: Bool) {
            guard !item.isInUserFolder else { return }
            do {
                item.fileURL = try Output.moveToUserFolder(item.fileURL)
                item.isInUserFolder = true
                History.add(item.fileURL)
                if !silent { HUD.show(String(format: String(localized: "Saved to %@"), Settings.shared.saveFolder.lastPathComponent)) }
            } catch {
                HUD.error(String(format: String(localized: "Couldn’t save: %@"), error.localizedDescription))
            }
        }

        fileprivate func saveAs() {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = item.fileURL.lastPathComponent
            panel.directoryURL = Settings.shared.saveFolder
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let dest = panel.url else { return }
            do {
                if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
                try FileManager.default.moveItem(at: item.fileURL, to: dest)
                item.fileURL = dest
                item.isInUserFolder = true
                History.add(dest)
                HUD.show(String(localized: "Saved"))
            } catch {
                HUD.error(String(format: String(localized: "Couldn’t save: %@"), error.localizedDescription))
            }
        }

        func annotate() {
            switch item.kind {
            case .video: VideoEditorWindowController.open(item: item)
            case .image: EditorWindowController.open(item: item)
            case .gif: NSWorkspace.shared.open(item.fileURL)
            }
            close()
        }

        func pin() {
            guard let img = item.image, item.kind == .image else { return }
            PinWindow.show(image: img, scale: item.scale, fileURL: item.fileURL)
            close()
        }

        func openFile() { NSWorkspace.shared.open(item.fileURL) }

        func reveal() { NSWorkspace.shared.activateFileViewerSelecting([item.fileURL]) }

        func trash() {
            try? FileManager.default.trashItem(at: item.fileURL, resultingItemURL: nil)
            close()
        }

        func saveAsFromMenu() { saveAs() }

        func exportGIF() {
            let source = item.fileURL
            HUD.show(String(localized: "Creating GIF…"), symbol: "hourglass")
            Task {
                do {
                    let dest = source.deletingPathExtension().appendingPathExtension("gif")
                    let s = Settings.shared
                    try await GIFExporter.export(video: source, to: dest, fps: Double(s.gifFPS), maxWidth: CGFloat(s.gifWidth))
                    HUD.show(String(localized: "GIF saved"))
                    NSWorkspace.shared.activateFileViewerSelecting([dest])
                } catch {
                    HUD.error(String(format: String(localized: "Couldn’t create GIF: %@"), error.localizedDescription))
                }
            }
        }

        /// Close after dragging if enabled. Hold Option to keep the thumbnail.
        func dragEnded(copied: Bool) {
            guard copied, Settings.shared.qaCloseAfterDrag, !NSEvent.modifierFlags.contains(.option) else { return }
            close()
        }
    }

    struct CardView: View {
        @ObservedObject var item: CaptureItem
        let size: CGSize
        let card: Card
        @State private var hovering = false

        private var imageSize: CGSize { CGSize(width: size.width - 12, height: size.height - 12) }

        var body: some View {
            ZStack {
                DragThumbnail(item: item, card: card)
                if hovering {
                    Color.black.opacity(0.35).allowsHitTesting(false)
                    GlassEffectContainer(spacing: 8) {
                        VStack(spacing: 8) {
                            Button(item.kind == .video ? String(localized: "Copy File") : String(localized: "Copy")) { card.copy() }
                                .glassButton()
                            Button(item.isInUserFolder ? String(localized: "Show in Finder") : String(localized: "Save")) { card.save() }
                                .glassButton()
                        }
                    }
                    VStack {
                        HStack {
                            CircleIcon(symbol: "xmark", help: String(localized: "Close")) { card.close() }
                            Spacer()
                            switch item.kind {
                            case .image: CircleIcon(symbol: "pin.fill", help: String(localized: "Pin to Screen")) { card.pin() }
                            case .video: CircleIcon(symbol: "photo.stack", help: String(localized: "Export GIF")) { card.exportGIF() }
                            case .gif: EmptyView()
                            }
                        }
                        Spacer()
                        HStack {
                            Spacer()
                            CircleIcon(symbol: item.kind == .video ? "timeline.selection" : (item.kind == .gif ? "eye" : "pencil"),
                                       help: item.kind == .video ? String(localized: "Edit Video") : (item.kind == .gif ? String(localized: "Open") : String(localized: "Annotate"))) { card.annotate() }
                        }
                    }
                    .padding(8)
                } else if item.kind != .image {
                    Image(systemName: item.kind == .gif ? "photo.stack" : "play.fill")
                        .font(.system(size: 20))
                        .frame(width: 48, height: 48)
                        .glassEffect(.regular, in: .circle)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: imageSize.width, height: imageSize.height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .padding(6)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .onHover { h in
                withAnimation(.easeOut(duration: 0.15)) { hovering = h }
                card.setHovering(h)
            }
        }
    }

    struct CircleIcon: View {
        let symbol: String
        let help: String
        let action: () -> Void
        var body: some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .help(help)
        }
    }
}

/// Drag the file into other apps or double-click to open the editor.
private struct DragThumbnail: NSViewRepresentable {
    @ObservedObject var item: CaptureItem
    let card: QuickAccess.Card

    func makeNSView(context: Context) -> DragView { DragView(card: card) }

    func updateNSView(_ view: DragView, context: Context) {
        view.layer?.contents = item.image
        view.fileURL = item.fileURL
    }

    final class DragView: NSView, NSDraggingSource, QLPreviewPanelDataSource {
        let card: QuickAccess.Card
        var fileURL: URL?
        private var downEvent: NSEvent?

        override var acceptsFirstResponder: Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }

        // Hovering gives the thumbnail keyboard focus for Quick Look with Space.
        override func mouseEntered(with event: NSEvent) {
            window?.makeKey()
            window?.makeFirstResponder(self)
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 49 { toggleQuickLook() } else { super.keyDown(with: event) }
        }

        private func toggleQuickLook() {
            guard let panel = QLPreviewPanel.shared() else { return }
            if QLPreviewPanel.sharedPreviewPanelExists(), panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }
        }

        override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
        override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self; panel.reloadData() }
        override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil }
        func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { fileURL == nil ? 0 : 1 }
        func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { fileURL as NSURL? }

        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            func add(_ title: String, _ action: @escaping () -> Void) {
                menu.addItem(ClosureMenuItem(title: title, symbol: nil, handler: action))
            }
            MainActor.assumeIsolated {
                let c = card
                add(String(localized: "Quick Look (Space)")) { [weak self] in self?.toggleQuickLook() }
                add(c.item.kind == .video ? String(localized: "Edit Video") : (c.item.kind == .gif ? String(localized: "Open") : String(localized: "Annotate"))) { c.annotate() }
                if c.item.kind == .image { add(String(localized: "Pin to Screen")) { c.pin() } }
                add(String(localized: "Copy")) { c.copy() }
                menu.addItem(.separator())
                add(String(localized: "Save")) { c.save() }
                add(String(localized: "Save As…")) { c.saveAsFromMenu() }
                add(String(localized: "Show in Finder")) { c.reveal() }
                menu.addItem(.separator())
                add(String(localized: "Move to Trash")) { c.trash() }
                add(String(localized: "Close")) { c.close() }
            }
            return menu
        }

        init(card: QuickAccess.Card) {
            self.card = card
            super.init(frame: .zero)
            wantsLayer = true
            layer?.contentsGravity = .resizeAspectFill
            layer?.masksToBounds = true
        }

        required init?(coder: NSCoder) { fatalError() }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) {
            downEvent = event
            if event.clickCount == 2 { MainActor.assumeIsolated { card.annotate() } }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let down = downEvent, let fileURL else { return }
            let d = hypot(event.locationInWindow.x - down.locationInWindow.x, event.locationInWindow.y - down.locationInWindow.y)
            guard d > 3 else { return }
            downEvent = nil
            let item = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
            let preview = NSImage(size: bounds.size)
            if let cg = layer?.contents as! CGImage? { preview.addRepresentation(NSBitmapImageRep(cgImage: cg)) }
            item.setDraggingFrame(bounds, contents: preview)
            beginDraggingSession(with: [item], event: down, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy] : []
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            let copied = !operation.isEmpty
            MainActor.assumeIsolated { card.dragEnded(copied: copied) }
        }
    }
}
