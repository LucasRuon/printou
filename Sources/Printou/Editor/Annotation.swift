import AppKit
import CoreImage

enum AnnotationTool: String, CaseIterable, Identifiable {
    case select, arrow, line, rectangle, filledRectangle, ellipse, pen, highlighter, text, counter, pixelate, blur, spotlight, crop, image

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .filledRectangle: "rectangle.fill"
        case .ellipse: "circle"
        case .pen: "scribble"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .counter: "1.circle"
        case .pixelate: "checkerboard.rectangle"
        case .blur: "drop.halffull"
        case .spotlight: "flashlight.on.fill"
        case .crop: "crop"
        case .image: "photo"
        }
    }

    var name: String {
        switch self {
        case .select: String(localized: "Move and Select")
        case .arrow: String(localized: "Arrow")
        case .line: String(localized: "Line")
        case .rectangle: String(localized: "Rectangle")
        case .filledRectangle: String(localized: "Filled Rectangle")
        case .ellipse: String(localized: "Ellipse")
        case .pen: String(localized: "Pen")
        case .highlighter: String(localized: "Highlighter")
        case .text: String(localized: "Text")
        case .counter: String(localized: "Counter")
        case .pixelate: String(localized: "Pixelate")
        case .blur: String(localized: "Blur")
        case .spotlight: String(localized: "Spotlight")
        case .crop: String(localized: "Crop")
        case .image: String(localized: "Image")
        }
    }

    var title: String { "\(name) (\(String(shortcut).uppercased()))" }

    /// Keep familiar CleanShot key bindings.
    var shortcut: Character {
        switch self {
        case .select: "v"
        case .arrow: "a"
        case .line: "l"
        case .rectangle: "r"
        case .filledRectangle: "f"
        case .ellipse: "e"
        case .pen: "d"
        case .highlighter: "m"
        case .text: "t"
        case .counter: "c"
        case .pixelate: "p"
        case .blur: "u"
        case .spotlight: "h"
        case .crop: "k"
        case .image: "\u{0}" // inserted with ⌘I or ⇧⌘I
        }
    }

    /// Tools that create an object by dragging.
    var isDragShape: Bool {
        switch self {
        case .arrow, .line, .rectangle, .filledRectangle, .ellipse, .pen, .highlighter, .pixelate, .blur, .spotlight: true
        default: false
        }
    }
}

/// An object drawn over an image in pixels from the top left.
struct Annotation: Identifiable {
    var id = UUID()
    var kind: AnnotationTool
    var color: CGColor
    var width: CGFloat
    var start: CGPoint
    var end: CGPoint
    var points: [CGPoint] = []
    var text = ""
    var fontSize: CGFloat = 0
    var number = 0
    /// Embedded images let several captures share a canvas.
    var image: CGImage?

    /// Compare drawing content independently of selection identity.
    func hasSameContent(as other: Annotation) -> Bool {
        kind == other.kind && color == other.color && width == other.width &&
        start == other.start && end == other.end && points == other.points &&
        text == other.text && fontSize == other.fontSize && number == other.number &&
        image === other.image
    }

    var rect: CGRect { CGRect(p1: start, p2: end) }

    var counterDiameter: CGFloat { max(26, width * 6) }

    var font: NSFont { NSFont.systemFont(ofSize: fontSize, weight: .bold) }

    var textSize: CGSize {
        NSAttributedString(string: text.isEmpty ? " " : text, attributes: [.font: font]).size()
    }

    var bounds: CGRect {
        switch kind {
        case .pen, .highlighter:
            guard let first = points.first else { return .zero }
            var r = CGRect(origin: first, size: .zero)
            for p in points { r = r.union(CGRect(origin: p, size: .zero)) }
            return r.insetBy(dx: -width * 2, dy: -width * 2)
        case .text:
            return CGRect(origin: start, size: textSize)
        case .counter:
            let d = counterDiameter
            return CGRect(x: start.x - d / 2, y: start.y - d / 2, width: d, height: d)
        case .arrow, .line:
            return rect.insetBy(dx: -width * 3, dy: -width * 3)
        default:
            return rect.insetBy(dx: -width / 2, dy: -width / 2)
        }
    }

    func hitTest(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch kind {
        case .arrow, .line:
            return distance(from: p, toSegment: start, end) < tolerance + width
        case .pen, .highlighter:
            return zip(points, points.dropFirst()).contains { distance(from: p, toSegment: $0, $1) < tolerance + width * 2 }
        case .rectangle, .ellipse:
            let outer = rect.insetBy(dx: -tolerance - width, dy: -tolerance - width)
            let inner = rect.insetBy(dx: tolerance + width, dy: tolerance + width)
            return outer.contains(p) && !(inner.width > 0 && inner.height > 0 && inner.contains(p))
        default:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        }
    }

    mutating func offset(by d: CGPoint) {
        start = start + d
        end = end + d
        points = points.map { $0 + d }
    }
}

func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y
    let len2 = dx * dx + dy * dy
    guard len2 > 0 else { return p.distance(to: a) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
    return p.distance(to: CGPoint(x: a.x + t * dx, y: a.y + t * dy))
}

/// Preprocessed images for pixelation and blur.
final class EditorEffects {
    let pixelated: CGImage?
    let blurred: CGImage?

    init(base: CGImage, pixelScale: CGFloat) {
        let ci = CIImage(cgImage: base)
        let context = CIContext()
        let pix = ci.clampedToExtent()
            .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: 12 * pixelScale, kCIInputCenterKey: CIVector(x: 0, y: 0)])
            .cropped(to: ci.extent)
        pixelated = context.createCGImage(pix, from: ci.extent)
        let blur = ci.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 10 * pixelScale])
            .cropped(to: ci.extent)
        blurred = context.createCGImage(blur, from: ci.extent)
    }
}

enum AnnotationRenderer {
    static var shadowsEnabled: Bool { Settings.shared.objectShadow }
    static var smoothDrawing: Bool { Settings.shared.smoothDrawing }

    /// Draw the image and its objects in a top-left pixel context.
    static func draw(base: CGImage, annotations: [Annotation], effects: EditorEffects?, in ctx: CGContext, hiddenID: UUID? = nil) {
        let full = CGRect(origin: .zero, size: base.pixelSize)
        drawImageTopLeft(base, in: full, ctx: ctx)

        for a in annotations where a.kind == .pixelate || a.kind == .blur {
            guard let img = a.kind == .pixelate ? effects?.pixelated : effects?.blurred else { continue }
            ctx.saveGState()
            ctx.clip(to: a.rect)
            drawImageTopLeft(img, in: full, ctx: ctx)
            ctx.restoreGState()
        }

        let spots = annotations.filter { $0.kind == .spotlight && $0.rect.width > 1 }
        if !spots.isEmpty {
            let path = CGMutablePath()
            path.addRect(full)
            for s in spots {
                path.addPath(CGPath(roundedRect: s.rect, cornerWidth: 8, cornerHeight: 8, transform: nil))
            }
            ctx.addPath(path)
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.55))
            ctx.fillPath(using: .evenOdd)
        }

        for a in annotations where a.id != hiddenID {
            drawShape(a, in: ctx)
        }
    }

    static func drawShape(_ a: Annotation, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(a.color)
        ctx.setFillColor(a.color)
        ctx.setLineWidth(a.width)
        let shadow: CGColor? = shadowsEnabled ? CGColor(gray: 0, alpha: 0.35) : nil

        switch a.kind {
        case .arrow:
            ctx.setShadow(offset: CGSize(width: 0, height: a.width * 0.3), blur: a.width * 1.2, color: shadow)
            if let path = arrowPath(from: a.start, to: a.end, width: a.width) {
                ctx.addPath(path)
                ctx.fillPath()
            }
        case .line:
            ctx.setShadow(offset: CGSize(width: 0, height: a.width * 0.3), blur: a.width, color: shadow)
            ctx.move(to: a.start)
            ctx.addLine(to: a.end)
            ctx.strokePath()
        case .rectangle:
            ctx.setShadow(offset: CGSize(width: 0, height: a.width * 0.3), blur: a.width, color: shadow)
            let r = a.rect
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(a.width, r.width / 2), cornerHeight: min(a.width, r.height / 2), transform: nil))
            ctx.strokePath()
        case .filledRectangle:
            let r = a.rect
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(a.width, r.width / 2), cornerHeight: min(a.width, r.height / 2), transform: nil))
            ctx.fillPath()
        case .ellipse:
            ctx.setShadow(offset: CGSize(width: 0, height: a.width * 0.3), blur: a.width, color: shadow)
            ctx.strokeEllipse(in: a.rect)
        case .pen:
            strokePoints(a.points, in: ctx)
        case .highlighter:
            ctx.setBlendMode(.multiply)
            ctx.setStrokeColor(a.color.copy(alpha: 0.4) ?? a.color)
            ctx.setLineWidth(a.width * 4)
            ctx.setLineCap(.square)
            strokePoints(a.points, in: ctx)
        case .text:
            drawText(a, in: ctx)
        case .counter:
            let d = a.counterDiameter
            let r = CGRect(x: a.start.x - d / 2, y: a.start.y - d / 2, width: d, height: d)
            ctx.setShadow(offset: CGSize(width: 0, height: d * 0.04), blur: d * 0.15, color: shadow)
            ctx.fillEllipse(in: r)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
            ctx.setLineWidth(max(2, d * 0.06))
            ctx.strokeEllipse(in: r.insetBy(dx: d * 0.03, dy: d * 0.03))
            let str = NSAttributedString(string: "\(a.number)", attributes: [
                .font: NSFont.systemFont(ofSize: d * 0.52, weight: .bold),
                .foregroundColor: NSColor.white,
            ])
            let size = str.size()
            withNSContext(ctx) { str.draw(at: CGPoint(x: a.start.x - size.width / 2, y: a.start.y - size.height / 2)) }
        case .image:
            if let img = a.image {
                ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 16, color: shadow)
                drawImageTopLeft(img, in: a.rect, ctx: ctx)
            }
        case .pixelate, .blur, .spotlight, .select, .crop:
            break
        }
    }

    static func drawText(_ a: Annotation, in ctx: CGContext) {
        let shadow = NSShadow()
        shadow.shadowColor = shadowsEnabled ? NSColor.black.withAlphaComponent(0.45) : .clear
        shadow.shadowBlurRadius = a.fontSize * 0.12
        shadow.shadowOffset = CGSize(width: 0, height: -a.fontSize * 0.04)
        let str = NSAttributedString(string: a.text, attributes: [
            .font: a.font,
            .foregroundColor: NSColor(cgColor: a.color) ?? .red,
            .shadow: shadow,
        ])
        withNSContext(ctx) { str.draw(at: a.start) }
    }

    static func withNSContext(_ ctx: CGContext, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    static func strokePoints(_ points: [CGPoint], in ctx: CGContext) {
        guard let first = points.first else { return }
        ctx.move(to: first)
        if points.count == 1 {
            ctx.addLine(to: first + CGPoint(x: 0.1, y: 0))
        } else if !smoothDrawing {
            for p in points.dropFirst() { ctx.addLine(to: p) }
        } else {
            // Smooth curve through the midpoints.
            for i in 1..<points.count {
                let mid = CGPoint(x: (points[i - 1].x + points[i].x) / 2, y: (points[i - 1].y + points[i].y) / 2)
                ctx.addQuadCurve(to: mid, control: points[i - 1])
            }
            ctx.addLine(to: points[points.count - 1])
        }
        ctx.strokePath()
    }

    /// Arrow with a tapered shaft and triangular head.
    static func arrowPath(from s: CGPoint, to e: CGPoint, width w: CGFloat) -> CGPath? {
        let dx = e.x - s.x, dy = e.y - s.y
        let len = hypot(dx, dy)
        guard len > 2 else { return nil }
        let u = CGPoint(x: dx / len, y: dy / len)
        let n = CGPoint(x: -u.y, y: u.x)
        let headLen = min(len * 0.7, max(w * 4.5, 16))
        let headHalf = headLen * 0.55
        let shaftHalf = w * 0.55
        let tailHalf = w * 0.2
        let base = e - u * headLen
        let path = CGMutablePath()
        path.addLines(between: [
            s + n * tailHalf,
            base + n * shaftHalf,
            base + n * headHalf,
            e,
            base - n * headHalf,
            base - n * shaftHalf,
            s - n * tailHalf,
        ])
        path.closeSubpath()
        return path
    }
}
