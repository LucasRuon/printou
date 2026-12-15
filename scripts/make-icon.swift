// Desenha o ícone do Printou (sem SF Symbols nem arte de terceiros) e gera o AppIcon.iconset.
// As proporções do desenho (cantos e ponto) são as mesmas de Sources/Printou/Core/BrandMark.swift, usado na barra de menus: mude os dois juntos.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Fundo: quadrado arredondado com degradê (margem do grid de ícones do macOS).
    let inset = s * 0.1
    let body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = CGPath(roundedRect: body, cornerWidth: body.width * 0.225, cornerHeight: body.width * 0.225, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.03, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(shape); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    // Grafite: do cinza escuro no alto ao quase preto embaixo, para combinar com o ícone escuro do macOS e com a barra de menus.
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [
        CGColor(red: 0.115, green: 0.115, blue: 0.12, alpha: 1),
        CGColor(red: 0.055, green: 0.055, blue: 0.058, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: body.midX, y: body.maxY), end: CGPoint(x: body.midX, y: body.minY), options: [])
    ctx.restoreGState()

    // Cantos de enquadramento.
    let frame = body.insetBy(dx: body.width * 0.2, dy: body.width * 0.2)
    let len = frame.width * 0.28
    ctx.setStrokeColor(CGColor(gray: 0.93, alpha: 1))
    ctx.setLineWidth(s * 0.055)
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    for (corner, dx, dy) in [(CGPoint(x: frame.minX, y: frame.maxY), 1.0, -1.0), (CGPoint(x: frame.maxX, y: frame.maxY), -1.0, -1.0),
                             (CGPoint(x: frame.minX, y: frame.minY), 1.0, 1.0), (CGPoint(x: frame.maxX, y: frame.minY), -1.0, 1.0)] {
        ctx.move(to: CGPoint(x: corner.x, y: corner.y + dy * len))
        ctx.addLine(to: corner)
        ctx.addLine(to: CGPoint(x: corner.x + dx * len, y: corner.y))
    }
    ctx.strokePath()
    // "Obturador" no centro.
    let r = frame.width * 0.17
    ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: frame.midX - r, y: frame.midY - r, width: 2 * r, height: 2 * r))

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let iconset = out.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print(iconset.path)
