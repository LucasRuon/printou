import AppKit

/// Keep the proportions of Printou's four corners and central dot in sync
/// with scripts/make-icon.swift so the menu bar matches the app icon.
enum BrandMark {
    /// Template image that macOS tints for light or dark mode.
    static func statusBarImage(side: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let frame = rect.insetBy(dx: rect.width * 0.14, dy: rect.height * 0.14) // drawing area inside 18 pt
            draw(in: ctx, frame: frame, lineWidth: frame.width * 0.115)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = String(localized: "Printou")
        return image
    }

    /// Framing corners and central shutter within the frame.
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
