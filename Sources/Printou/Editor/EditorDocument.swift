import AppKit
import Combine

/// Ferramenta de fundo: margem com degradê (ou papel de parede), cantos e sombra em volta da captura.
struct EditorBackground: Equatable {
    var style: WindowBackground = .ocean
    var padding: CGFloat = 48 // pontos
    var cornerRadius: CGFloat = 12 // pontos
    var shadow = true

    init(style: WindowBackground = .ocean, padding: CGFloat = 48, cornerRadius: CGFloat = 12, shadow: Bool = true) {
        self.style = style
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadow = shadow
    }

    init(_ p: BackgroundPreset) {
        self.init(style: p.style, padding: p.padding, cornerRadius: p.cornerRadius, shadow: p.shadow)
    }

    func preset(named name: String) -> BackgroundPreset {
        BackgroundPreset(name: name, style: style, padding: padding, cornerRadius: cornerRadius, shadow: shadow)
    }
}

@MainActor
final class EditorDocument: ObservableObject {
    private(set) var base: CGImage
    let pixelScale: CGFloat

    @Published var annotations: [Annotation] = []
    @Published var cropRect: CGRect
    @Published var selectedID: UUID? { didSet { if selectedID != oldValue { styleCheckpointID = nil } } }
    @Published var tool: AnnotationTool = .arrow { didSet { if tool != .select { selectedID = nil } } }
    @Published var color: CGColor = NSColor.systemRed.cgColor { didSet { applyStyleToSelection() } }
    @Published var lineWidth: CGFloat = 4 { didSet { applyStyleToSelection() } }
    @Published var background: EditorBackground?
    /// Tamanho final da imagem exportada (redimensionar). `nil` = tamanho natural.
    @Published var outputSize: CGSize?
    @Published var counterStart = 1
    /// Zoom em relação ao tamanho real (1 = 100%). `nil` = ajustar à janela.
    @Published var zoom: CGFloat?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    private var undoStack: [State] = []
    private var redoStack: [State] = []
    private var styleCheckpointID: UUID?
    private var effectsCache: EditorEffects?

    private var savedContent: State
    private var savedBackground: EditorBackground?
    private var savedOutputSize: CGSize?

    var isDirty: Bool {
        base !== savedContent.base || cropRect != savedContent.cropRect ||
        !annotations.elementsEqual(savedContent.annotations, by: { $0.hasSameContent(as: $1) }) ||
        background != savedBackground || outputSize != savedOutputSize
    }

    /// Registra o conteúdo da abertura ou da última gravação, sem alterar o histórico.
    func markSaved() {
        savedContent = State(annotations: annotations, cropRect: cropRect, base: base)
        savedBackground = background
        savedOutputSize = outputSize
    }

    private struct State {
        var annotations: [Annotation]
        var cropRect: CGRect
        var base: CGImage
    }

    init(image: CGImage, pixelScale: CGFloat) {
        base = image
        self.pixelScale = max(1, pixelScale)
        cropRect = CGRect(origin: .zero, size: image.pixelSize)
        savedContent = State(annotations: [], cropRect: CGRect(origin: .zero, size: image.pixelSize), base: image)
    }

    var fullRect: CGRect { CGRect(origin: .zero, size: base.pixelSize) }
    var pixelWidth: CGFloat { lineWidth * pixelScale }
    var fontSize: CGFloat { (12 + lineWidth * 3) * pixelScale }
    var nextCounter: Int {
        let numbers = annotations.filter { $0.kind == .counter }.map(\.number)
        return numbers.isEmpty ? counterStart : numbers.max()! + 1
    }

    /// Tamanho natural da saída (corte + margem do fundo), em pixels.
    var naturalSize: CGSize {
        let p = paddingPx
        return CGSize(width: cropRect.width + 2 * p, height: cropRect.height + 2 * p)
    }

    /// Redimensiona a saída; o próprio tamanho natural volta a ser "sem redimensionar".
    func resizeOutput(to size: CGSize) {
        let s = CGSize(width: size.width.rounded(), height: size.height.rounded())
        outputSize = s.width >= 1 && s.height >= 1 && s != naturalSize ? s : nil
    }

    /// Coloca uma imagem ao lado da atual (à direita) e aumenta a tela para caber.
    func insertImage(_ image: CGImage, scale: CGFloat) {
        let factor = pixelScale / max(1, scale) // ajusta para a mesma densidade
        let size = CGSize(width: CGFloat(image.width) * factor, height: CGFloat(image.height) * factor)
        let gap = 24 * pixelScale
        let rect = CGRect(x: fullRect.maxX + gap, y: 0, width: size.width, height: size.height)
        checkpoint()
        expandCanvas(toInclude: rect.insetBy(dx: -gap, dy: 0))
        annotations.append(Annotation(kind: .image, color: CGColor(gray: 0, alpha: 1), width: 0,
                                      start: rect.origin, end: CGPoint(x: rect.maxX, y: rect.maxY), image: image))
        tool = .select
        selectedID = annotations.last?.id
    }

    /// Aumenta a área da tela (fundo transparente) para incluir `rect`; desloca tudo se crescer para cima/esquerda.
    func expandCanvas(toInclude rect: CGRect) {
        let union = fullRect.union(rect).integral
        guard union != fullRect else { return }
        let dx = -union.minX, dy = -union.minY
        guard let ctx = makeTopLeftContext(width: Int(union.width), height: Int(union.height)) else { return }
        drawImageTopLeft(base, in: CGRect(x: dx, y: dy, width: CGFloat(base.width), height: CGFloat(base.height)), ctx: ctx)
        guard let newBase = ctx.makeImage() else { return }
        let wasFull = !isCropped
        base = newBase
        effectsCache = nil
        let shift = CGPoint(x: dx, y: dy)
        for i in annotations.indices { annotations[i].offset(by: shift) }
        cropRect = wasFull ? fullRect : cropRect.offsetBy(dx: dx, dy: dy)
    }

    func duplicateSelected() {
        guard let i = index(of: selectedID) else { return }
        var copy = annotations[i]
        copy.id = UUID()
        copy.offset(by: CGPoint(x: 20 * pixelScale, y: 20 * pixelScale))
        if copy.kind == .counter { copy.number = nextCounter }
        checkpoint()
        annotations.append(copy)
        selectedID = copy.id
    }
    var isCropped: Bool { cropRect != fullRect }
    var paddingPx: CGFloat { (background?.padding ?? 0) * pixelScale }

    var effects: EditorEffects {
        if let effectsCache { return effectsCache }
        let e = EditorEffects(base: base, pixelScale: pixelScale)
        effectsCache = e
        return e
    }

    var needsEffects: Bool { annotations.contains { $0.kind == .pixelate || $0.kind == .blur } }

    func index(of id: UUID?) -> Int? {
        guard let id else { return nil }
        return annotations.firstIndex { $0.id == id }
    }

    // MARK: Desfazer

    func checkpoint() {
        undoStack.append(State(annotations: annotations, cropRect: cropRect, base: base))
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        changed()
    }

    func undo() {
        guard let s = undoStack.popLast() else { return }
        redoStack.append(State(annotations: annotations, cropRect: cropRect, base: base))
        restore(s)
    }

    func redo() {
        guard let s = redoStack.popLast() else { return }
        undoStack.append(State(annotations: annotations, cropRect: cropRect, base: base))
        restore(s)
    }

    private func restore(_ s: State) {
        if s.base !== base { base = s.base; effectsCache = nil }
        annotations = s.annotations
        cropRect = s.cropRect
        if index(of: selectedID) == nil { selectedID = nil }
        changed()
    }

    private func changed() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    // MARK: Edição

    func add(_ a: Annotation) {
        checkpoint()
        annotations.append(a)
    }

    func deleteSelected() {
        guard let i = index(of: selectedID) else { return }
        checkpoint()
        annotations.remove(at: i)
        selectedID = nil
    }

    func resetCrop() {
        guard isCropped else { return }
        checkpoint()
        cropRect = fullRect
    }

    private func applyStyleToSelection() {
        guard let i = index(of: selectedID) else { return }
        if styleCheckpointID != selectedID {
            checkpoint()
            styleCheckpointID = selectedID
        }
        annotations[i].color = color
        annotations[i].width = pixelWidth
        if annotations[i].kind == .text { annotations[i].fontSize = fontSize }
    }

    // MARK: Exportação

    func render() -> CGImage? {
        guard let ctx = makeTopLeftContext(width: base.width, height: base.height) else { return nil }
        AnnotationRenderer.draw(base: base, annotations: annotations, effects: needsEffects ? effects : nil, in: ctx)
        guard let full = ctx.makeImage() else { return nil }
        var image = isCropped ? full.cropping(to: cropRect.integral) : full
        if let bg = background, let img = image { image = Self.applyBackground(bg, to: img, pixelScale: pixelScale) }
        if let size = outputSize, let img = image, Int(size.width) != img.width || Int(size.height) != img.height,
           let ctx = makeTopLeftContext(width: max(1, Int(size.width)), height: max(1, Int(size.height))) {
            ctx.interpolationQuality = .high
            drawImageTopLeft(img, in: CGRect(origin: .zero, size: size), ctx: ctx)
            image = ctx.makeImage()
        }
        return image
    }

    static func applyBackground(_ bg: EditorBackground, to image: CGImage, pixelScale: CGFloat) -> CGImage? {
        let pad = Int(bg.padding * pixelScale)
        let w = image.width + 2 * pad, h = image.height + 2 * pad
        guard let ctx = makeTopLeftContext(width: w, height: h) else { return image }
        MainActor.assumeIsolated {
            Backgrounds.fill(bg.style, rect: CGRect(x: 0, y: 0, width: w, height: h), in: ctx, screen: nil)
        }
        drawFramed(image, in: CGRect(x: pad, y: pad, width: image.width, height: image.height),
                   radius: bg.cornerRadius * pixelScale, shadow: bg.shadow, scale: pixelScale, ctx: ctx)
        return ctx.makeImage()
    }

    /// Desenha a imagem com cantos arredondados e sombra (contexto com origem no topo esquerdo).
    static func drawFramed(_ image: CGImage, in rect: CGRect, radius: CGFloat, shadow: Bool, scale: CGFloat, ctx: CGContext) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        if shadow {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 10 * scale), blur: 30 * scale, color: CGColor(gray: 0, alpha: 0.45))
            ctx.addPath(path)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        drawImageTopLeft(image, in: rect, ctx: ctx)
        ctx.restoreGState()
    }
}
