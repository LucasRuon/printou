import AppKit
import UniformTypeIdentifiers

extension UTType {
    /// Projeto editável do Printou (imagem + anotações).
    static let printouProject = UTType(exportedAs: "app.printou.project", conformingTo: .data)
}

/// Arquivo `.printou`: a imagem original e tudo o que foi desenhado, para editar depois.
struct PrintouProject: Codable {
    struct Item: Codable {
        var kind: String
        var color: String
        var alpha: Double
        var width: Double
        var start: CGPoint
        var end: CGPoint
        var points: [CGPoint]
        var text: String
        var fontSize: Double
        var number: Int
        var imageData: Data?
    }

    var version = 1
    var image: Data // PNG
    var pixelScale: Double
    var items: [Item]
    var crop: CGRect
    var background: BackgroundPreset?
    var outputSize: CGSize?
    var counterStart: Int

    @MainActor
    init?(doc: EditorDocument) {
        guard let png = Output.encode(doc.base, format: .png, scale: doc.pixelScale) else { return nil }
        image = png
        pixelScale = doc.pixelScale
        items = doc.annotations.map { a in
            let c = NSColor(cgColor: a.color) ?? .red
            return Item(kind: a.kind.rawValue, color: c.hexString, alpha: c.alphaComponent, width: a.width,
                        start: a.start, end: a.end, points: a.points, text: a.text, fontSize: a.fontSize, number: a.number,
                        imageData: a.image.flatMap { Output.encode($0, format: .png, scale: 1) })
        }
        crop = doc.cropRect
        background = doc.background?.preset(named: "")
        outputSize = doc.outputSize
        counterStart = doc.counterStart
    }

    func write(to url: URL) throws {
        let data = try JSONEncoder().encode(self)
        try data.write(to: url, options: .atomic)
    }

    static func read(from url: URL) throws -> PrintouProject {
        try JSONDecoder().decode(PrintouProject.self, from: Data(contentsOf: url))
    }

    /// Recria o documento do editor.
    @MainActor
    func makeDocument() -> EditorDocument? {
        guard let src = CGImageSourceCreateWithData(image as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let doc = EditorDocument(image: cg, pixelScale: pixelScale)
        doc.annotations = items.compactMap { i in
            guard let kind = AnnotationTool(rawValue: i.kind) else { return nil }
            let color = (NSColor(hex: i.color) ?? .red).withAlphaComponent(i.alpha).cgColor
            let img = i.imageData.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            return Annotation(kind: kind, color: color, width: i.width, start: i.start, end: i.end, points: i.points,
                              text: i.text, fontSize: i.fontSize, number: i.number, image: img)
        }
        doc.cropRect = crop
        doc.background = background.map(EditorBackground.init)
        doc.outputSize = outputSize
        doc.counterStart = counterStart
        doc.savedChangeCount = doc.changeCount
        return doc
    }
}
