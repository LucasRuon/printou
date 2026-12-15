import AppKit

/// O desenho do Printou (quatro cantos e um ponto) com as mesmas proporções do ícone do app
/// (scripts/make-icon.swift): mude os dois juntos para a barra de menus continuar igual ao ícone.
enum BrandMark {
    /// Imagem de modelo (template) para a barra de menus: o macOS a pinta de preto ou branco conforme o tema.
    static func statusBarImage(side: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let frame = rect.insetBy(dx: rect.width * 0.14, dy: rect.height * 0.14) // área do desenho dentro dos 18 pt
            draw(in: ctx, frame: frame, lineWidth: frame.width * 0.115)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Printou"
        return image
    }

    /// Cantos de enquadramento e o "obturador" no centro, dentro de `frame`.
    static func draw(in ctx: CGContext, frame: CGRect, lineWidth: CGFloat) {
        let len = frame.width * 0.28
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for (corner, dx, dy) in [(CGPoint(x: frame.minX, y: frame.maxY), 1.0, -1.0), (CGPoint(x: frame.maxX, y: frame.maxY), -1.0, -1.0),
                                 (CGPoint(x: frame.minX, y: frame.minY), 1.0, 1.0), (CGPoint(x: frame.maxX, y: frame.minY), -1.0, 1.0)] {
            ctx.move(to: CGPoint(x: corner.x, y: corner.y + dy * len))
            ctx.addLine(to: corner)
            ctx.addLine(to: CGPoint(x: corner.x + dx * len, y: corner.y))
        }
        ctx.strokePath()
        let r = frame.width * 0.17
        ctx.fillEllipse(in: CGRect(x: frame.midX - r, y: frame.midY - r, width: 2 * r, height: 2 * r))
    }
}
