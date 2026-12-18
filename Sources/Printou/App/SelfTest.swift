import AppKit
import Carbon.HIToolbox
import AVFoundation
import ImageIO

/// Testes que rodam sem interface e sem permissão de gravação de tela: `Printou --selftest <pasta>`.
@MainActor
enum SelfTest {
    private static var failures = 0

    static func run(outputDir: URL) -> Int32 {
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        print("Printou selftest → \(outputDir.path)")
        testCaptureScene()
        if CommandLine.arguments.contains("--capture-only") { return failures == 0 ? 0 : 1 }
        testEditorDirty()
        testStitcher(outputDir, stickyHeader: false)
        testStitcher(outputDir, stickyHeader: true)
        testStitcherRejectsUnrelated()
        testHorizontalStitcher(outputDir)
        testRenderer(outputDir)
        testOCR()
        testEncodeDPI()
        testHotkeyNames()
        testKeystrokes()
        testTimeline()
        testWelcome()
        testBrandMark(outputDir)
        testVideo(outputDir)
        testSelectionDrawing()
        testParallelPhotos()
        testSettings()
        print(failures == 0 ? "RESULTADO: tudo passou" : "RESULTADO: \(failures) falha(s)")
        return failures == 0 ? 0 : 1
    }

    private static func check(_ ok: Bool, _ name: String, _ detail: String = "") {
        print("\(ok ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : " — \(detail)")")
        if !ok { failures += 1 }
    }

    /// C14: a etapa de fotos do seletor, com monitores simulados no lugar do ScreenCaptureKit.
    private static func testParallelPhotos() {
        let monitors = ["monitor 1", "monitor 2"]
        /// Fotos simuladas: cada monitor leva `delays[i]` ms.
        func run(_ delays: [Int]) -> (outcome: (photos: [String], ms: Double)?, failure: String) {
            let sema = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var outcome: (photos: [String], ms: Double)?
            nonisolated(unsafe) var failure = ""
            let pairs = Array(zip(monitors, delays))
            Task.detached {
                defer { sema.signal() }
                let start = ProcessInfo.processInfo.systemUptime
                do {
                    let photos = try await ScreenCapture.concurrently(pairs.map { $0.0 + "|" + String($0.1) }) { item in
                        let parts = item.split(separator: "|")
                        try await Task.sleep(for: .milliseconds(Int(parts[1])!))
                        return "foto do \(parts[0])"
                    }
                    outcome = (photos, (ProcessInfo.processInfo.systemUptime - start) * 1000)
                } catch { failure = error.localizedDescription }
            }
            sema.wait()
            return (outcome, failure)
        }
        let expected = monitors.map { "foto do \($0)" }
        let equal = run([150, 150])
        // O primeiro monitor termina por último: juntar na ordem de chegada trocaria as fotos.
        let reversed = run([200, 50])
        let ok = (equal.outcome.map { $0.ms < 250 && $0.photos == expected } ?? false)
            && (reversed.outcome.map { $0.photos == expected } ?? false)
        check(ok, "seletor: fotos dos monitores em paralelo",
              (equal.outcome.map { String(format: "%.0f ms, %@", $0.ms, $0.photos.joined(separator: ", ")) } ?? equal.failure)
              + " · invertido: " + (reversed.outcome.map { $0.photos.joined(separator: ", ") } ?? reversed.failure))
    }

    /// C9–C11: imagens sintéticas, sem janela, captura de tela ou eventos globais.
    private static func testSelectionDrawing() {
        let names = ["seletor: sem linhas, lupa e coordenadas",
                     "seletor: mover o mouse não muda a tela",
                     "seletor: ajustes antigos ligados não desenham nada"]
        guard let screen = NSScreen.screens.first,
              let background = makeTopLeftContext(width: Int(screen.frame.width * screen.backingScaleFactor),
                                                  height: Int(screen.frame.height * screen.backingScaleFactor)) else {
            names.forEach { check(false, $0, "tela ou bitmap indisponível") }
            return
        }
        background.setFillColor(CGColor(gray: 0.5, alpha: 1))
        background.fill(CGRect(x: 0, y: 0, width: background.width, height: background.height))
        guard let image = background.makeImage() else {
            names.forEach { check(false, $0, "imagem indisponível") }
            return
        }
        let snap = ScreenSnapshot(screen: screen, image: image)
        let bounds = CGRect(origin: .zero, size: screen.frame.size)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        func view(_ purpose: SelectionPurpose) -> SelectionView {
            let session = SelectionSession(snapshots: [snap], windows: [], purpose: purpose,
                                           startInWindowMode: false)
            let v = SelectionView(snapshot: snap, session: session)
            v.frame = bounds
            return v
        }
        func event(_ type: NSEvent.EventType, _ p: CGPoint, _ v: SelectionView) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: [],
                               timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
        }
        // Desenha a própria view num contexto de bitmap, com origem no topo como na tela.
        func render(_ v: SelectionView?, dim: CGFloat = 0.08) -> [UInt8]? {
            guard let ctx = makeTopLeftContext(width: image.width, height: image.height) else { return nil }
            ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            ctx.scaleBy(x: snap.scale, y: snap.scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            if let v { v.draw(bounds) }
            else {
                ctx.setFillColor(NSColor.black.withAlphaComponent(dim).cgColor)
                ctx.fill(bounds)
            }
            NSGraphicsContext.restoreGraphicsState()
            guard let data = ctx.data else { return nil }
            let bytes = data.assumingMemoryBound(to: UInt8.self)
            // A linha 0 da memória é o topo da imagem, como a coordenada y da view; tira o padding do bitmap.
            var pixels = [UInt8]()
            pixels.reserveCapacity(image.width * image.height * 4)
            for y in 0..<image.height {
                let row = bytes.advanced(by: y * ctx.bytesPerRow)
                pixels.append(contentsOf: UnsafeBufferPointer(start: row, count: image.width * 4))
            }
            return pixels
        }
        let purposes: [SelectionPurpose] = [.screenshot, .text(lineBreaks: nil), .record, .scrolling, .allInOne]
        let uniform = render(nil)
        let outside = render(nil, dim: 0.42)
        var c9 = uniform != nil && outside != nil
        var c10 = true
        var c10Detail = ""
        var baseline: [UInt8]?
        for purpose in purposes {
            let v = view(purpose)
            v.mouseMoved(with: event(.mouseMoved, center, v))
            let before = render(v)
            c9 = c9 && before != nil && before == uniform
            if purpose == .screenshot { baseline = before }
            // `needsDisplay` não serve de medida (sem janela lê sempre `false`; numa janela, fica `true`): conta os pedidos.
            let counted = v.redrawRequests
            v.needsDisplay = true
            let measurable = v.redrawRequests == counted + 1 // o contador vê um pedido
            let beforeMove = v.redrawRequests
            v.mouseMoved(with: event(.mouseMoved, CGPoint(x: center.x - 90, y: center.y - 70), v))
            let redraws = v.redrawRequests != beforeMove
            if !measurable || redraws { c10Detail = "\(purpose): pedido lido=\(measurable), redesenho ao mover=\(redraws)" }
            c10 = c10 && measurable && !redraws && render(v) == before
            let selection = CGRect(x: center.x - 200, y: center.y - 150, width: 200, height: 150)
            v.mouseDown(with: event(.leftMouseDown, selection.origin, v))
            v.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: selection.maxX, y: selection.maxY), v))
            guard let dragging = render(v), let outside, let uniform else { c9 = false; continue }
            // Somente seleção + borda e rótulo de tamanho podem diferir do escurecimento.
            let border = selection.insetBy(dx: -2, dy: -2)
            let label = CGRect(x: selection.maxX + 8, y: selection.maxY + 8, width: 110, height: 26)
            var labelChanged = false
            var interiorChanged = false
            for y in 0..<image.height {
                for x in 0..<image.width {
                    let point = CGPoint(x: (CGFloat(x) + 0.5) / snap.scale,
                                        y: (CGFloat(y) + 0.5) / snap.scale)
                    let offset = (y * image.width + x) * 4
                    let equalOutside = dragging[offset..<offset + 4].elementsEqual(outside[offset..<offset + 4])
                    if !border.contains(point) && !label.contains(point) && !equalOutside { c9 = false }
                    if label.contains(point) && !equalOutside { labelChanged = true }
                    if selection.insetBy(dx: 2, dy: 2).contains(point), !equalOutside { interiorChanged = true }
                }
            }
            let expectedLabel = "\(Int((selection.width * snap.scale).rounded())) × \(Int((selection.height * snap.scale).rounded()))"
            c9 = c9 && labelChanged && interiorChanged && dragging != uniform && v.sizeLabel == expectedLabel
        }
        check(c9, names[0])
        check(c10, names[1], c10Detail)
        let defaults = UserDefaults.standard
        let keys = ["crosshair", "magnifier", "showCoordinates"]
        let previous = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) {
                if let value { defaults.set(value, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }
        keys.forEach { defaults.set(true, forKey: $0) }
        let legacy = view(.screenshot)
        legacy.mouseMoved(with: event(.mouseMoved, center, legacy))
        check(baseline != nil && render(legacy) == baseline, names[2])
    }

    private static func testEditorDirty() {
        let image = makeTopLeftContext(width: 100, height: 80)!.makeImage()!
        func document() -> EditorDocument { EditorDocument(image: image, pixelScale: 1) }
        let a = Annotation(kind: .spotlight, color: CGColor(gray: 0, alpha: 1), width: 4,
                           start: CGPoint(x: 10, y: 10), end: CGPoint(x: 30, y: 30))
        var results: [Bool] = []
        let opening = document()
        results.append(!opening.isDirty)
        opening.add(a)
        results.append(opening.isDirty)
        opening.undo()
        results.append(!opening.isDirty)
        opening.add(a)
        opening.add(a)
        opening.undo()
        results.append(opening.isDirty)
        opening.undo()
        results.append(!opening.isDirty)
        opening.redo()
        results.append(opening.isDirty)
        let deletion = document()
        deletion.add(a)
        deletion.selectedID = a.id
        deletion.deleteSelected()
        results.append(!deletion.isDirty && deletion.annotations.isEmpty)
        check(results.allSatisfy { $0 }, "alterado: compara com a abertura")

        let saved = document()
        saved.add(a)
        saved.markSaved()
        results = [!saved.isDirty]
        saved.add(a)
        results.append(saved.isDirty)
        saved.undo()
        results.append(!saved.isDirty)
        saved.undo()
        results.append(saved.isDirty)
        saved.redo()
        results.append(!saved.isDirty)
        check(results.allSatisfy { $0 }, "alterado: compara com a última gravação")

        let content = document()
        content.background = EditorBackground()
        results = [content.isDirty]
        content.background = nil
        results.append(!content.isDirty)
        content.checkpoint()
        content.cropRect = CGRect(x: 10, y: 10, width: 50, height: 40)
        results.append(content.isDirty)
        content.resetCrop()
        results.append(!content.isDirty)
        content.outputSize = CGSize(width: 50, height: 40)
        results.append(content.isDirty)
        content.outputSize = nil
        results.append(!content.isDirty)
        content.resizeOutput(to: CGSize(width: 50, height: 40))
        results.append(content.isDirty && content.outputSize == CGSize(width: 50, height: 40))
        content.resizeOutput(to: CGSize(width: 100, height: 80)) // aplicar o tamanho original
        results.append(!content.isDirty && content.outputSize == nil)
        check(results.allSatisfy { $0 }, "alterado: fundo, corte e tamanho")

        let expanded = document()
        let originalSize = expanded.base.pixelSize
        expanded.add(a)
        expanded.expandCanvas(toInclude: CGRect(x: -20, y: -10, width: 160, height: 120))
        results = [expanded.isDirty, expanded.base.pixelSize != originalSize]
        expanded.undo()
        results.append(!expanded.isDirty && expanded.base.pixelSize == originalSize && expanded.base === image)
        // Com corte, crescer para a direita só troca a imagem base.
        let wider = document()
        wider.checkpoint()
        wider.cropRect = CGRect(x: 10, y: 10, width: 50, height: 40)
        wider.markSaved()
        wider.expandCanvas(toInclude: CGRect(x: 0, y: 0, width: 160, height: 80))
        results.append(wider.isDirty && wider.cropRect == CGRect(x: 10, y: 10, width: 50, height: 40))
        check(results.allSatisfy { $0 }, "alterado: tela que cresceu")

        let tools = document()
        tools.tool = .highlighter
        results = [!tools.isDirty]
        tools.zoom = 2
        results.append(!tools.isDirty)
        tools.color = CGColor(gray: 1, alpha: 1)
        results.append(!tools.isDirty)
        tools.lineWidth = 10
        results.append(!tools.isDirty)
        var plain = a
        plain.width = tools.pixelWidth // assim só a cor muda abaixo
        tools.add(plain)
        tools.markSaved()
        tools.selectedID = a.id
        results.append(!tools.isDirty)
        tools.color = CGColor(red: 0, green: 1, blue: 0, alpha: 1)
        results.append(tools.isDirty && tools.annotations[0].width == plain.width)
        check(results.allSatisfy { $0 }, "alterado: o que não conta")

        // Cada campo que muda o desenho conta sozinho.
        let edits: [(String, (inout Annotation) -> Void)] = [
            ("tipo", { $0.kind = .blur }), ("cor", { $0.color = CGColor(red: 0, green: 1, blue: 0, alpha: 1) }), ("espessura", { $0.width += 1 }),
            ("início", { $0.start.x += 1 }), ("fim", { $0.end.y += 1 }), ("pontos", { $0.points = [CGPoint(x: 1, y: 1)] }),
            ("texto", { $0.text = "oi" }), ("fonte", { $0.fontSize += 1 }), ("número", { $0.number += 1 }),
            ("imagem", { $0.image = makeTopLeftContext(width: 4, height: 4)?.makeImage() }),
        ]
        let missed = edits.filter { edit in
            let doc = document()
            doc.add(a)
            doc.markSaved()
            edit.1(&doc.annotations[0])
            return !doc.isDirty
        }.map(\.0)
        check(missed.isEmpty, "alterado: cada campo do objeto", missed.joined(separator: ", "))

        let projectDoc = document()
        projectDoc.add(a)
        projectDoc.cropRect = CGRect(x: 5, y: 5, width: 60, height: 40)
        projectDoc.background = EditorBackground()
        projectDoc.outputSize = CGSize(width: 120, height: 80)
        if let project = PrintouProject(doc: projectDoc), let reopened = project.makeDocument() {
            results = [!reopened.isDirty, reopened.annotations.count == 1,
                       reopened.cropRect == projectDoc.cropRect, reopened.background == projectDoc.background,
                       reopened.outputSize == projectDoc.outputSize]
            reopened.add(a)
            results.append(reopened.isDirty)
            reopened.undo()
            results.append(!reopened.isDirty)
            check(results.allSatisfy { $0 }, "alterado: projeto reaberto")
        } else {
            check(false, "alterado: projeto reaberto")
        }
    }

    private static func testCaptureScene() {
        let controls: Set<CGWindowID> = [30, 31, 32]
        let ids: [CGWindowID] = [10, 11, 12, 30, 31, 32]
        check(ScreenCapture.exclusions(in: ids, controls: [], id: \.self) == [] &&
              ScreenCapture.exclusions(in: Array(ids.dropLast()), controls: controls, id: \.self) == nil &&
              ScreenCapture.exclusions(in: ids, controls: controls, id: \.self) == [30, 31, 32],
              "cena: apenas controles excluídos")
        var failures = ScrollingCaptureSession.ReadFailures()
        let stop = [false, false, false, false, true, false, false, false, false, false].map {
            failures.shouldStop(afterSuccess: $0)
        }
        check(stop == Array(repeating: false, count: 9) + [true], "rolagem: limite de falhas")

        let left = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let panel = CGRect(x: -100, y: 20, width: 180, height: 60)
        func window(_ id: CGWindowID, _ layer: Int, _ bounds: CGRect) -> [String: Any] {
            [kCGWindowNumber as String: id, kCGWindowLayer as String: layer,
             kCGWindowOwnerPID as String: ProcessInfo.processInfo.processIdentifier,
             kCGWindowBounds as String: bounds.dictionaryRepresentation]
        }
        let bar = NSWindow.Level.statusBar.rawValue
        let scene = [window(1, bar, panel), window(2, 0, left)]
        let targets = ScreenCapture.windowTargets(scene, applications: [1: "example.shelf", 2: "app.printou.Printou"])
        check(targets.count == 2 && targets.last?.id == 2 && targets.last?.isPanel == false, "alvo: janela própria")
        let floating = ScreenCapture.windowTargets([window(7, NSWindow.Level.floating.rawValue, left)],
                                                   applications: [7: "app.printou.Printou"], titled: [7])
        check(floating.first?.isPanel == false, "alvo: editor flutuante isolado")
        let front = WindowInfo.frontmost(in: targets, at: CGPoint(x: -80, y: 40))
        check(front?.id == 1 && front?.isPanel == true && front?.title == "", "alvo: painel da frente")
        let local = front?.visibleRect(on: left)
        let system = [window(3, -1, left), window(4, 0, left), window(5, NSWindow.Level.mainMenu.rawValue, left),
                      window(6, 0, left)]
        check(ScreenCapture.windowTargets(system, applications: [3: "desktop", 4: "com.apple.dock", 5: "bar"]).isEmpty,
              "alvo: sem destaque")

        let frame = CGRect(x: -8, y: 0, width: 8, height: 6)
        let rect = CGRect(x: 1, y: 2, width: 3, height: 2)
        let ctx = makeTopLeftContext(width: 16, height: 12)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 0.5))
        ctx.fill(rect.scaled(2))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 2, y: 4, width: 1, height: 2))
        let initial = ctx.makeImage()!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 4, y: 4, width: 2, height: 2))
        let withCursor = ctx.makeImage()!
        let cursor = CaptureCursor(position: CGPoint(x: -5, y: 3), hotSpot: CGPoint(x: 1, y: 1), size: CGSize(width: 1, height: 1),
                                   image: withCursor.cropping(to: CGRect(x: 4, y: 4, width: 2, height: 2))!)
        ctx.clear(CGRect(x: 0, y: 0, width: 16, height: 12))
        let later = ctx.makeImage()!
        let settings = Settings.shared
        let oldPresets = settings.backgroundPresets, oldAuto = settings.autoBackgroundPreset
        settings.backgroundPresets = [EditorBackground(padding: 10, shadow: false).preset(named: "Teste")]
        settings.autoBackgroundPreset = "Teste"
        let plain = ImagePostProcess.apply(initial, scale: 1, skipBackground: true).0
        let framed = ImagePostProcess.apply(initial, scale: 1, skipBackground: false).0
        settings.backgroundPresets = oldPresets
        settings.autoBackgroundPreset = oldAuto
        check(plain.pixelSize == initial.pixelSize && framed.width == 36 && framed.height == 32, "cena: Shift ignora preset")
        let sema = DispatchSemaphore(value: 0)
        var report: [(Bool, String)] = []
        Task.detached {
            defer { sema.signal() }
            var reads: [CGRect?] = []
            func select(_ freeze: Bool, _ area: CGRect?, _ pointer: CaptureCursor?, _ screen: CGRect) async throws -> CGImage {
                try await ScreenCapture.selectionImage(initial: initial, frame: screen, freeze: freeze, rect: area, cursor: pointer) { region in
                    reads.append(region)
                    return later
                }
            }
            func rgba(_ image: CGImage) -> Data {
                let bitmap = makeTopLeftContext(width: image.width, height: image.height)!
                bitmap.setBlendMode(.copy)
                bitmap.draw(image, in: CGRect(origin: .zero, size: image.pixelSize))
                return Data(bytes: bitmap.data!, count: bitmap.bytesPerRow * image.height)
            }
            do {
                let whole = try await select(true, nil, nil, frame)
                report.append((whole === initial && reads.isEmpty, "cena: tela congelada sem releitura"))
                let crop = try await select(true, rect, cursor, frame)
                let expected = initial.cropping(to: rect.scaled(2))!
                report.append((crop.width == 6 && crop.height == 4 && rgba(crop) == rgba(expected) && reads.isEmpty,
                               "cena: pixels do recorte inicial"))
                let screen = makeTopLeftContext(width: 2880, height: 1800)!
                screen.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
                screen.fill(CGRect(x: 2680, y: 40, width: 200, height: 120))
                screen.clear(CGRect(x: 2680, y: 40, width: 3, height: 2))
                let photo = screen.makeImage()!
                let panelImage = try await ScreenCapture.selectionImage(initial: photo, frame: left, freeze: true,
                                                                         rect: local, cursor: cursor) { _ in
                    throw CaptureError.windowNotFound
                }
                let panelPixels = photo.cropping(to: CGRect(x: 2680, y: 40, width: 200, height: 120))!
                report.append((panelImage.width == 200 && panelImage.height == 120 && rgba(panelImage) == rgba(panelPixels),
                               "alvo: interseção 200x120"))
                report.append((panelImage.bytesPerRow < photo.bytesPerRow && panelImage.dataProvider !== photo.dataProvider &&
                               panelImage.colorSpace == photo.colorSpace, "cena: recorte independente"))
                let a = try await select(true, nil, cursor, frame)
                let b = try await select(true, nil, cursor, frame.offsetBy(dx: 8, dy: 0))
                report.append((rgba(a) == rgba(withCursor) && b === initial && reads.isEmpty, "cena: cursor na origem"))
                let live = try await select(false, nil, nil, frame)
                let liveArea = try await select(false, rect, nil, frame)
                report.append((live === later && liveArea === later && reads == [nil, rect], "cena: leitura ao vivo"))
            } catch { report.append((false, error.localizedDescription)) }
        }
        sema.wait()
        for (ok, name) in report { check(ok, name) }
    }

    // MARK: Imagens sintéticas

    /// Página alta parecida com um site: linhas de "texto", blocos coloridos e cabeçalho fixo opcional.
    private static func syntheticPage(width: Int, height: Int) -> CGImage {
        let ctx = makeTopLeftContext(width: width, height: height)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var rng = SystemRandomNumberGenerator()
        var y = 20
        var line = 0
        while y < height - 30 {
            if line % 7 == 0 {
                ctx.setFillColor(CGColor(red: .random(in: 0.2...0.9, using: &rng), green: .random(in: 0.2...0.9, using: &rng),
                                         blue: .random(in: 0.2...0.9, using: &rng), alpha: 1))
                ctx.fill(CGRect(x: Int.random(in: 10...200, using: &rng), y: y, width: Int.random(in: 120...500, using: &rng), height: 60))
                y += 80
            } else {
                let str = NSAttributedString(string: "Linha \(line) — o rato roeu a roupa do rei de Roma \(Int.random(in: 0...99999, using: &rng))",
                                             attributes: [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.black])
                AnnotationRenderer.withNSContext(ctx) { str.draw(at: CGPoint(x: 24 + (line % 5) * 13, y: y)) }
                y += 34
            }
            line += 1
        }
        return ctx.makeImage()!
    }

    private static func frame(of page: CGImage, offset: Int, height: Int, header: CGImage?) -> CGImage {
        let crop = page.cropping(to: CGRect(x: 0, y: offset, width: page.width, height: height))!
        guard let header else { return crop }
        let ctx = makeTopLeftContext(width: page.width, height: height)!
        drawImageTopLeft(crop, in: CGRect(x: 0, y: 0, width: page.width, height: height), ctx: ctx)
        drawImageTopLeft(header, in: CGRect(x: 0, y: 0, width: header.width, height: header.height), ctx: ctx)
        return ctx.makeImage()!
    }

    nonisolated private static func meanDifference(_ a: CGImage, _ b: CGImage) -> Double {
        let sa = ScrollStitcher.signature(a), sb = ScrollStitcher.signature(b)
        guard sa.count == sb.count else { return .infinity }
        var sum: Double = 0
        for i in 0..<sa.count { sum += Double(abs(sa[i] - sb[i])) }
        return sum / Double(sa.count)
    }

    // MARK: Testes

    private static func testStitcher(_ dir: URL, stickyHeader: Bool) {
        let name = stickyHeader ? "rolagem com cabeçalho fixo" : "rolagem"
        let page = syntheticPage(width: 900, height: 4200)
        let frameHeight = 1000
        var header: CGImage?
        if stickyHeader {
            let ctx = makeTopLeftContext(width: 900, height: 90)!
            ctx.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.5, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 900, height: 90))
            let str = NSAttributedString(string: "Cabeçalho fixo do site", attributes: [.font: NSFont.boldSystemFont(ofSize: 30), .foregroundColor: NSColor.white])
            AnnotationRenderer.withNSContext(ctx) { str.draw(at: CGPoint(x: 20, y: 25)) }
            header = ctx.makeImage()
        }
        // Passos irregulares, como uma rolagem real (inclui um quadro parado).
        let offsets = [0, 0, 140, 390, 410, 690, 1080, 1460, 1800, 2210, 2600, 2950, 3200]
        var stitcher = ScrollStitcher()
        var results: [ScrollStitcher.AddResult] = []
        for o in offsets {
            results.append(stitcher.add(frame(of: page, offset: o, height: frameHeight, header: header)))
        }
        let expectedHeight = frameHeight + offsets.last!
        check(stitcher.totalHeight == expectedHeight, "\(name): altura", "esperado \(expectedHeight), obtido \(stitcher.totalHeight); passos \(results)")
        if !stickyHeader {
            var directional = DirectionalStitcher()
            for o in offsets { _ = directional.add(frame(of: page, offset: o, height: frameHeight, header: header)) }
            let prev = directional.preview(fitting: CGSize(width: 440, height: 840))
            let s = min(440.0 / 900, 840.0 / Double(expectedHeight), 1)
            check(prev != nil && abs(prev!.width - Int((900 * s).rounded())) <= 1 && abs(prev!.height - Int((Double(expectedHeight) * s).rounded())) <= 1,
                  "rolagem: prévia ao vivo cabe na caixa", "\(prev?.width ?? 0)×\(prev?.height ?? 0)")
            if let prev { try? Output.write(prev, scale: 2, to: dir.appendingPathComponent("rolagem-previa.png")) }
        }
        guard let out = stitcher.render() else { check(false, "\(name): render"); return }
        try? Output.write(out, scale: 1, to: dir.appendingPathComponent(stickyHeader ? "rolagem-cabecalho.png" : "rolagem.png"))
        if !stickyHeader, out.height == expectedHeight {
            let original = page.cropping(to: CGRect(x: 0, y: 0, width: 900, height: expectedHeight))!
            let diff = meanDifference(out, original)
            check(diff < 0.5, "\(name): conteúdo igual ao original", String(format: "diferença média %.3f", diff))
        }
    }

    private static func testHorizontalStitcher(_ dir: URL) {
        // Página larga: gira a página sintética para virar "horizontal".
        guard let tall = Optional(syntheticPage(width: 700, height: 3000)),
              let wide = DirectionalStitcher.rotate(tall, clockwise: false) else { check(false, "rolagem horizontal: preparo"); return }
        let frameW = 900
        let offsets = [0, 160, 420, 760, 1100, 1500, 1900, 2100]
        var st = DirectionalStitcher()
        for o in offsets {
            if let f = wide.cropping(to: CGRect(x: o, y: 0, width: frameW, height: wide.height)) { _ = st.add(f) }
        }
        let out = st.render()
        try? out.map { try Output.write($0, scale: 1, to: dir.appendingPathComponent("rolagem-horizontal.png")) }
        check(st.direction == .horizontal && out?.width == frameW + offsets.last!, "rolagem horizontal",
              "\(st.direction) \(out?.width ?? 0)×\(out?.height ?? 0)")
    }

    private static func testStitcherRejectsUnrelated() {
        var stitcher = ScrollStitcher()
        _ = stitcher.add(syntheticPage(width: 600, height: 700))
        let r = stitcher.add(syntheticPage(width: 600, height: 700))
        check(r == .lost || r == .unchanged, "rolagem: quadro sem relação não é colado", "\(r)")
    }

    private static func testRenderer(_ dir: URL) {
        let base = syntheticPage(width: 1200, height: 800)
        let doc = EditorDocument(image: base, pixelScale: 2)
        let red = NSColor.systemRed.cgColor
        let kinds: [Annotation] = [
            Annotation(kind: .arrow, color: red, width: 8, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 400, y: 260)),
            Annotation(kind: .line, color: NSColor.systemBlue.cgColor, width: 6, start: CGPoint(x: 100, y: 400), end: CGPoint(x: 500, y: 420)),
            Annotation(kind: .rectangle, color: red, width: 8, start: CGPoint(x: 600, y: 80), end: CGPoint(x: 900, y: 260)),
            Annotation(kind: .ellipse, color: NSColor.systemGreen.cgColor, width: 8, start: CGPoint(x: 620, y: 300), end: CGPoint(x: 880, y: 460)),
            Annotation(kind: .filledRectangle, color: NSColor.black.cgColor, width: 8, start: CGPoint(x: 950, y: 80), end: CGPoint(x: 1150, y: 140)),
            Annotation(kind: .pen, color: NSColor.systemPurple.cgColor, width: 6, start: .zero, end: .zero,
                       points: stride(from: 0, to: 300, by: 10).map { CGPoint(x: 100 + Double($0), y: 600 + sin(Double($0) / 30) * 40) }),
            Annotation(kind: .highlighter, color: NSColor.systemYellow.cgColor, width: 8, start: .zero, end: .zero,
                       points: [CGPoint(x: 500, y: 560), CGPoint(x: 900, y: 560)]),
            Annotation(kind: .text, color: red, width: 8, start: CGPoint(x: 520, y: 640), end: .zero, text: "Olá, Printou!", fontSize: 48),
            Annotation(kind: .counter, color: red, width: 8, start: CGPoint(x: 1000, y: 300), end: .zero, number: 1),
            Annotation(kind: .counter, color: red, width: 8, start: CGPoint(x: 1080, y: 300), end: .zero, number: 2),
            Annotation(kind: .pixelate, color: red, width: 8, start: CGPoint(x: 950, y: 500), end: CGPoint(x: 1150, y: 600)),
            Annotation(kind: .blur, color: red, width: 8, start: CGPoint(x: 950, y: 620), end: CGPoint(x: 1150, y: 760)),
            Annotation(kind: .spotlight, color: red, width: 8, start: CGPoint(x: 80, y: 80), end: CGPoint(x: 520, y: 300)),
        ]
        for a in kinds { doc.add(a) }
        check(doc.nextCounter == 3, "editor: próximo número do contador")
        check(doc.canUndo, "editor: desfazer disponível")
        doc.undo()
        check(doc.annotations.count == kinds.count - 1, "editor: desfazer remove o último")
        doc.redo()
        check(doc.annotations.count == kinds.count, "editor: refazer recoloca")

        guard let full = doc.render() else { check(false, "editor: render"); return }
        check(full.width == 1200 && full.height == 800, "editor: render no tamanho original")
        try? Output.write(full, scale: 2, to: dir.appendingPathComponent("anotacoes.png"))
        check(meanDifference(full, base) > 1, "editor: anotações alteram a imagem")

        doc.checkpoint()
        doc.cropRect = CGRect(x: 100, y: 50, width: 500, height: 300)
        let cropped = doc.render()
        check(cropped?.width == 500 && cropped?.height == 300, "editor: corte")
        doc.undo()
        check(!doc.isCropped, "editor: desfazer corte")

        doc.background = EditorBackground(style: .sunset, padding: 40, cornerRadius: 12, shadow: true)
        let framed = doc.render()
        check(framed?.width == 1200 + 160 && framed?.height == 800 + 160, "editor: ferramenta de fundo", "\(framed?.width ?? 0)×\(framed?.height ?? 0)")
        if let framed { try? Output.write(framed, scale: 2, to: dir.appendingPathComponent("fundo.png")) }
        doc.background = nil

        doc.selectedID = kinds[0].id
        doc.duplicateSelected()
        check(doc.annotations.count == kinds.count + 1 && doc.selectedID != kinds[0].id, "editor: duplicar objeto (⌘D)")
        doc.undo()
        let fresh = EditorDocument(image: base, pixelScale: 2)
        fresh.counterStart = 5
        check(fresh.nextCounter == 5, "editor: contador começa em 5")
        doc.outputSize = CGSize(width: 600, height: 400)
        let resized = doc.render()
        check(resized?.width == 600 && resized?.height == 400, "editor: redimensionar", "\(resized?.width ?? 0)×\(resized?.height ?? 0)")
        doc.outputSize = nil

        // Várias imagens: a tela cresce para caber a nova à direita; desfazer volta.
        let before = doc.fullRect.width
        doc.insertImage(syntheticPage(width: 400, height: 300), scale: 2)
        check(doc.fullRect.width > before + 380 && doc.annotations.last?.kind == .image, "editor: adicionar imagem ao lado (tela cresce)",
              "\(Int(before)) → \(Int(doc.fullRect.width))")
        if let combined = doc.render() { try? Output.write(combined, scale: 2, to: dir.appendingPathComponent("duas-imagens.png")) }
        doc.undo()
        check(doc.fullRect.width == before, "editor: desfazer a imagem adicionada")

        // Projeto editável: salvar e reabrir mantém as anotações.
        if let project = PrintouProject(doc: doc) {
            let url = dir.appendingPathComponent("teste.printou")
            try? project.write(to: url)
            let reopened = (try? PrintouProject.read(from: url))?.makeDocument()
            check(reopened?.annotations.count == doc.annotations.count && reopened?.annotations.first?.kind == .arrow,
                  "editor: projeto editável (.printou)", "\(reopened?.annotations.count ?? -1) objetos")
        } else {
            check(false, "editor: projeto editável (.printou)")
        }

        let arrow = kinds[0]
        check(arrow.hitTest(CGPoint(x: 250, y: 180), tolerance: 6), "editor: clique na seta seleciona")
        check(!arrow.hitTest(CGPoint(x: 250, y: 400), tolerance: 6), "editor: clique longe da seta não seleciona")
    }

    private static func testOCR() {
        let ctx = makeTopLeftContext(width: 1400, height: 300)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1400, height: 300))
        let lines = ["Captura de tela com o Printou", "Ação, atenção e coração: 2026"]
        for (i, l) in lines.enumerated() {
            let s = NSAttributedString(string: l, attributes: [.font: NSFont.systemFont(ofSize: 56), .foregroundColor: NSColor.black])
            AnnotationRenderer.withNSContext(ctx) { s.draw(at: CGPoint(x: 40, y: 40 + i * 110)) }
        }
        let image = ctx.makeImage()!
        do {
            let r = try TextRecognizer.recognizeSync(image)
            let ok = r.text.contains("Printou") && r.text.contains("atenção") && r.text.components(separatedBy: "\n").count == 2
            check(ok, "OCR em português", r.text.replacingOccurrences(of: "\n", with: " | "))
        } catch {
            check(false, "OCR em português", error.localizedDescription)
        }
    }

    private static func testEncodeDPI() {
        let image = syntheticPage(width: 200, height: 100)
        guard let data = Output.encode(image, format: .png, scale: 2),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            check(false, "PNG com DPI de Retina")
            return
        }
        let dpi = props[kCGImagePropertyDPIWidth] as? Double ?? 0
        check(abs(dpi - 144) < 1, "PNG com DPI de Retina", "DPI \(dpi)")
        let jpeg = Output.encode(image, format: .jpeg, scale: 1)
        check((jpeg?.count ?? 0) > 0, "JPEG")
    }

    private static func testHotkeyNames() {
        let hk = HotkeyAction.captureArea.defaultHotkey!
        check(hk.display == "⌃⇧4", "nome do atalho", hk.display)
        let ids = Set(HotkeyAction.allCases.map(\.carbonID))
        check(ids.count == HotkeyAction.allCases.count, "IDs de atalho únicos")
        let defaults = HotkeyAction.defaults.values.map(\.keyCode)
        check(Set(defaults).count == defaults.count, "atalhos padrão sem conflito")
        _ = kVK_ANSI_4
    }

    private static func testSettings() {
        let s = Settings.shared
        let old = s.fileNamePattern
        s.fileNamePattern = "Tela {data}"
        let name = Output.baseName(date: Date(timeIntervalSince1970: 0))
        check(name.hasPrefix("Tela 19"), "ajustes: padrão do nome do arquivo", name)
        s.fileNamePattern = old
        let oldFormat = s.imageFormat
        s.imageFormat = .heic
        check(UserDefaults.standard.string(forKey: "imageFormat") == "heic" && s.imageFormat == .heic, "ajustes: opção salva no UserDefaults")
        s.imageFormat = oldFormat
        let image = syntheticPage(width: 300, height: 200)
        check((Output.encode(image, format: .heic, scale: 2)?.count ?? 0) > 0, "HEIC")
        let oldBorder = s.addBorder, oldScale = s.scaleRetinaTo1x
        s.addBorder = true
        s.scaleRetinaTo1x = true
        let (processed, newScale) = ImagePostProcess.apply(image, scale: 2)
        check(processed.width == 150 && newScale == 1, "ajustes: reduzir Retina para 1x", "\(processed.width) px")
        s.addBorder = oldBorder
        s.scaleRetinaTo1x = oldScale

        let oldPresets = s.backgroundPresets, oldAuto = s.autoBackgroundPreset
        s.backgroundPresets = [BackgroundPreset(name: "Teste", style: .ocean, padding: 10, cornerRadius: 4, shadow: false)]
        s.autoBackgroundPreset = "Teste"
        let (auto, _) = ImagePostProcess.apply(image, scale: 1)
        check(auto.width == 320 && auto.height == 220, "ajustes: fundo automático em todas as capturas", "\(auto.width)×\(auto.height)")
        s.backgroundPresets = oldPresets
        s.autoBackgroundPreset = oldAuto
        check(NSColor(hex: "#FF8000")?.hexString == "#FF8000", "minhas cores: hex")
    }

    private static func key(_ code: Int, _ flags: CGEventFlags = []) -> KeystrokeFormatter.Stroke? {
        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true) else { return nil }
        e.flags = flags
        return KeystrokeFormatter.format(e)
    }

    private static func testKeystrokes() {
        let copy = key(kVK_ANSI_C, .maskCommand)
        check(copy?.text == "⌘C" && copy?.isShortcut == true, "teclas: ⌘C", copy?.text ?? "nil")
        let shot = key(kVK_ANSI_4, [.maskCommand, .maskShift])
        check(shot?.text == "⇧⌘4", "teclas: ⇧⌘4", shot?.text ?? "nil")
        let ret = key(kVK_Return)
        check(ret?.text == "↩", "teclas: Enter", ret?.text ?? "nil")
        let plain = key(kVK_ANSI_A)
        check(plain?.isShortcut == false && plain?.text.lowercased() == "a", "teclas: digitação comum", plain?.text ?? "nil")

        let model = InputOverlayModel()
        model.add(KeystrokeFormatter.Stroke(text: "o", isShortcut: false), mode: .shortcuts)
        check(!model.keysVisible, "teclas: modo 'só atalhos' ignora digitação")
        model.add(KeystrokeFormatter.Stroke(text: "o", isShortcut: false), mode: .all)
        model.add(KeystrokeFormatter.Stroke(text: "i", isShortcut: false), mode: .all)
        check(model.keys == "oi", "teclas: digitação acumula", model.keys)
        model.add(KeystrokeFormatter.Stroke(text: "⌘S", isShortcut: true), mode: .all)
        check(model.keys == "⌘S", "teclas: atalho substitui", model.keys)
    }

    /// Gera um vídeo de 2 s, corta um trecho, exporta sem áudio em 720p e gera GIF.
    private static func testBrandMark(_ dir: URL) {
        let icon = BrandMark.statusBarImage()
        check(icon.isTemplate && icon.size == NSSize(width: 18, height: 18), "ícone da barra de menus: é template de 18 pt")
        let px = 72 // 4x
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            check(false, "ícone da barra de menus: renderiza"); return
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        var inked = 0, centerInk = false
        for y in 0..<px { for x in 0..<px where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { inked += 1 } }
        centerInk = (rep.colorAt(x: px / 2, y: px / 2)?.alphaComponent ?? 0) > 0.5
        check(inked > 150 && inked < px * px / 3, "ícone da barra de menus: tem desenho (cantos e ponto)", "\(inked) px")
        check(centerInk, "ícone da barra de menus: o ponto do centro está lá")
        if let data = rep.representation(using: .png, properties: [:]) { try? data.write(to: dir.appendingPathComponent("icone-barra-de-menus.png")) }
    }

    private static func testWelcome() {
        let suite = UserDefaults(suiteName: "printou.selftest.welcome")!
        suite.removePersistentDomain(forName: "printou.selftest.welcome")
        check(Welcome.shouldShow(defaults: suite), "boas-vindas: aparece na primeira abertura")
        Welcome.markShown(defaults: suite)
        check(!Welcome.shouldShow(defaults: suite), "boas-vindas: não volta depois de vista")
        suite.removePersistentDomain(forName: "printou.selftest.welcome")
        let missing = Welcome.featuredShortcuts.filter { HotkeyAction.defaults[$0] == nil }
        check(missing.isEmpty, "boas-vindas: os atalhos em destaque têm tecla padrão", missing.map(\.rawValue).joined(separator: ", "))
    }

    private static func testTimeline() {
        var t = EditTimeline(duration: 10)
        check(!t.hasEdits && t.keptRanges() == [0...10], "cortes: começa com o vídeo inteiro")
        check(t.split(at: 0.05) == nil && t.split(at: 9.95) == nil, "cortes: recusa dividir colado na borda")
        let b = t.split(at: 3)!, _ = t.split(at: 6)
        check(t.pieces.count == 3 && t.pieces[1].start == 3 && t.pieces[1].end == 6, "cortes: dividir no cursor")
        t.toggleRemoved(id: t.pieces[1].id)
        check(t.keptRanges() == [0...3, 6...10], "cortes: remover o meio", "\(t.keptRanges())")
        check(t.piece(id: b)?.removed == true, "cortes: pedaço removido marcado")
        check(t.skipTarget(from: 4) == 6 && t.skipTarget(from: 2) == nil && t.skipTarget(from: 7) == nil, "cortes: pula só o removido")
        check(t.keptRanges(in: 1...8) == [1...3, 6...8], "cortes: respeita o corte de início e fim", "\(t.keptRanges(in: 1...8))")
        t.toggleRemoved(id: t.pieces[0].id)
        t.toggleRemoved(id: t.pieces[1].id)
        check(t.keptRanges() == [3...10] && t.skipTarget(from: 1) == 3, "cortes: remover vizinhos e restaurar")
        t.restoreAll()
        check(t.keptRanges() == [0...10], "cortes: restaurar tudo junta os vizinhos")
        t.reset()
        check(t.pieces.count == 1, "cortes: desfazer volta ao inteiro")

        // Zoom e eventos depois de remover 3–6 s.
        let kept: [ClosedRange<Double>] = [0...3, 6...10]
        let spanning = ZoomSegment(start: 2, end: 8)
        let inside = ZoomSegment(start: 4, end: 5)
        let after = ZoomSegment(start: 7, end: 9)
        let mapped = [spanning, inside, after].remapped(keeping: kept)
        let ok = mapped.count == 2 && mapped[0].id == spanning.id && mapped[0].start == 2 && mapped[0].end == 5
            && mapped[1].id == after.id && mapped[1].start == 4 && mapped[1].end == 6
        check(ok, "cortes: zoom atravessa o corte como um só, o removido some", mapped.map { String(format: "%.1f–%.1f", $0.start, $0.end) }.joined(separator: ", "))
        var ev = StudioEvents()
        ev.clicks = [.init(t: 1, x: 0.1, y: 0.1, right: false), .init(t: 4, x: 0.5, y: 0.5, right: false), .init(t: 7, x: 0.9, y: 0.9, right: false)]
        let evMapped = ev.remapped(keeping: kept)
        check(evMapped.clicks.map(\.t) == [1, 4], "cortes: cliques seguem o novo tempo", "\(evMapped.clicks.map(\.t))")
    }

    private static func testVideo(_ dir: URL) {
        let source = dir.appendingPathComponent("video-teste.mp4")
        let trimmed = dir.appendingPathComponent("video-cortado.mp4")
        let gif = dir.appendingPathComponent("video.gif")
        let sema = DispatchSemaphore(value: 0)
        var report: [(Bool, String, String)] = []
        Task.detached {
            do {
                try await makeTestVideo(at: source, seconds: 2, fps: 30, size: CGSize(width: 640, height: 360))
                let range = CMTimeRange(start: CMTime(seconds: 0.5, preferredTimescale: 600), end: CMTime(seconds: 1.5, preferredTimescale: 600))
                try await VideoExporter.export(source: source, range: range, resolution: .p720, muted: true, to: trimmed)
                let duration = try await AVURLAsset(url: trimmed).load(.duration).seconds
                report.append((abs(duration - 1.0) < 0.1, "vídeo: corte de 1 s", String(format: "%.2f s", duration)))
                try await GIFExporter.export(video: source, to: gif, fps: 10, maxWidth: 320, range: range)
                let frames = CGImageSourceCreateWithURL(gif as CFURL, nil).map(CGImageSourceGetCount) ?? 0
                report.append((frames == 10, "vídeo: GIF do trecho", "\(frames) quadros"))
                let thumb = await VideoThumbnail.make(for: source)
                report.append((thumb != nil, "vídeo: miniatura", ""))
                // Pausar = trechos; no fim eles são juntados.
                let joined = dir.appendingPathComponent("video-juntado.mp4")
                try await VideoExporter.concatenate([source, trimmed], to: joined)
                let total = try await AVURLAsset(url: joined).load(.duration).seconds
                report.append((abs(total - 3.0) < 0.15, "vídeo: juntar trechos (pausa)", String(format: "%.2f s", total)))

                // Cortes: tira o meio (0,5–1,0 s) de um vídeo de 2 s e fica com 1,5 s.
                let cut = dir.appendingPathComponent("video-sem-meio.mp4")
                func span(_ a: Double, _ b: Double) -> CMTimeRange {
                    CMTimeRange(start: CMTime(seconds: a, preferredTimescale: 600), end: CMTime(seconds: b, preferredTimescale: 600))
                }
                try await VideoExporter.export(source: source, ranges: [span(0, 0.5), span(1.0, 2.0)], resolution: .original, muted: true, to: cut)
                let cutDuration = try await AVURLAsset(url: cut).load(.duration).seconds
                report.append((abs(cutDuration - 1.5) < 0.1, "cortes: exporta sem o trecho removido", String(format: "%.2f s", cutDuration)))
                let comp = try await VideoExporter.composition(source: source, ranges: [span(0, 0.5), span(1.0, 2.0)], muted: true)
                let cutGif = dir.appendingPathComponent("video-sem-meio.gif")
                try await GIFExporter.export(asset: comp, to: cutGif, fps: 10, maxWidth: 320)
                let cutFrames = CGImageSourceCreateWithURL(cutGif as CFURL, nil).map(CGImageSourceGetCount) ?? 0
                report.append((abs(cutFrames - 15) <= 1, "cortes: GIF sem o trecho removido", "\(cutFrames) quadros"))

                // Recuperação: um trecho íntegro e um truncado (como fica depois de um travamento).
                let broken = dir.appendingPathComponent("video-truncado.mp4")
                let whole = try Data(contentsOf: source)
                try whole.prefix(whole.count / 2).write(to: broken)
                let manifest = RecordingManifest(segments: [source.path, broken.path, dir.appendingPathComponent("sumiu.mp4").path],
                                                 asGIF: false, scale: 2)
                manifest.save()
                let found = RecordingManifest.pending().contains { $0.id == manifest.id }
                report.append((found, "recuperação: manifesto gravado e relido", ""))
                let result = await RecordingRecovery.classify(manifest)
                report.append((result.playable.count == 1 && result.broken.count == 1 && result.playable[0].url.path == source.path,
                               "recuperação: separa trecho íntegro do truncado",
                               "\(result.playable.count) ok, \(result.broken.count) truncado"))
                manifest.remove()
                report.append((!RecordingManifest.pending().contains { $0.id == manifest.id }, "recuperação: manifesto removido", ""))
                let free = DiskSpace.available()
                report.append((free != nil && free! > 0, "disco: espaço livre lido", free.map(DiskSpace.text) ?? "nil"))

                // Studio: cliques → trechos de zoom → exportação com zoom.
                var ev = StudioEvents()
                ev.moves = stride(from: 0.0, through: 2.0, by: 1.0 / 30).map { .init(t: $0, x: 0.8, y: 0.3) }
                ev.clicks = [.init(t: 0.9, x: 0.8, y: 0.3, right: false)]
                let segs = SmartZoomAnalyzer.segments(for: ev, duration: 2)
                report.append((segs.count == 1 && segs[0].start < 0.9 && segs[0].end > 0.9, "studio: zoom automático no clique",
                               segs.map { String(format: "%.2f–%.2f %.1f×", $0.start, $0.end, $0.scale) }.joined(separator: ", ")))
                let path = CameraPath(segments: segs, events: ev, duration: 2, fps: 30)
                let r = path.visibleRect(at: 1.4)
                report.append((r.width < 0.75 && r.minX >= 0 && r.maxX <= 1.0001 && r.midX > 0.5, "studio: câmera segue o cursor",
                               String(format: "x %.2f–%.2f", r.minX, r.maxX)))
                let zoomed = dir.appendingPathComponent("video-zoom.mp4")
                try await VideoExporter.export(source: source, range: CMTimeRange(start: .zero, duration: CMTime(seconds: 2, preferredTimescale: 600)),
                                               resolution: .original, muted: true, to: zoomed, zoom: segs, events: ev)
                let g1 = AVAssetImageGenerator(asset: AVURLAsset(url: source)); g1.requestedTimeToleranceBefore = .zero; g1.requestedTimeToleranceAfter = .zero
                let g2 = AVAssetImageGenerator(asset: AVURLAsset(url: zoomed)); g2.requestedTimeToleranceBefore = .zero; g2.requestedTimeToleranceAfter = .zero
                let at = CMTime(seconds: 1.4, preferredTimescale: 600)
                let a = try await g1.image(at: at).image, b = try await g2.image(at: at).image
                try? Output.write(b, scale: 1, to: dir.appendingPathComponent("quadro-zoom.png"))
                report.append((b.width == a.width && meanDifference(a, b) > 2, "studio: exportação com zoom",
                               String(format: "diferença %.1f", meanDifference(a, b))))
            } catch {
                report.append((false, "vídeo", error.localizedDescription))
            }
            sema.signal()
        }
        sema.wait()
        for r in report { check(r.0, r.1, r.2) }
    }

    nonisolated private static func makeTestVideo(at url: URL, seconds: Int, fps: Int32, size: CGSize) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let total = seconds * Int(fps)
        for i in 0..<total {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard let pool = adaptor.pixelBufferPool else { break }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { continue }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                   bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                let t = CGFloat(i) / CGFloat(total)
                ctx.setFillColor(CGColor(red: t, green: 0.4, blue: 1 - t, alpha: 1))
                ctx.fill(CGRect(origin: .zero, size: size))
                ctx.setFillColor(CGColor(gray: 1, alpha: 1))
                ctx.fill(CGRect(x: t * (size.width - 60), y: 150, width: 60, height: 60))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }
}
