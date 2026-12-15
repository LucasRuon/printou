import AppKit
import Carbon.HIToolbox
import Combine

/// Área de desenho do editor. Converte o mouse para pixels da imagem e cria/edita objetos.
final class CanvasView: NSView, NSTextFieldDelegate, NSMenuItemValidation {
    let doc: EditorDocument
    var onCopy: (() -> Void)?
    /// Espaço reservado para as barras de vidro flutuantes.
    var insets = NSEdgeInsets(top: 52, left: 0, bottom: 56, right: 0) { didSet { needsDisplay = true } }
    /// Deslocamento ao rolar com zoom maior que a janela.
    private var pan: CGPoint = .zero

    private var cancellable: AnyCancellable?
    private var drawing: Annotation?
    private var dragOrigin: CGPoint?
    private var moving = false
    private var moveLast: CGPoint = .zero
    private var movedSinceDown = false
    private var cropDraft: CGRect?
    private var textField: NSTextField?
    private var editingText: (id: UUID?, anchor: CGPoint, fontSize: CGFloat, color: CGColor)?

    init(doc: EditorDocument) {
        self.doc = doc
        super.init(frame: .zero)
        wantsLayer = true
        cancellable = doc.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.needsDisplay = true
                self.window?.invalidateCursorRects(for: self)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Conversão de coordenadas

    private var available: CGRect {
        CGRect(x: insets.left, y: insets.top, width: max(10, bounds.width - insets.left - insets.right),
               height: max(10, bounds.height - insets.top - insets.bottom))
    }

    /// Tamanho total do que aparece (imagem cortada + margem da ferramenta de fundo), em pixels da imagem.
    private var contentSize: CGSize {
        let p = doc.paddingPx
        return CGSize(width: doc.cropRect.width + 2 * p, height: doc.cropRect.height + 2 * p)
    }

    /// Escala de "ajustar à janela" (nunca maior que o tamanho real).
    var fitScaleValue: CGFloat {
        let c = contentSize, avail = available
        return max(0.01, min(avail.width / c.width, avail.height / c.height, 1 / doc.pixelScale))
    }

    private var fitScale: CGFloat {
        if let z = doc.zoom { return z / doc.pixelScale }
        return fitScaleValue
    }

    /// Canto superior esquerdo do conteúdo (com o fundo) na view.
    private var contentOrigin: CGPoint {
        let s = fitScale, c = contentSize, avail = available
        return CGPoint(x: (avail.midX - c.width * s / 2 + pan.x).rounded(), y: (avail.midY - c.height * s / 2 + pan.y).rounded())
    }

    private var imageOrigin: CGPoint {
        let o = contentOrigin, p = doc.paddingPx * fitScale
        return CGPoint(x: o.x + p, y: o.y + p)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) {
            zoom(by: event.scrollingDeltaY / (event.hasPreciseScrollingDeltas ? 200 : 20))
            return
        }
        guard doc.zoom != nil else { return }
        pan.x += event.scrollingDeltaX
        pan.y += event.scrollingDeltaY
        let c = contentSize, s = fitScale, avail = available
        let maxX = max(0, (c.width * s - avail.width) / 2 + 40), maxY = max(0, (c.height * s - avail.height) / 2 + 40)
        pan = CGPoint(x: min(maxX, max(-maxX, pan.x)), y: min(maxY, max(-maxY, pan.y)))
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) { zoom(by: event.magnification) }

    private func zoom(by delta: CGFloat) {
        let current = doc.zoom ?? fitScaleValue * doc.pixelScale
        doc.zoom = min(8, max(0.1, current * (1 + delta)))
    }

    func resetPan() { pan = .zero; needsDisplay = true }

    private func toImage(_ v: CGPoint) -> CGPoint {
        let s = fitScale, o = imageOrigin
        return CGPoint(x: (v.x - o.x) / s + doc.cropRect.minX, y: (v.y - o.y) / s + doc.cropRect.minY)
    }

    private func toView(_ p: CGPoint) -> CGPoint {
        let s = fitScale, o = imageOrigin
        return CGPoint(x: (p.x - doc.cropRect.minX) * s + o.x, y: (p.y - doc.cropRect.minY) * s + o.y)
    }

    private func toView(_ r: CGRect) -> CGRect {
        CGRect(p1: toView(r.origin), p2: toView(CGPoint(x: r.maxX, y: r.maxY)))
    }

    // MARK: Desenho

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // Fundo com degradê suave para o vidro das barras ter o que refratar.
        let gradient = NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.14, alpha: 1),
                                           NSColor(calibratedRed: 0.16, green: 0.12, blue: 0.20, alpha: 1)])
        gradient?.draw(in: bounds, angle: -90)

        let s = fitScale, o = imageOrigin, crop = doc.cropRect
        let dest = CGRect(origin: o, size: CGSize(width: crop.width * s, height: crop.height * s))

        if let bg = doc.background {
            // Fundo, cantos e sombra como no arquivo final.
            let c = contentSize
            Backgrounds.fill(bg.style, rect: CGRect(origin: contentOrigin, size: CGSize(width: c.width * s, height: c.height * s)),
                             in: ctx, screen: window?.screen)
            let r = bg.cornerRadius * doc.pixelScale * s
            if bg.shadow {
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: 10 * doc.pixelScale * s), blur: 30 * doc.pixelScale * s,
                              color: CGColor(gray: 0, alpha: 0.45))
                ctx.addPath(CGPath(roundedRect: dest, cornerWidth: r, cornerHeight: r, transform: nil))
                ctx.setFillColor(CGColor(gray: 0, alpha: 1))
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: dest, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.clip()
        } else {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 18, color: NSColor.black.withAlphaComponent(0.6).cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fill(dest)
            ctx.restoreGState()
            ctx.saveGState()
        }

        ctx.saveGState()
        ctx.clip(to: dest)
        ctx.translateBy(x: o.x, y: o.y)
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: -crop.minX, y: -crop.minY)
        ctx.interpolationQuality = .high
        var list = doc.annotations
        if let drawing { list.append(drawing) }
        let effects = (doc.needsEffects || drawing?.kind == .pixelate || drawing?.kind == .blur) ? doc.effects : nil
        AnnotationRenderer.draw(base: doc.base, annotations: list, effects: effects, in: ctx, hiddenID: editingText?.id ?? nil)
        ctx.restoreGState()
        ctx.restoreGState()

        if let i = doc.index(of: doc.selectedID), textField == nil {
            let r = toView(doc.annotations[i].bounds).insetBy(dx: -4, dy: -4)
            let path = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
            path.lineWidth = 1.5
            path.setLineDash([5, 3], count: 2, phase: 0)
            NSColor.controlAccentColor.setStroke()
            path.stroke()
        }

        if let draft = cropDraft {
            let r = toView(draft)
            let path = CGMutablePath()
            path.addRect(dest)
            path.addRect(r)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.5).cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(r)
            let label = "\(Int(draft.width)) × \(Int(draft.height))"
            let str = NSAttributedString(string: label, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white])
            str.draw(at: CGPoint(x: r.minX + 4, y: r.maxY + 4))
        }
    }

    override func resetCursorRects() {
        let cursor: NSCursor = switch doc.tool {
        case .select: .arrow
        case .text: .iBeam
        default: .crosshair
        }
        addCursorRect(bounds, cursor: cursor)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if let tf = textField, let edit = editingText { position(tf, anchor: edit.anchor) }
    }

    // MARK: Mouse

    private func hit(_ p: CGPoint) -> Annotation? {
        let tolerance = 6 / fitScale
        return doc.annotations.reversed().first { $0.hitTest(p, tolerance: tolerance) }
    }

    override func mouseDown(with event: NSEvent) {
        if textField != nil {
            commitText()
            return
        }
        window?.makeFirstResponder(self)
        let p = toImage(convert(event.locationInWindow, from: nil))

        switch doc.tool {
        case .select:
            if let a = hit(p) {
                doc.selectedID = a.id
                moving = true
                movedSinceDown = false
                moveLast = p
                if event.clickCount == 2, a.kind == .text { beginText(at: a.start, existing: a) }
            } else {
                doc.selectedID = nil
            }
        case .text:
            if let a = hit(p), a.kind == .text { beginText(at: a.start, existing: a) } else { beginText(at: p, existing: nil) }
        case .counter:
            doc.add(Annotation(kind: .counter, color: doc.color, width: doc.pixelWidth, start: p, end: p, number: doc.nextCounter))
        case .crop:
            dragOrigin = p
            cropDraft = CGRect(origin: p, size: .zero)
        default:
            dragOrigin = p
            drawing = Annotation(kind: doc.tool, color: doc.color, width: doc.pixelWidth, start: p, end: p, points: [p])
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = toImage(convert(event.locationInWindow, from: nil))
        if moving, let i = doc.index(of: doc.selectedID) {
            if !movedSinceDown { doc.checkpoint(); movedSinceDown = true }
            doc.annotations[i].offset(by: p - moveLast)
            moveLast = p
        } else if var d = drawing {
            if d.kind == .pen || d.kind == .highlighter {
                if let last = d.points.last, last.distance(to: p) > 1 / fitScale { d.points.append(p) }
            } else {
                d.end = event.modifierFlags.contains(.shift) ? constrained(from: d.start, to: p, kind: d.kind) : p
            }
            drawing = d
        } else if let origin = dragOrigin, doc.tool == .crop {
            cropDraft = CGRect(p1: origin, p2: p).intersection(doc.fullRect)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { expandIfNeeded() }
        moving = false
        dragOrigin = nil
        if var d = drawing {
            drawing = nil
            if d.kind == .arrow, Settings.shared.inverseArrow != event.modifierFlags.contains(.option) {
                swap(&d.start, &d.end)
            }
            let valid = (d.kind == .pen || d.kind == .highlighter) ? !d.points.isEmpty : d.start.distance(to: d.end) > 3
            if valid { doc.add(d) }
        }
        if let c = cropDraft {
            cropDraft = nil
            if c.width > 8, c.height > 8 {
                doc.checkpoint()
                doc.cropRect = c.integral
            }
        }
        needsDisplay = true
    }

    /// "Expandir a tela automaticamente": se um objeto saiu da imagem, a tela cresce para caber.
    private func expandIfNeeded() {
        guard Settings.shared.autoExpandCanvas, !doc.isCropped else { return }
        let margin = 16 * doc.pixelScale
        let all = doc.annotations.filter { $0.kind != .pixelate && $0.kind != .blur && $0.kind != .spotlight }
            .map { $0.bounds.insetBy(dx: -margin, dy: -margin) }
        guard var union = all.first else { return }
        for r in all.dropFirst() { union = union.union(r) }
        guard !doc.fullRect.contains(union) else { return }
        doc.expandCanvas(toInclude: union)
    }

    private func constrained(from s: CGPoint, to p: CGPoint, kind: AnnotationTool) -> CGPoint {
        if kind == .arrow || kind == .line {
            let angle = atan2(p.y - s.y, p.x - s.x)
            let snapped = (angle / (.pi / 4)).rounded() * (.pi / 4)
            let len = s.distance(to: p)
            return CGPoint(x: s.x + cos(snapped) * len, y: s.y + sin(snapped) * len)
        }
        let side = max(abs(p.x - s.x), abs(p.y - s.y))
        return CGPoint(x: s.x + (p.x >= s.x ? side : -side), y: s.y + (p.y >= s.y ? side : -side))
    }

    // MARK: Teclado

    override func keyDown(with event: NSEvent) {
        let code = Int(event.keyCode)
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        switch code {
        case kVK_Delete, kVK_ForwardDelete:
            doc.deleteSelected()
            return
        case kVK_Escape:
            doc.selectedID = nil
            return
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            if let i = doc.index(of: doc.selectedID) {
                let step = (event.modifierFlags.contains(.shift) ? 10 : 1) * doc.pixelScale
                let d: CGPoint = switch code {
                case kVK_LeftArrow: CGPoint(x: -step, y: 0)
                case kVK_RightArrow: CGPoint(x: step, y: 0)
                case kVK_UpArrow: CGPoint(x: 0, y: -step)
                default: CGPoint(x: 0, y: step)
                }
                doc.checkpoint()
                doc.annotations[i].offset(by: d)
                return
            }
        default:
            break
        }
        if mods.isEmpty, let ch = event.charactersIgnoringModifiers?.first, ch == "=" || ch == "+" || ch == "-" {
            doc.lineWidth = min(16, max(1, doc.lineWidth + (ch == "-" ? -1 : 1)))
            return
        }
        if mods.isEmpty, event.charactersIgnoringModifiers?.lowercased() == "b" {
            doc.background = doc.background == nil ? EditorBackground() : nil
            return
        }
        if mods.isEmpty, let ch = event.charactersIgnoringModifiers?.lowercased().first,
           let tool = AnnotationTool.allCases.first(where: { $0.shortcut == ch }) {
            doc.tool = tool
            return
        }
        super.keyDown(with: event)
    }

    @objc func undo(_ sender: Any?) { doc.undo() }
    @objc func redo(_ sender: Any?) { doc.redo() }
    @objc func delete(_ sender: Any?) { doc.deleteSelected() }
    @objc func copy(_ sender: Any?) { onCopy?() }
    @objc func duplicate(_ sender: Any?) { doc.duplicateSelected() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): doc.canUndo
        case #selector(redo(_:)): doc.canRedo
        case #selector(delete(_:)), #selector(duplicate(_:)): doc.selectedID != nil
        default: true
        }
    }

    // MARK: Texto

    private func beginText(at anchor: CGPoint, existing: Annotation?) {
        let fontSize = existing?.fontSize ?? doc.fontSize
        let color = existing?.color ?? doc.color
        editingText = (existing?.id, anchor, fontSize, color)
        doc.selectedID = existing?.id

        let tf = NSTextField(string: existing?.text ?? "")
        tf.isBordered = false
        tf.isBezeled = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: fontSize * fitScale, weight: .bold)
        tf.textColor = NSColor(cgColor: color)
        tf.placeholderString = "Digite…"
        tf.delegate = self
        tf.cell?.wraps = false
        tf.cell?.isScrollable = true
        addSubview(tf)
        textField = tf
        position(tf, anchor: anchor)
        window?.makeFirstResponder(tf)
        needsDisplay = true
    }

    private func position(_ tf: NSTextField, anchor: CGPoint) {
        tf.sizeToFit()
        let v = toView(anchor)
        tf.frame = CGRect(x: v.x - 2, y: v.y, width: max(80, tf.frame.width + 16), height: tf.frame.height)
    }

    func controlTextDidChange(_ obj: Notification) {
        if let tf = textField, let edit = editingText { position(tf, anchor: edit.anchor) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) { commitText(); return true }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            textField?.stringValue = editingText?.id.flatMap { id in doc.annotations.first { $0.id == id }?.text } ?? ""
            commitText()
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) { commitText() }

    private func commitText() {
        guard let tf = textField, let edit = editingText else { return }
        textField = nil
        editingText = nil
        let text = tf.stringValue
        tf.removeFromSuperview()
        if let i = doc.index(of: edit.id) {
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                doc.checkpoint()
                doc.annotations.remove(at: i)
                doc.selectedID = nil
            } else if text != doc.annotations[i].text {
                doc.checkpoint()
                doc.annotations[i].text = text
            }
        } else if !text.trimmingCharacters(in: .whitespaces).isEmpty {
            doc.add(Annotation(kind: .text, color: edit.color, width: doc.pixelWidth, start: edit.anchor, end: edit.anchor,
                               text: text, fontSize: edit.fontSize))
        }
        window?.makeFirstResponder(self)
        needsDisplay = true
    }
}
