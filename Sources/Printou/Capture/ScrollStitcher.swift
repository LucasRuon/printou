import CoreGraphics
import Foundation

/// Junta quadros de uma área que está sendo rolada numa imagem alta.
///
/// Cada quadro vira uma "assinatura": o brilho médio de cada linha dividido em `bins` faixas.
/// Para achar quanto o conteúdo subiu entre dois quadros, testamos cada deslocamento `d` e
/// comparamos as linhas com mais detalhe do quadro novo com as linhas `d` pixels abaixo no anterior.
/// A média aparada (descarta as 30% piores) tolera cabeçalhos fixos.
struct ScrollStitcher {
    static let bins = 64

    enum AddResult: Equatable {
        case first
        case appended(Int)
        case unchanged
        case lost
    }

    private struct Slice {
        let image: CGImage
        let fromRow: Int
    }

    private var slices: [Slice] = []
    private var lastSignature: [Float] = []
    private(set) var width = 0
    private(set) var height = 0
    private(set) var totalHeight = 0
    var maxHeight = 40_000

    var frameCount: Int { slices.count }

    mutating func add(_ image: CGImage) -> AddResult {
        let sig = Self.signature(image)
        if slices.isEmpty {
            slices = [Slice(image: image, fromRow: 0)]
            lastSignature = sig
            width = image.width
            height = image.height
            totalHeight = image.height
            return .first
        }
        guard image.width == width, image.height == height else { return .lost }
        guard let d = Self.findOffset(prev: lastSignature, next: sig, rows: height) else { return .lost }
        guard d > 0, totalHeight + d <= maxHeight else { return .unchanged }
        slices.append(Slice(image: image, fromRow: height - d))
        totalHeight += d
        lastSignature = sig
        return .appended(d)
    }

    func render() -> CGImage? {
        guard !slices.isEmpty, let ctx = makeTopLeftContext(width: width, height: totalHeight) else { return nil }
        var y = 0
        for slice in slices {
            let rows = height - slice.fromRow
            guard rows > 0, let part = slice.image.cropping(to: CGRect(x: 0, y: slice.fromRow, width: width, height: rows)) else { continue }
            drawImageTopLeft(part, in: CGRect(x: 0, y: y, width: width, height: rows), ctx: ctx)
            y += rows
        }
        return ctx.makeImage()
    }

    /// Versão reduzida da imagem montada até agora (`scale` entre 0 e 1), para a prévia ao vivo.
    func preview(scale: CGFloat) -> CGImage? {
        guard !slices.isEmpty, scale > 0 else { return nil }
        let w = max(1, Int((CGFloat(width) * scale).rounded()))
        let h = max(1, Int((CGFloat(totalHeight) * scale).rounded()))
        guard let ctx = makeTopLeftContext(width: w, height: h) else { return nil }
        ctx.interpolationQuality = .medium
        var y = 0
        for slice in slices {
            let rows = height - slice.fromRow
            guard rows > 0, let part = slice.image.cropping(to: CGRect(x: 0, y: slice.fromRow, width: width, height: rows)) else { continue }
            let y0 = Int((CGFloat(y) * scale).rounded())
            let y1 = Int((CGFloat(y + rows) * scale).rounded())
            drawImageTopLeft(part, in: CGRect(x: 0, y: y0, width: w, height: max(1, y1 - y0)), ctx: ctx)
            y += rows
        }
        return ctx.makeImage()
    }

    // MARK: Algoritmo

    static func signature(_ image: CGImage) -> [Float] {
        let w = image.width, h = image.height
        var gray = [UInt8](repeating: 0, count: w * h)
        gray.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        var sig = [Float](repeating: 0, count: bins * h)
        let binWidth = max(1, w / bins)
        gray.withUnsafeBufferPointer { g in
            for row in 0..<h {
                let base = row * w
                for b in 0..<bins {
                    let start = b * w / bins
                    let end = min(w, start + binWidth)
                    var sum = 0
                    for x in start..<end { sum += Int(g[base + x]) }
                    sig[row * bins + b] = Float(sum) / Float(max(1, end - start))
                }
            }
        }
        return sig
    }

    /// Deslocamento (em linhas) que o conteúdo subiu de `prev` para `next`. `nil` se não houver correspondência.
    static func findOffset(prev: [Float], next: [Float], rows h: Int) -> Int? {
        let b = bins
        guard h > 20, prev.count == b * h, next.count == b * h else { return nil }

        // Linhas do quadro novo com mais detalhe (bordas horizontais e verticais).
        let lo = Int(Double(h) * 0.05), hi = Int(Double(h) * 0.95) - 1
        var energy: [(row: Int, e: Float)] = []
        energy.reserveCapacity(hi - lo)
        next.withUnsafeBufferPointer { n in
            for r in lo..<hi {
                var e: Float = 0
                let p = r * b
                for k in 0..<(b - 1) { e += abs(n[p + k] - n[p + k + 1]) }
                for k in 0..<b { e += abs(n[p + k] - n[p + b + k]) }
                energy.append((r, e))
            }
        }
        energy.sort { $0.e > $1.e }
        guard let top = energy.first, top.e > Float(b) * 0.5 else { return 0 } // área lisa: sem como medir
        let candidates = energy.prefix(160).map(\.row)

        var best = (d: 0, score: Float.infinity)
        let maxD = Int(Double(h) * 0.85)
        var diffs = [Float]()
        diffs.reserveCapacity(candidates.count)
        prev.withUnsafeBufferPointer { pv in
            next.withUnsafeBufferPointer { nx in
                for d in 0...maxD {
                    diffs.removeAll(keepingCapacity: true)
                    for r in candidates where r + d < h {
                        var s: Float = 0
                        let pa = (r + d) * b, pn = r * b
                        for k in 0..<b { s += abs(pv[pa + k] - nx[pn + k]) }
                        diffs.append(s / Float(b))
                    }
                    guard diffs.count >= 16 else { continue }
                    diffs.sort()
                    let keep = max(1, diffs.count * 7 / 10)
                    var sum: Float = 0
                    for i in 0..<keep { sum += diffs[i] }
                    let score = sum / Float(keep)
                    if score < best.score { best = (d, score) }
                }
            }
        }
        return best.score < 5 ? best.d : nil
    }
}

/// Rolagem em qualquer direção: decide no segundo quadro se é vertical ou horizontal.
/// Na horizontal, gira os quadros 90° e reaproveita o algoritmo vertical.
struct DirectionalStitcher {
    enum Direction { case undecided, vertical, horizontal }

    private(set) var direction: Direction = .undecided
    private var vertical = ScrollStitcher()
    private var horizontal = ScrollStitcher()
    private var firstFrame: CGImage?

    var maxLength = 40_000

    var totalLength: Int {
        switch direction {
        case .horizontal: horizontal.totalHeight
        default: vertical.totalHeight
        }
    }

    var frameCount: Int { direction == .horizontal ? horizontal.frameCount : vertical.frameCount }

    mutating func add(_ image: CGImage) -> ScrollStitcher.AddResult {
        switch direction {
        case .vertical:
            return vertical.add(image)
        case .horizontal:
            guard let r = Self.rotate(image, clockwise: true) else { return .lost }
            return horizontal.add(r)
        case .undecided:
            guard let first = firstFrame else {
                firstFrame = image
                vertical.maxHeight = maxLength
                horizontal.maxHeight = maxLength
                return vertical.add(image)
            }
            var v = vertical
            let rv = v.add(image)
            if case .appended = rv {
                vertical = v
                direction = .vertical
                return rv
            }
            // Tenta na horizontal.
            if let r0 = Self.rotate(first, clockwise: true), let r1 = Self.rotate(image, clockwise: true) {
                var h = ScrollStitcher()
                h.maxHeight = maxLength
                _ = h.add(r0)
                let rh = h.add(r1)
                if case .appended = rh {
                    horizontal = h
                    direction = .horizontal
                    return rh
                }
            }
            return rv
        }
    }

    func render() -> CGImage? {
        switch direction {
        case .horizontal: horizontal.render().flatMap { Self.rotate($0, clockwise: false) }
        default: vertical.render()
        }
    }

    /// Prévia que cabe em `maxPixels` (largura × altura da imagem final), sem ampliar.
    func preview(fitting maxPixels: CGSize) -> CGImage? {
        switch direction {
        case .horizontal:
            let imgW = CGFloat(horizontal.totalHeight), imgH = CGFloat(horizontal.width)
            guard imgW > 0, imgH > 0 else { return nil }
            let s = min(maxPixels.width / imgW, maxPixels.height / imgH, 1)
            return horizontal.preview(scale: s).flatMap { Self.rotate($0, clockwise: false) }
        default:
            let imgW = CGFloat(vertical.width), imgH = CGFloat(vertical.totalHeight)
            guard imgW > 0, imgH > 0 else { return nil }
            let s = min(maxPixels.width / imgW, maxPixels.height / imgH, 1)
            return vertical.preview(scale: s)
        }
    }

    /// Gira 90°. `clockwise`: o que estava à direita passa para baixo.
    static func rotate(_ image: CGImage, clockwise: Bool) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: h, height: w, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Contexto com origem embaixo à esquerda.
        if clockwise {
            ctx.translateBy(x: 0, y: CGFloat(w))
            ctx.rotate(by: -.pi / 2)
        } else {
            ctx.translateBy(x: CGFloat(h), y: 0)
            ctx.rotate(by: .pi / 2)
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}
