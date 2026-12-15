import AppKit
import Vision

/// OCR e leitura de QR code com o Vision, em português e inglês.
enum TextRecognizer {
    struct Result {
        var text: String
        var codes: [String]
        var combined: String { (codes + (text.isEmpty ? [] : [text])).joined(separator: "\n\n") }
    }

    static func recognize(_ image: CGImage, language: OCRLanguage = .auto) async throws -> Result {
        try await Task.detached(priority: .userInitiated) { try recognizeSync(image, language: language) }.value
    }

    static func recognizeSync(_ image: CGImage, language: OCRLanguage = .auto) throws -> Result {
        do {
            let textRequest = VNRecognizeTextRequest()
            textRequest.recognitionLevel = .accurate
            textRequest.usesLanguageCorrection = true
            if language == .auto {
                textRequest.recognitionLanguages = ["pt-BR", "en-US"]
                textRequest.automaticallyDetectsLanguage = true
            } else {
                textRequest.recognitionLanguages = [language.rawValue]
                textRequest.automaticallyDetectsLanguage = false
            }
            let barcodeRequest = VNDetectBarcodesRequest()

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try handler.perform([textRequest, barcodeRequest])

            let lines = (textRequest.results ?? [])
                .compactMap { obs -> (CGRect, String)? in
                    guard let s = obs.topCandidates(1).first?.string else { return nil }
                    return (obs.boundingBox, s)
                }
            let text = joinLines(lines)
            let codes = (barcodeRequest.results ?? []).compactMap(\.payloadStringValue)
            var unique: [String] = []
            for c in codes where !unique.contains(c) { unique.append(c) }
            return Result(text: text, codes: unique)
        }
    }

    /// Junta as linhas em ordem de leitura. Linhas na mesma altura viram uma só, separadas por espaço.
    static func joinLines(_ items: [(CGRect, String)]) -> String {
        // No Vision, Y cresce para cima: ordenar do maior Y para o menor.
        let sorted = items.sorted { a, b in
            if abs(a.0.midY - b.0.midY) < min(a.0.height, b.0.height) * 0.5 { return a.0.minX < b.0.minX }
            return a.0.midY > b.0.midY
        }
        var lines: [[(CGRect, String)]] = []
        for item in sorted {
            if let last = lines.last?.last, abs(last.0.midY - item.0.midY) < min(last.0.height, item.0.height) * 0.5 {
                lines[lines.count - 1].append(item)
            } else {
                lines.append([item])
            }
        }
        return lines.map { $0.map(\.1).joined(separator: " ") }.joined(separator: "\n")
    }

    @MainActor
    static func recognizeAndCopy(_ image: CGImage, keepLineBreaks: Bool) async {
        do {
            let result = try await recognize(image, language: Settings.shared.ocrLanguage)
            var output = result.combined
            if !keepLineBreaks {
                output = output.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
            }
            guard !output.isEmpty else {
                HUD.show("Nenhum texto encontrado", symbol: "text.magnifyingglass")
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(output, forType: .string)
            Sound.shutter()
            let preview = output.count > 80 ? String(output.prefix(80)) + "…" : output
            // Link no texto (ou QR code com link): oferece abrir.
            if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
               let link = detector.firstMatch(in: output, range: NSRange(output.startIndex..., in: output))?.url,
               ["http", "https"].contains(link.scheme?.lowercased() ?? "") {
                Sound.shutter()
                HUD.show("Texto copiado · link: \(link.host ?? link.absoluteString)", symbol: "link", duration: 5,
                         action: ("Abrir link", { NSWorkspace.shared.open(link) }))
                return
            }
            HUD.show(result.codes.isEmpty ? "Texto copiado: \(preview)" : "QR code copiado: \(preview)",
                     symbol: "doc.on.clipboard.fill", duration: 2.5)
        } catch {
            HUD.error("Falha no OCR: \(error.localizedDescription)")
        }
    }
}
