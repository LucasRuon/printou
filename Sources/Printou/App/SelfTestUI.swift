import AppKit
import Carbon.HIToolbox
import ImageIO
import OSLog

/// Testes com interface: `PrintouTeste --selftest-ui <pasta> [--so <trecho do nome>]`.
/// Abre janelas de verdade, captura a tela e posta eventos só nas janelas do próprio processo.
/// Nada vai para a área de transferência, a pasta de capturas ou o histórico do app instalado.
/// `--foto <png> <largura> <altura>`: só fotografa o editor com tudo desfeito, em `<pasta>/foto.png`.
@MainActor
enum SelfTestUI {
    private static var failures = 0
    private static var ran = 0
    private static var problems: [String] = []
    /// Perguntas presas a janelas mostradas até agora.
    private static var sheets = 0
    private static var previousApp: NSRunningApplication?
    private static var folder = FileManager.default.temporaryDirectory.appendingPathComponent("printou-selftest-ui", isDirectory: true)
    /// Tudo o que o teste grava: apagado no fim.
    private static var work: URL { folder.appendingPathComponent("temporarios", isDirectory: true) }
    private static let prefix = "PrintouTeste-\(UUID().uuidString.prefix(8))"
    private static let timeLimit = 240.0

    static func run(_ app: NSApplication) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        // O app de verdade tem os ajustes e o histórico do usuário: nunca rodar com eles.
        guard Bundle.main.bundleIdentifier == nil, ProcessInfo.processInfo.processName == "PrintouTeste" else {
            print("FAIL  ui: rode por uma cópia do binário chamada PrintouTeste")
            exit(1)
        }
        if let value = argument(after: "--selftest-ui"), !value.hasPrefix("--") { folder = URL(fileURLWithPath: value, isDirectory: true) }
        guard !NSScreen.screens.isEmpty else {
            print("FAIL  ui: nenhuma tela ligada")
            exit(1)
        }
        cleanFiles() // restos de uma execução interrompida
        do {
            try FileManager.default.createDirectory(at: work.appendingPathComponent("capturas"), withIntermediateDirectories: true)
        } catch {
            print("FAIL  ui: não consegui criar \(work.path) — \(error.localizedDescription)")
            exit(1)
        }
        configure()
        let warming = SelectionSession.warmUp() // como o app faz ao abrir

        let doomed = work
        DispatchQueue.global().asyncAfter(deadline: .now() + timeLimit) {
            print("FAIL  ui: passou do limite de \(Int(timeLimit)) s")
            try? FileManager.default.removeItem(at: doomed)
            _exit(1)
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        app.setActivationPolicy(.accessory)
        // Faz o SwiftUI montar a árvore de acessibilidade, usada para achar os botões na tela.
        app.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true), with: "AXEnhancedUserInterface")
        app.mainMenu = MainMenu.build()
        NotificationCenter.default.addObserver(forName: NSWindow.willBeginSheetNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { sheets += 1 }
        }
        Task {
            await warming?.value // no app, o primeiro atalho vem bem depois da abertura
            if CommandLine.arguments.contains("--foto") { await photo() } else { await all() }
            cleanFiles()
            print(failures == 0 ? "RESULTADO: tudo passou (\(ran))" : "RESULTADO: \(failures) falha(s) em \(ran)")
            exit(failures == 0 ? 0 : 1)
        }
        app.run()
        exit(1)
    }

    /// Ajustes próprios deste processo (domínio "PrintouTeste"), sem som, cópia nem arquivo fora da pasta do teste.
    private static func configure() {
        Output.tempFolder = work.appendingPathComponent("capturas", isDirectory: true)
        let s = Settings.shared
        s.saveFolder = work
        s.fileNamePattern = prefix
        s.playSound = false
        s.showQuickAccess = false
        s.copyToClipboard = false
        s.saveToFile = false
        s.afterRecQuickAccess = false
        s.afterRecSave = false
        s.freezeScreen = true
        s.windowShadow = false
        s.allInOneRemember = false
        s.showClicks = false
        s.keystrokeMode = .off
        s.showDockIcon = false
    }

    private static func cleanFiles() {
        UserDefaults.standard.removePersistentDomain(forName: "PrintouTeste")
        try? FileManager.default.removeItem(at: work)
        for url in (try? FileManager.default.contentsOfDirectory(at: StudioEvents.folder, includingPropertiesForKeys: nil)) ?? []
        where url.lastPathComponent.hasPrefix("PrintouTeste-") {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func all() async {
        await testClosing()
        await testQuestion()
        await testCapture()
        await testLog()
        await testSelector()
        if ran == 0 { report("ui: nenhum teste com esse nome", ["--so não achou nada"]) }
    }

    // MARK: S1 - Desfazer tudo e fechar

    private static func testClosing() async {
        await test("ui: fecha direto pelo X e por ⌘W") {
            for way in Way.allCases {
                let undone = try await openEditor()
                try await draw(in: undone)
                try await click(button: "Desfazer (⌘Z)", in: undone.window)
                try await wait("desfazer") { undone.doc.annotations.isEmpty }
                try await expectCloses(undone, way, "1 destaque, 1 desfazer")
            }
            let deleted = try await openEditor()
            try await draw(in: deleted)
            deleted.doc.tool = .select
            try await click(deleted.window, at: deleted.point(40, 30))
            try await key(kVK_Delete, "\u{7f}")
            try await wait("Delete apaga o objeto") { deleted.doc.annotations.isEmpty }
            try await expectCloses(deleted, .button, "desenhar e apagar")

            let background = try await openEditor()
            try await key(kVK_ANSI_B, "b")
            try await wait("fundo ligado") { background.doc.background != nil }
            try await key(kVK_ANSI_B, "b")
            try await wait("fundo desligado") { background.doc.background == nil }
            try await expectCloses(background, .button, "ligar e desligar o fundo")

            let cropped = try await openEditor()
            try await draw(in: cropped, tool: .crop)
            expect(cropped.doc.isCropped, "a imagem foi cortada")
            try await click(button: "Desfazer corte", in: cropped.window)
            try await wait("corte desfeito") { !cropped.doc.isCropped }
            try await expectCloses(cropped, .button, "cortar e desfazer o corte")

            let saved = try await openEditor()
            try await draw(in: saved)
            try await key(kVK_ANSI_S, "s", .command)
            try await wait("⌘S gravou") { FileManager.default.fileExists(atPath: saved.item.fileURL.path) }
            try await draw(in: saved)
            try await key(kVK_ANSI_Z, "z", .command)
            try await wait("voltou ao salvo") { saved.doc.annotations.count == 1 }
            try await expectCloses(saved, .button, "igual à última gravação")

            Settings.shared.autoExpandCanvas = true
            defer { Settings.shared.autoExpandCanvas = false }
            let expanded = try await openEditor()
            let original = expanded.doc.base.pixelSize
            try await draw(in: expanded, tool: .rectangle, from: (-150, -100), to: (260, 60))
            try await wait("a tela cresceu") { expanded.doc.base.pixelSize != original }
            try await key(kVK_ANSI_Z, "z", .command)
            try await wait("a tela voltou") { expanded.doc.base.pixelSize == original && expanded.doc.annotations.isEmpty }
            try await expectCloses(expanded, .button, "tela que tinha crescido")
        }

        await test("ui: desenha depois de desfazer tudo") {
            let editor = try await openEditor()
            try await click(button: "Destaque (H)", in: editor.window)
            try await wait("ferramenta Destaque") { editor.doc.tool == .spotlight }
            try await drag(editor.window, from: editor.point(-60, -40), to: editor.point(60, 40))
            try await wait("1 destaque") { editor.doc.annotations.count == 1 }
            try await click(button: "Desfazer (⌘Z)", in: editor.window)
            try await wait("tudo desfeito") { editor.doc.annotations.isEmpty }
            try await wait("Desfazer apagado e Refazer aceso") {
                find("Desfazer (⌘Z)", in: editor.window)?.enabled == false && find("Refazer (⇧⌘Z)", in: editor.window)?.enabled == true
            }
            try await drag(editor.window, from: editor.point(-80, -50), to: editor.point(50, 60))
            try await pause(150)
            expect(editor.doc.annotations.map(\.kind) == [.spotlight], "o arrasto acrescenta exatamente 1 destaque: \(editor.doc.annotations.count)")
        }

        await test("ui: texto em digitação ao fechar") {
            let typed = try await openEditor()
            try await beginText(in: typed)
            try await key(kVK_ANSI_O, "o")
            try await key(kVK_ANSI_I, "i")
            expect(typed.doc.annotations.isEmpty, "o texto ainda está em digitação")
            try await expectAsks(typed, .button, "\"oi\" sem Enter")
            expect(typed.doc.annotations.map(\.kind) == [.text] && typed.doc.annotations.first?.text == "oi",
                   "1 objeto de texto \"oi\": \(typed.doc.annotations.map(\.text))")

            let empty = try await openEditor()
            try await beginText(in: empty)
            try await expectCloses(empty, .button, "campo vazio")
            expect(empty.doc.annotations.isEmpty, "campo vazio não vira objeto")
        }

        await test("ui: as quatro gravações") {
            let image = try await openEditor()
            let project = try await openEditor()
            project.controller.projectURL = work.appendingPathComponent("salvar.printou")
            for (editor, url, name) in [(image, image.item.fileURL, "Salvar em imagem"),
                                        (project, work.appendingPathComponent("salvar.printou"), "Salvar em projeto")] {
                editor.window.makeKeyAndOrderFront(nil)
                try await draw(in: editor)
                expect(editor.doc.isDirty, "\(name): alterado antes de gravar")
                try await key(kVK_ANSI_S, "s", .command)
                try await wait("\(name): arquivo gravado") { FileManager.default.fileExists(atPath: url.path) }
                expect(!editor.doc.isDirty, "\(name) zera a alteração")
                try await expectCloses(editor, .button, name)
            }
            // O painel sugere o nome da captura; um nome com ".printou" já sai no formato de projeto.
            for (file, suggested, name) in [("como.png", "como", "Salvar como imagem"), ("como.printou", "como.printou", "Salvar como projeto")] {
                let editor = try await openEditor(saved: false, name: suggested)
                try await draw(in: editor)
                expect(editor.doc.isDirty, "\(name): alterado antes de gravar")
                try await click(button: "Salvar como…", in: editor.window)
                try await wait("\(name): painel") { editor.window.attachedSheet is NSSavePanel }
                guard let panel = editor.window.attachedSheet as? NSSavePanel else { throw Problem("\(name): sem painel") }
                try await pause(400)
                let url = work.appendingPathComponent(file)
                try await wait("\(name): destino no painel, \(panel.url?.lastPathComponent ?? "nenhum")") { panel.url?.lastPathComponent == file }
                // Os botões do painel ficam em outro processo: responde pelo AppKit, com o destino que o painel escolheu.
                editor.window.endSheet(panel, returnCode: .OK)
                try await wait("\(name): arquivo gravado") { FileManager.default.fileExists(atPath: url.path) }
                try await wait("\(name): painel fechado") { editor.window.attachedSheet == nil }
                expect(file.hasSuffix(".png") ? readImage(url) != nil : (try? PrintouProject.read(from: url)) != nil, "\(name): formato do arquivo")
                expect(!editor.doc.isDirty, "\(name) zera a alteração")
                try await expectCloses(editor, .button, name)
            }
        }
    }

    // MARK: S2 - A pergunta fica na janela

    private static func testQuestion() async {
        await test("ui: pergunta presa à janela") {
            for way in Way.allCases {
                let editor = try await openEditor()
                try await draw(in: editor)
                let sheet = try await expectAsks(editor, way, "alterado")
                expect(texts(in: sheet.contentView).contains("Salvar as alterações?"), "\(way): texto da pergunta")
                let titles = buttons(in: sheet.contentView).map(\.title)
                expect(titles.count == 3 && Set(titles) == ["Salvar", "Cancelar", "Descartar"], "\(way): botões \(titles)")
                expect(sheet.sheetParent === editor.window, "\(way): presa ao próprio editor")
                expect(NSApp.modalWindow == nil, "\(way): sem diálogo modal do app")
            }
        }

        await test("ui: pergunta Salvar") {
            // Os três destinos do ⌘S: o próprio arquivo, a pasta de capturas (captura temporária) e o projeto.
            for kind in ["arquivo", "temporária", "projeto"] {
                let editor = try await openEditor(saved: kind != "temporária")
                let project = work.appendingPathComponent("pergunta.printou")
                if kind == "projeto" { editor.controller.projectURL = project }
                let before = Set(files(in: work))
                try await draw(in: editor, tool: .filledRectangle)
                let sheet = try await expectAsks(editor, .button, kind)
                try await click(button: "Salvar", sheet: sheet)
                try await wait("\(kind): fecha depois de Salvar") { !editor.window.isVisible }
                if kind == "projeto" {
                    let read = try PrintouProject.read(from: project).makeDocument()
                    expect(read?.annotations.map(\.kind) == [.filledRectangle], "projeto gravado com a anotação")
                    continue
                }
                let created = Set(files(in: work)).subtracting(before)
                expect(created.count == 1 && created.first?.lastPathComponent == editor.item.fileURL.lastPathComponent,
                       "\(kind): grava 1 arquivo no destino do ⌘S: \(created.map(\.lastPathComponent))")
                expect(editor.item.fileURL.deletingLastPathComponent().lastPathComponent == work.lastPathComponent, "\(kind): pasta do destino")
                guard let image = readImage(editor.item.fileURL) else { throw Problem("\(kind): arquivo ilegível") }
                expect(image.pixelSize == editor.doc.base.pixelSize, "\(kind): tamanho da imagem")
                expect(isRed(pixel(image, 200, 150)) && !isRed(pixel(editor.doc.base, 200, 150)), "\(kind): anotação nos pixels")
                expect(pixel(image, 5, 5) == pixel(editor.doc.base, 5, 5), "\(kind): o resto da imagem é o original")
            }
        }

        await test("ui: pergunta Salvar com falha") {
            let editor = try await openEditor()
            editor.item.fileURL = work.appendingPathComponent("nao-existe/imagem.png")
            try await draw(in: editor)
            let before = editor.doc.annotations
            let sheet = try await expectAsks(editor, .button, "falha")
            try await click(button: "Salvar", sheet: sheet)
            try await wait("aviso \"Não consegui salvar\"") {
                NSApp.windows.contains { w in w.isVisible && elements(in: w).contains { $0.text.hasPrefix("Não consegui salvar") } }
            }
            try await wait("a pergunta sai") { editor.window.attachedSheet == nil }
            try await pause(300)
            expect(editor.window.isVisible, "o editor continua aberto")
            expect(same(editor.doc.annotations, before) && editor.doc.isDirty, "as anotações continuam")
        }

        await test("ui: pergunta Cancelar e Esc") {
            let editor = try await openEditor()
            try await draw(in: editor)
            for answer in ["Cancelar", "Esc"] {
                let before = editor.doc.annotations
                let sheet = try await expectAsks(editor, .button, answer)
                if answer == "Esc" { try await key(kVK_Escape, "\u{1b}") } else { try await click(button: answer, sheet: sheet) }
                try await wait("\(answer): a pergunta sai") { editor.window.attachedSheet == nil }
                try await pause(200)
                expect(editor.window.isVisible, "\(answer): o editor continua aberto")
                expect(same(editor.doc.annotations, before), "\(answer): mesmas anotações")
                try await drag(editor.window, from: editor.point(-90, -60), to: editor.point(-20, 10))
                try await pause(150)
                expect(editor.doc.annotations.count == before.count + 1, "\(answer): o arrasto seguinte acrescenta 1 objeto")
            }
        }

        await test("ui: pergunta Descartar") {
            let editor = try await openEditor()
            let original = Data((0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
            try original.write(to: editor.item.fileURL)
            try await draw(in: editor)
            let sheet = try await expectAsks(editor, .button, "Descartar")
            try await click(button: "Descartar", sheet: sheet)
            try await wait("fecha depois de Descartar") { !editor.window.isVisible }
            expect((try? Data(contentsOf: editor.item.fileURL)) == original, "o arquivo continua byte a byte igual")
        }

        await test("ui: outro editor continua livre") {
            let a = try await openEditor()
            try await draw(in: a)
            let b = try await openEditor()
            let sheet = try await expectAsks(a, .button, "editor A")
            try await draw(in: b)
            expect(b.doc.annotations.count == 1 && a.doc.annotations.count == 1, "1 objeto novo só em B")
            expect(a.window.attachedSheet === sheet && sheet.isVisible, "a pergunta continua em A")
        }

        await test("ui: pergunta depois de trocar de app") {
            let editor = try await openEditor()
            try await draw(in: editor)
            let sheet = try await expectAsks(editor, .button, "antes de trocar")
            try await goToOtherApp()
            editor.window.makeKeyAndOrderFront(nil)
            try await activate()
            try await pause(300)
            expect(editor.window.attachedSheet === sheet && sheet.sheetParent === editor.window, "continua presa ao editor")
            expect(sheet.isVisible && editor.window.frame.intersects(sheet.frame), "continua visível sobre o editor")
            try await click(button: "Cancelar", sheet: sheet)
            try await wait("a pergunta responde") { editor.window.attachedSheet == nil }
            expect(editor.window.isVisible && editor.doc.annotations.count == 1, "o editor continua com a anotação")
        }
    }

    // MARK: S3 - Um print novo sempre responde

    private static func testCapture() async {
        await test("ui: área com diálogo aberto") {
            for (i, dialog) in Dialog.allCases.enumerated() {
                let window = try await open(dialog)
                let screen = NSScreen.screens[i % NSScreen.screens.count]
                try await startSelector(.captureArea)
                try await selectArea(CGRect(x: 100, y: 120, width: 213, height: 141), on: screen)
                try await expectCapture(CGSize(width: 213 * screen.backingScaleFactor, height: 141 * screen.backingScaleFactor), "\(dialog)")
                expect(NSApp.modalWindow === window && window.isVisible, "\(dialog): o diálogo continua aberto")
                await reset()
            }
        }

        await test("ui: Esc com diálogo aberto") {
            for dialog in Dialog.allCases {
                let window = try await open(dialog)
                try await goToOtherApp() // o atalho costuma vir de outro app, com o diálogo esquecido atrás
                try await startSelector(.captureArea)
                try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
                try await wait("\(dialog): Esc fecha o seletor") { overlays.isEmpty }
                try await pause(400)
                expect(captures.isEmpty, "\(dialog): zero capturas")
                expect(NSApp.modalWindow === window && window.isVisible, "\(dialog): o diálogo continua aberto")
                await reset()
            }
        }

        await test("ui: janela e tela inteira com diálogo aberto") {
            let target = try targetWindow(size: CGSize(width: 331, height: 247))
            let dialog = try await open(.history)
            try await startSelector(.captureWindow)
            try await clickOverlay(at: CGPoint(x: target.frame.midX, y: target.frame.midY))
            let scale = target.backingScaleFactor
            let image = try await expectCapture(CGSize(width: target.frame.width * scale, height: target.frame.height * scale), "janela")
            let (r, g, b) = pixel(image, image.width / 2, image.height / 2)
            expect(r > 200 && g < 80 && b > 200, "é a janela clicada (magenta): \(r),\(g),\(b)")
            removeCaptures()

            // Um monitor sem o mouse, se houver: prova que vale o clicado.
            let screen = NSScreen.screens.first { $0 != NSScreen.withMouse() } ?? NSScreen.screens[0]
            try await startSelector(.captureFullscreen)
            try await clickOverlay(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            try await expectCapture(CGSize(width: screen.frame.width * screen.backingScaleFactor,
                                           height: screen.frame.height * screen.backingScaleFactor), "tela inteira")
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "o diálogo continua aberto")
        }

        await test("ui: Tudo em um com diálogo aberto") {
            let dialog = try await open(.history)
            let screen = NSScreen.screens[0]
            let area = CGRect(x: 300, y: 260, width: 187, height: 133)
            try await startSelector(.allInOne)
            try await selectArea(area, on: screen)
            var bar = try await waitPanel("Capturar")
            try await click(button: "Capturar", in: bar)
            try await expectCapture(CGSize(width: area.width * screen.backingScaleFactor, height: area.height * screen.backingScaleFactor), "Capturar")
            expect(!bar.isVisible, "a barra fecha depois do clique")
            removeCaptures()

            try await startSelector(.allInOne)
            try await selectArea(area, on: screen)
            bar = try await waitPanel("Capturar")
            try await key(kVK_Escape, "\u{1b}")
            try await wait("Esc fecha a barra") { !bar.isVisible }
            try await pause(300)
            expect(captures.isEmpty, "Esc: zero capturas")
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "o diálogo continua aberto")
        }

        await test("ui: rolagem com diálogo aberto") {
            let dialog = try await open(.history)
            let target = try targetWindow(size: CGSize(width: 360, height: 300))
            guard let screen = target.screen else { throw Problem("a janela de teste ficou fora da tela") }
            let stripes = StripesView(frame: CGRect(origin: .zero, size: target.frame.size))
            target.contentView = stripes
            try await pause(200)
            let area = CGRect(x: target.frame.minX - screen.frame.minX + 20, y: screen.frame.maxY - target.frame.maxY + 50, width: 300, height: 220)
            for button in ["Concluir", "Cancelar"] {
                stripes.offset = 0
                try await startSelector(.scrollingCapture)
                try await selectArea(area, on: screen)
                let panel = try await waitPanel("Concluir")
                for _ in 0..<4 {
                    try await pause(700)
                    stripes.offset += 60
                }
                try await pause(900)
                try await click(button: button, in: panel)
                try await wait("\(button) fecha os controles") { !panel.isVisible }
                try await pause(400)
                if button == "Cancelar" {
                    expect(captures.isEmpty, "Cancelar: zero imagens")
                } else {
                    // A imagem só passa da altura da área se houve mais de uma leitura.
                    let size = captures.first.flatMap(readImage)?.pixelSize ?? .zero
                    expect(captures.count == 1, "Concluir: 1 imagem, vieram \(captures.count)")
                    expect(size.width == area.width * screen.backingScaleFactor && size.height > area.height * screen.backingScaleFactor,
                           "2 ou mais leituras costuradas: \(size)")
                }
                removeCaptures()
            }
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "o diálogo continua aberto")
        }

        await test("ui: gravação com diálogo aberto") {
            let dialog = try await open(.history)
            let recorder = RecordingController.shared
            let area = CGRect(x: 200, y: 200, width: 240, height: 180)
            try await startSelector(.recordScreen)
            try await selectArea(area, on: NSScreen.screens[0])
            var bar = try await waitPanel("Gravar vídeo")
            try await click(button: "Cancelar (Esc)", in: bar)
            try await wait("Cancelar fecha a barra") { !bar.isVisible }
            try await pause(400)
            expect(!recorder.isRecording && captures.isEmpty, "Cancelar: nada foi gravado")

            try await startSelector(.recordScreen)
            try await selectArea(area, on: NSScreen.screens[0])
            bar = try await waitPanel("Gravar vídeo")
            try await click(button: "Gravar vídeo", in: bar)
            try await wait("começa a gravar", 8) { recorder.isRecording }
            let controls = try await waitPanel("Parar")
            try await wait("o tempo avança", 4) { recorder.elapsed >= 1 && elements(in: controls).contains { $0.text == "00:01" } }
            try await click(button: "Parar", in: controls)
            try await wait("Parar encerra", 8) { !recorder.isRecording }
            try await pause(300)
            let video = captures
            expect(video.count == 1 && video.first?.pathExtension == "mp4", "1 vídeo: \(video.map(\.pathExtension))")
            expect(((try? video.first?.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) > 1000, "o vídeo tem conteúdo")
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "o diálogo continua aberto")
        }

        await test("ui: diálogo responde depois do print") {
            let presets = { Settings.shared.backgroundPresets.map(\.name) }
            for answer in ["Cancelar", "Salvar"] {
                let window = try await open(.preset)
                try await startSelector(.captureArea)
                try await selectArea(CGRect(x: 80, y: 90, width: 120, height: 100), on: NSScreen.screens[0])
                try await wait("\(answer): 1 captura") { captures.count == 1 }
                expect(presets().isEmpty, "\(answer): nada respondido ainda")
                try await click(button: answer, sheet: window)
                try await wait("\(answer): o diálogo fecha") { NSApp.modalWindow == nil }
                try await pause(100)
                // Só "Salvar" cria o preset: prova que o diálogo devolveu o botão clicado.
                expect(presets() == (answer == "Salvar" ? ["Meu fundo 1"] : []), "\(answer): presets \(presets())")
                await reset()
            }
            Settings.shared.backgroundPresets = []
        }

        await test("ui: área com a pergunta de salvar aberta") {
            let editor = try await openEditor()
            try await draw(in: editor)
            let sheet = try await expectAsks(editor, .button, "antes do print")
            let screen = NSScreen.screens[0]
            try await startSelector(.captureArea)
            try await selectArea(CGRect(x: 150, y: 160, width: 171, height: 119), on: screen)
            try await expectCapture(CGSize(width: 171 * screen.backingScaleFactor, height: 119 * screen.backingScaleFactor), "área")
            expect(editor.window.attachedSheet === sheet, "a pergunta continua presa ao editor")
        }

        await test("ui: atalho global com diálogo aberto") {
            let dialog = try await open(.history)
            let id: UInt32 = 9_999
            var fired = 0
            let all = UInt32(controlKey | optionKey | shiftKey | cmdKey)
            guard HotKeyCenter.shared.register(id: id, hotkey: Hotkey(keyCode: UInt32(kVK_F19), modifiers: all), handler: {
                fired += 1
                CaptureCoordinator.shared.perform(.captureArea)
            }) else { throw Problem("⌃⌥⇧⌘F19 já está em uso") }
            defer { HotKeyCenter.shared.unregister(id: id) }
            pressGlobal(kVK_F19)
            try await wait("o atalho abre o seletor") { overlays.count == NSScreen.screens.count }
            expect(fired == 1, "a ação dispara 1 vez: \(fired)")
            try await pause(150)
            try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
            try await wait("Esc fecha o seletor") { overlays.isEmpty }
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "o diálogo continua aberto")
        }

        // O diálogo nasce de um atalho ou do menu do app, e não de um clique numa janela.
        await test("ui: diálogo do app não segura o atalho") {
            let all = UInt32(controlKey | optionKey | shiftKey | cmdKey)
            let shot: UInt32 = 9_998, opener: UInt32 = 9_999
            defer { for id in [shot, opener] { HotKeyCenter.shared.unregister(id: id) } }
            guard HotKeyCenter.shared.register(id: shot, hotkey: Hotkey(keyCode: UInt32(kVK_F19), modifiers: all), handler: {
                CaptureCoordinator.shared.perform(.captureArea)
            }), HotKeyCenter.shared.register(id: opener, hotkey: Hotkey(keyCode: UInt32(kVK_F18), modifiers: all), handler: {
                CaptureCoordinator.shared.perform(.annotateOpenFile)
            }) else { throw Problem("⌃⌥⇧⌘F18 ou F19 já está em uso") }
            let menu = NSMenu()
            menu.addItem(AppDelegate.action(.annotateOpenFile, symbol: "pencil.and.outline")) // o item do menu de verdade
            for (name, open) in [("atalho", { pressGlobal(kVK_F18) }), ("menu", { menu.performActionForItem(at: 0) })] {
                open()
                try await wait("\(name): \"Abrir imagem\" aberto") { NSApp.modalWindow is NSOpenPanel }
                try await pause(300)
                pressGlobal(kVK_F19)
                try await wait("\(name): o atalho abre o seletor") { overlays.count == NSScreen.screens.count }
                try await pause(150)
                try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
                try await wait("\(name): Esc fecha o seletor") { overlays.isEmpty }
                expect(NSApp.modalWindow is NSOpenPanel, "\(name): o diálogo continua aberto")
                try await answer(.folder)
            }
        }
    }

    // MARK: S4 - Registro

    private static func testLog() async {
        await test("log: clique no editor") {
            let other = try await openEditor()
            let editor = try await openEditor()
            editor.doc.tool = .arrow
            other.doc.tool = .spotlight
            try await recoverFocus()
            try await expectLog("clique no editor ativo", [click(editor, "arrow", active: "sim")]) {
                try await click(editor.window, at: editor.point(0, 0))
            }
            try await expectLog("clique no outro editor", [click(other, "spotlight", active: "nao")]) {
                try await click(other.window, at: other.point(0, 0))
            }
            try await startSelector(.captureArea)
            try await expectLog("clique com o seletor aberto", [click(other, "spotlight", active: "nao", selector: "sim")]) {
                try await click(other.window, at: other.point(0, 0))
            }
            overlays.first?.makeKey() // na tela, o seletor cobre o editor e não perde o teclado
            try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
            try await wait("Esc fecha o seletor") { overlays.isEmpty }
            try await draw(in: editor)
            let sheet = try await expectAsks(editor, .button, "pergunta")
            try await expectLog("clique na folha não é clique no editor", []) {
                try await click(sheet, at: CGPoint(x: 6, y: 6))
            }
        }

        await test("log: clique com diálogo aberto") {
            let editor = try await openEditor()
            editor.doc.tool = .arrow
            for (dialog, kind) in [(Dialog.history, "_NSAlertPanel \"Limpar o histórico?\""), (.folder, "NSOpenPanel")] {
                _ = try await open(dialog)
                try await expectLog("\(dialog)", [click(editor, "arrow", active: "nao", modal: kind)]) {
                    try await click(editor.window, at: editor.point(0, 0))
                }
                try await answer(dialog)
            }
        }

        await test("log: resultado do fechamento") {
            let clean = try await openEditor()
            try await expectLog("sem alteração", ["fechar janela=\(clean.window.windowNumber) resultado=fechou"], only: "fechar ") {
                try await expectCloses(clean, .button, "sem alteração")
            }
            let dirty = try await openEditor()
            try await draw(in: dirty)
            try await expectLog("com alteração", ["fechar janela=\(dirty.window.windowNumber) resultado=perguntou"], only: "fechar ") {
                try await expectAsks(dirty, .button, "com alteração")
            }
        }

        await test("log: sem dados pessoais") {
            let secretName = "segredo-do-arquivo", secretText = "textosecreto"
            let before = try logLines().count
            let editor = try await openEditor(name: secretName)
            try await beginText(in: editor)
            for c in secretText { try await key(0, String(c)) }
            try await click(editor.window, at: editor.point(100, 80))
            try await wait("texto digitado") { editor.doc.annotations.first?.text == secretText }
            let sheet = try await expectAsks(editor, .button, "com texto")
            try await click(editor.window, at: editor.point(120, 90)) // com a folha aberta
            try await click(button: "Cancelar", sheet: sheet)
            try await wait("a pergunta sai") { editor.window.attachedSheet == nil }
            let preset = try await open(.preset) // o campo do alerta tem um nome digitado
            try await click(editor.window, at: editor.point(0, 0))
            try await click(button: "Cancelar", sheet: preset)
            try await pause(400)
            // Todas as linhas do processo, inclusive as dos outros testes.
            let lines = try logLines()
            // Cliques: campo, confirmar, X, com a folha, no botão de fundo e com o diálogo. Mais o fechamento.
            expect(lines.count == before + 7, "houve 7 linhas para conferir: \(lines.count - before)")
            expect(["Salvar as alterações?", "Nome do preset"].allSatisfy { title in lines.contains { $0.contains("modal=_NSAlertPanel \"\(title)\"") } },
                   "o registro diz qual diálogo estava aberto")
            let click = #/clique janela=\d+ ferramenta=[a-zA-Z]+ ativa=(sim|nao) modal=(nenhum|\w+( "[^"]+")?) seletor=(sim|nao)/#
            let close = #/fechar janela=\d+ resultado=(fechou|perguntou)/#
            for line in lines {
                expect(line.wholeMatch(of: click) != nil || line.wholeMatch(of: close) != nil, "formato fixo: \(line)")
                expect(![secretName, secretText, "Meu fundo", prefix, work.path, ".png", ".printou"].contains { line.contains($0) }, "sem dados: \(line)")
            }
        }
    }

    // MARK: S5 - Seletor rápido e o primeiro clique

    private static func testSelector() async {
        await test("seletor: atalho abre em até 300 ms") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            try await goToOtherApp() // como no uso: o atalho vem de outro app
            let before = try logLines("captura").count
            let start = ProcessInfo.processInfo.systemUptime
            pressGlobal(kVK_F19)
            let ms = try await waitTimed("o atalho abre o seletor em todas as telas", since: start) { overlays.count == NSScreen.screens.count }
            expect(ms <= 300, "seletor em todas as telas em \(ms) ms (limite 300)")
            expect(shortcutPresses == 1, "a ação dispara 1 vez: \(shortcutPresses)")
            try await expectOneReady("atalho", since: before)
            // O `ms` do log conta do instante do atalho: fica perto do relógio do teste, que começa antes de postá-lo.
            if let logged = try readyLines(since: before, "atalho").first?.ms {
                expect(logged <= ms + 5 && logged >= ms - 60, "log ms=\(logged) perto do teste \(ms) ms (entre \(ms - 60) e \(ms + 5))")
            }
            print("NOTA  atalho a frio: \(ms) ms — \(((try? logLines("captura-etapas")) ?? []).suffix(2).joined(separator: " · "))")
            try await closeSelector("atalho")
        }

        await test("seletor: menu abre em até 300 ms depois da espera") {
            let menu = NSMenu()
            menu.addItem(AppDelegate.action(.captureArea, symbol: "viewfinder")) // o item do menu de verdade
            let before = try logLines("captura").count
            let start = ProcessInfo.processInfo.systemUptime
            menu.performActionForItem(at: 0)
            let ms = try await waitTimed("o menu abre o seletor em todas as telas", since: start) { overlays.count == NSScreen.screens.count }
            expect(ms <= 420, "seletor em todas as telas em \(ms) ms do clique no item (limite 120 + 300)")
            expect(ms >= 120, "o item espera o menu sair (120 ms): \(ms) ms")
            try await expectOneReady("menu", since: before)
            try await closeSelector("menu")
        }

        await test("seletor: as outras ações abrem em até 300 ms") {
            let actions: [HotkeyAction] = [.captureFullscreen, .captureWindow, .allInOne, .captureText, .scrollingCapture, .recordScreen]
            for action in actions {
                try await pause(300) // a captura anterior termina de sair
                let before = try logLines("captura").count
                CaptureCoordinator.shared.perform(action)
                try await wait("\(action): seletor em todas as telas", 8) { overlays.count == NSScreen.screens.count }
                try await expectOneReady("\(action)", since: before)
                try await closeSelector("\(action)")
                try await pause(400)
                expect(captures.isEmpty, "\(action): Esc, zero capturas, vieram \(captures.count)")
                expect(!RecordingController.shared.isRecording, "\(action): nada sendo gravado")
                removeCaptures()
            }
        }

        await test("seletor: primeiro arraste com outro app ativo") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            let screen = NSScreen.screens[0]
            let area = CGRect(x: 100, y: 120, width: 213, height: 141) // pontos, topo esquerdo da tela
            try await goToOtherApp()
            let a = CGPoint(x: screen.cgFrame.minX + area.minX, y: screen.cgFrame.minY + area.minY)
            let b = CGPoint(x: screen.cgFrame.minX + area.maxX, y: screen.cgFrame.minY + area.maxY)
            try await parkSystemMouse(at: a) // o clique sai de onde o cursor já está, como o de uma pessoa
            pressGlobal(kVK_F19)
            _ = try await waitTimed("o atalho abre o seletor", since: ProcessInfo.processInfo.systemUptime) { overlays.count == NSScreen.screens.count }
            // Sem clique antes e sem esperar a ativação: o primeiro gesto do sistema já é o arraste,
            // 100 ms depois de o seletor aparecer (ninguém reage antes disso; o clique mais cedo é o teste seguinte).
            try await pause(100)
            let mouse = OverlayMouse()
            defer { mouse.stop() }
            postSystemMouse(.leftMouseDown, a)
            for t in [0.25, 0.5, 0.75, 1.0] {
                try await pause(16)
                postSystemMouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
            try await pause(16)
            postSystemMouse(.leftMouseUp, b)
            do { try await wait("soltar o mouse fecha o seletor") { overlays.isEmpty } } catch {
                throw Problem("\(error) — eventos recebidos: \(mouse.summary)")
            }
            let first = mouse.events.first
            expect(first?.type == .leftMouseDown && first?.overlay == true && first?.active == true,
                   "o primeiro evento é o pressionar no seletor com o Printou ativo: \(mouse.summary)")
            try await expectCaptureOfDrag(mouse, on: screen, "primeiro arraste")
        }

        await test("seletor: clique cedo não trava o seletor") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            let screen = NSScreen.screens[0]
            let area = CGRect(x: 100, y: 120, width: 213, height: 141) // pontos, topo esquerdo da tela
            let a = CGPoint(x: screen.cgFrame.minX + area.minX, y: screen.cgFrame.minY + area.minY)
            let b = CGPoint(x: screen.cgFrame.minX + area.maxX, y: screen.cgFrame.minY + area.maxY)
            @MainActor func systemDrag() async throws {
                postSystemMouse(.leftMouseDown, a)
                for t in [0.25, 0.5, 0.75, 1.0] {
                    try await pause(16)
                    postSystemMouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                }
                try await pause(16)
                postSystemMouse(.leftMouseUp, b)
            }
            var recovered = 0
            for otherApp in [true, false] {
                let name = otherApp ? "com outro app ativo" : "com o Printou ativo"
                if otherApp { try await goToOtherApp() } else { try await activate() }
                try await parkSystemMouse(at: a)
                let mouse = OverlayMouse()
                defer { mouse.stop() }
                pressGlobal(kVK_F19)
                _ = try await waitTimed("\(name): o atalho abre o seletor", since: ProcessInfo.processInfo.systemUptime) { overlays.count == NSScreen.screens.count }
                try await systemDrag() // no mesmo instante em que o seletor aparece
                try await pause(300)
                print("NOTA  \(name): \(overlays.isEmpty ? "o arraste cedo foi recebido" : "o arraste cedo se perdeu e o seletor seguiu aberto")")
                if !overlays.isEmpty {
                    recovered += 1
                    // O clique chegou antes de o sistema registrar o seletor: ele continua utilizável.
                    expect(overlays.count == NSScreen.screens.count, "\(name): o seletor continua em todas as telas")
                    expect(NSApp.isActive, "\(name): o Printou volta a ficar ativo")
                    expect(NSApp.keyWindow is OverlayWindow, "\(name): o seletor fica com o teclado")
                    try await parkSystemMouse(at: a)
                    try await systemDrag()
                }
                try await wait("\(name): soltar o mouse fecha o seletor") { overlays.isEmpty }
                try await expectCaptureOfDrag(mouse, on: screen, name)
                removeCaptures()
            }
            expect(recovered >= 1, "o caso do clique antes de o sistema registrar o seletor rodou: \(recovered) de 2")
        }

        await test("seletor: cursor em cruz desde o início") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            try await goToOtherApp()
            NSCursor.arrow.set() // a cruz tem de vir do seletor, não de um teste anterior
            let mouse = NSEvent.mouseLocation
            pressGlobal(kVK_F19)
            _ = try await waitTimed("o atalho abre o seletor", since: ProcessInfo.processInfo.systemUptime) { overlays.count == NSScreen.screens.count }
            // O cursor que aparece na tela (`currentSystem`), não só o último que este processo definiu.
            @MainActor func systemCross(_ when: String) {
                let cross = NSCursor.crosshair
                guard let shown = NSCursor.currentSystem else { return expect(false, "\(when): sem cursor do sistema") }
                expect(shown.hotSpot == cross.hotSpot && shown.image.size == cross.image.size,
                       "\(when): na tela ponto \(shown.hotSpot) tamanho \(shown.image.size); cruz \(cross.hotSpot) \(cross.image.size)")
            }
            expect(NSCursor.current == NSCursor.crosshair, "cursor no primeiro quadro: \(NSCursor.current)")
            systemCross("cursor na tela no primeiro quadro")
            try await pause(300) // a ativação chega sem movimento do mouse
            expect(NSCursor.current == NSCursor.crosshair, "cursor depois da ativação: \(NSCursor.current)")
            systemCross("cursor na tela depois da ativação")
            expect(NSEvent.mouseLocation == mouse, "o mouse não se moveu durante o teste")
            try await closeSelector("cursor")
        }

        await test("seletor: foto antes do seletor") {
            expect(Settings.shared.freezeScreen, "\"Congelar a tela\" ligado")
            let target = try targetWindow(size: CGSize(width: 331, height: 247))
            guard let screen = target.screen else { throw Problem("a janela de teste ficou fora da tela") }
            try await pause(200) // a janela magenta já está na tela
            var turnedGreen = false
            // Fica verde na primeira volta do laço em que uma janela do seletor está visível.
            let paint: @MainActor () -> Void = {
                guard !turnedGreen, !overlays.isEmpty else { return }
                target.backgroundColor = NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
                turnedGreen = true
            }
            let watcher = Timer(timeInterval: 0.002, repeats: true) { _ in MainActor.assumeIsolated { paint() } }
            RunLoop.main.add(watcher, forMode: .common)
            defer { watcher.invalidate() }
            let area = CGRect(x: target.frame.minX - screen.frame.minX + 40, y: screen.frame.maxY - target.frame.maxY + 40, width: 200, height: 150)
            try await startSelector(.captureArea)
            expect(turnedGreen, "a janela ficou verde com o seletor na tela")
            try await selectArea(area, on: screen)
            let image = try await expectCapture(CGSize(width: area.width * screen.backingScaleFactor, height: area.height * screen.backingScaleFactor),
                                                "área sobre a janela")
            let (r, g, b) = pixel(image, image.width / 2, image.height / 2)
            expect(r > 200 && g < 80 && b > 200, "a captura saiu magenta, de antes do seletor: \(r),\(g),\(b)")
        }

        await test("seletor: pede a frente de novo quando o macOS recusa") {
            try registerShortcut()
            defer {
                HotKeyCenter.shared.unregister(id: shortcutID)
                SelectionSession.skipNextActivation = false
            }
            try await goToOtherApp()
            SelectionSession.skipNextActivation = true // o primeiro pedido de frente não sai, como uma recusa do macOS
            let start = ProcessInfo.processInfo.systemUptime
            pressGlobal(kVK_F19)
            _ = try await waitTimed("o atalho abre o seletor", since: start) { overlays.count == NSScreen.screens.count }
            expect(!SelectionSession.skipNextActivation, "o primeiro pedido de frente foi o recusado")
            let ms = try await waitTimed("o seletor fica com o teclado", since: start) { NSApp.isActive && NSApp.keyWindow is OverlayWindow }
            expect(ms <= 700, "Printou na frente e seletor com o teclado em \(ms) ms (limite 700)")
            try await closeSelector("frente de novo")
            try await pause(300)
            expect(captures.isEmpty, "Esc: zero capturas, vieram \(captures.count)")
        }

        await test("seletor: atalho repetido aceita o arraste") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            guard let screen = NSScreen.screens.first else { throw Problem("nenhuma tela") }
            pressGlobal(kVK_F19)
            try await pause(10)
            pressGlobal(kVK_F19)
            try await wait("o atalho abre o seletor") { overlays.count == NSScreen.screens.count }
            try await pause(300)
            expect(overlays.count == NSScreen.screens.count, "1 seletor por monitor: \(overlays.count)")
            let area = CGRect(x: 140, y: 160, width: 200, height: 150)
            try await selectArea(area, on: screen)
            try await expectCapture(CGSize(width: area.width * screen.backingScaleFactor, height: area.height * screen.backingScaleFactor),
                                    "arraste depois do atalho repetido")
            removeCaptures()
        }

        await test("seletor: película parada e retângulo no arraste") {
            expect(Settings.shared.freezeScreen, "\"Congelar a tela\" ligado")
            let target = try targetWindow(size: CGSize(width: 331, height: 247))
            guard let screen = target.screen else { throw Problem("a janela de teste ficou fora da tela") }
            try await pause(200)
            try await startSelector(.captureArea)
            guard let overlay = overlays.first(where: { $0.frame == screen.frame }) else { throw Problem("sem seletor na tela") }
            let t = target.frame, s = screen.backingScaleFactor
            // Dentro: o centro da janela magenta. Fora: perto do canto de baixo à esquerda, longe dos botões da barra.
            let shotRect = CGRect(x: t.minX - screen.frame.minX, y: screen.frame.maxY - t.maxY, width: t.width, height: t.height)
            @MainActor func sample() async throws -> (inside: (Int, Int, Int), outside: (Int, Int, Int)) {
                let content = try await ScreenCapture.content()
                let shot = try await ScreenCapture.snapshot(screen: screen, content: content, sourceRect: shotRect)
                return (pixel(shot, Int(t.width / 2 * s), Int(t.height / 2 * s)), pixel(shot, Int(24 * s), Int((t.height - 24) * s)))
            }
            let idle = try await sample()
            expect(idle.inside.0 > 120 && abs(idle.inside.0 - idle.outside.0) <= 8,
                   "antes de pressionar, película uniforme: dentro \(idle.inside), fora \(idle.outside)")
            @MainActor func local(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x - overlay.frame.minX, y: y - overlay.frame.minY) }
            let a = local(t.midX - 60, t.midY + 40), b = local(t.midX + 60, t.midY - 40)
            post(.leftMouseDown, overlay, a)
            for k in [0.5, 1.0] {
                try await pause(20)
                post(.leftMouseDragged, overlay, CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k))
            }
            try await pause(150)
            let dragging = try await sample()
            expect(dragging.inside.0 >= idle.inside.0 + 8, "no arraste, a película sai de dentro: \(dragging.inside), antes \(idle.inside)")
            expect(dragging.inside.0 >= dragging.outside.0 + 50, "no arraste, o escurecimento fica fora: dentro \(dragging.inside), fora \(dragging.outside)")
            post(.leftMouseUp, overlay, b)
            try await wait("soltar o mouse fecha o seletor") { overlays.isEmpty }
            try await pause(300)
            removeCaptures()
        }

        await test("seletor: atalho repetido abre um só") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            let before = try logLines("captura").count
            pressGlobal(kVK_F19)
            try await pause(10)
            pressGlobal(kVK_F19)
            try await wait("o atalho abre o seletor") { overlays.count == NSScreen.screens.count }
            try await pause(400) // tempo de sobra para um segundo seletor, se houvesse
            expect(shortcutPresses == 2, "os 2 atalhos chegaram: \(shortcutPresses)")
            expect(overlays.count == NSScreen.screens.count, "1 seletor por monitor: \(overlays.count) janelas para \(NSScreen.screens.count) telas")
            pressGlobal(kVK_F19) // e com o seletor já aberto
            try await pause(400)
            expect(shortcutPresses == 3, "o 3º atalho chegou: \(shortcutPresses)")
            expect(overlays.count == NSScreen.screens.count, "com o seletor aberto, continua 1 por monitor: \(overlays.count)")
            let lines = try readyLines(since: before, "repetido")
            expect(lines.count == 1, "1 linha \"seletor pronto\", vieram \(lines.count)")
            try await closeSelector("repetido")
            try await pause(400)
            expect(overlays.isEmpty, "Esc fecha todos: \(overlays.count) janelas")
            expect(captures.isEmpty, "Esc: zero capturas, vieram \(captures.count)")
        }

        await test("seletor: falha na preparação libera o próximo") {
            try registerShortcut()
            defer {
                HotKeyCenter.shared.unregister(id: shortcutID)
                ScreenCapture.failNextPreparation = false
            }
            let before = try logLines("captura").count
            ScreenCapture.failNextPreparation = true
            pressGlobal(kVK_F19)
            let message = CaptureError.simulated.localizedDescription
            try await wait("o HUD mostra o erro") { HUD.visibleText == message }
            try await pause(300)
            expect(overlays.isEmpty, "nenhum seletor com a falha: \(overlays.count) janelas")
            let failed = try readyLines(since: before, "falha")
            expect(failed.isEmpty, "sem \"seletor pronto\" na falha: \(failed.count)")
            expect(!ScreenCapture.failNextPreparation, "a falha simulada vale para uma preparação só")
            pressGlobal(kVK_F19)
            try await wait("o atalho seguinte abre o seletor em todas as telas") { overlays.count == NSScreen.screens.count }
            expect(shortcutPresses == 2, "os 2 atalhos chegaram: \(shortcutPresses)")
            try await closeSelector("depois da falha")
        }
    }

    private static let shortcutID: UInt32 = 9_997
    private static var shortcutPresses = 0

    /// ⌃⌥⇧⌘F19 → "Capturar área", pelo `HotKeyCenter`, como o atalho de verdade.
    private static func registerShortcut() throws {
        shortcutPresses = 0
        let all = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        guard HotKeyCenter.shared.register(id: shortcutID, hotkey: Hotkey(keyCode: UInt32(kVK_F19), modifiers: all), handler: {
            shortcutPresses += 1
            CaptureCoordinator.shared.perform(.captureArea)
        }) else { throw Problem("⌃⌥⇧⌘F19 já está em uso") }
    }

    /// Espera fina (3 ms), para medir tempo: devolve os ms desde `start` (`systemUptime`).
    private static func waitTimed(_ what: String, since start: TimeInterval, _ ok: () -> Bool) async throws -> Int {
        while !ok() {
            guard ProcessInfo.processInfo.systemUptime - start < 4 else { throw Problem("não aconteceu: \(what)") }
            try await pause(3)
        }
        return Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded())
    }

    private static func closeSelector(_ what: String) async throws {
        try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
        try await wait("\(what): Esc fecha o seletor") { overlays.isEmpty }
    }

    /// Linhas `seletor pronto` gravadas depois das `before` primeiras da categoria `captura`.
    private static func readyLines(since before: Int, _ what: String) throws -> [(ms: Int, screens: Int)] {
        let format = #/seletor pronto ms=(\d+) fotos=(\d+) telas=(\d+)/#
        return try logLines("captura").dropFirst(before).compactMap { line in
            guard let match = line.wholeMatch(of: format), let ms = Int(match.1), let screens = Int(match.3) else {
                expect(false, "\(what): formato fixo: \(line)")
                return nil
            }
            return (ms, screens)
        }
    }

    /// Exatamente 1 linha `seletor pronto` nova, com `ms` ≤ 300 e `telas` igual ao número de monitores.
    private static func expectOneReady(_ what: String, since before: Int) async throws {
        try await pause(400) // o registro chega ao OSLogStore com atraso
        let lines = try readyLines(since: before, what)
        expect(lines.count == 1, "\(what): 1 linha \"seletor pronto\", vieram \(lines.count)")
        guard let line = lines.first else { return }
        expect(line.ms <= 300, "\(what): seletor pronto ms=\(line.ms) (limite 300)")
        expect(line.screens == NSScreen.screens.count, "\(what): telas=\(line.screens), esperado \(NSScreen.screens.count)")
    }

    /// Evento de mouse do sistema, num ponto global do Quartz (origem no topo esquerdo da tela principal).
    /// O deslocamento vai explícito: sem ele o sistema aplica a aceleração do mouse e o ponto final passa do pedido.
    private static func postSystemMouse(_ type: CGEventType, _ p: CGPoint) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        event?.setIntegerValueField(.mouseEventClickState, value: 1)
        let from = type == .leftMouseDown ? p : lastSystemMouse
        event?.setDoubleValueField(.mouseEventDeltaX, value: p.x - from.x)
        event?.setDoubleValueField(.mouseEventDeltaY, value: p.y - from.y)
        lastSystemMouse = p
        event?.post(tap: .cghidEventTap)
    }
    private static var lastSystemMouse = CGPoint.zero

    /// Leva o cursor ao ponto e espera o sistema assentá-lo, antes do pressionar.
    private static func parkSystemMouse(at p: CGPoint) async throws {
        let m = NSEvent.mouseLocation
        lastSystemMouse = CGPoint(x: m.x, y: NSScreen.primaryHeight - m.y)
        postSystemMouse(.mouseMoved, p)
        try await pause(80)
    }

    // MARK: Foto do editor com tudo desfeito

    private static func photo() async {
        await test("ui: foto do editor") {
            guard let path = argument(after: "--foto"), let width = argument(after: "--foto", offset: 2).flatMap(Double.init),
                  let height = argument(after: "--foto", offset: 3).flatMap(Double.init), (1...10_000).contains(width), (1...10_000).contains(height) else {
                throw Problem("uso: --foto <png> <largura> <altura>")
            }
            guard let image = readImage(URL(fileURLWithPath: path)) else { throw Problem("não consegui abrir \(path)") }
            guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor == 2 }) else { throw Problem("nenhuma tela Retina") }
            let editor = try await openEditor(image: image, scale: 2)
            let visible = screen.visibleFrame
            editor.window.setFrame(CGRect(x: (visible.midX - width / 2).rounded(), y: (visible.midY - height / 2).rounded(), width: width, height: height), display: true)
            try await pause(300)
            expect(editor.window.frame.size == CGSize(width: width, height: height), "tamanho da janela: \(editor.window.frame.size)")
            expect(editor.window.screen == screen && screen.frame.contains(editor.window.frame), "a janela cabe na tela Retina")
            try await key(kVK_ANSI_H, "h")
            try await draw(in: editor)
            try await key(kVK_ANSI_Z, "z", .command)
            try await wait("Desfazer apagado e Refazer aceso") {
                editor.doc.annotations.isEmpty && editor.doc.tool == .spotlight &&
                    find("Desfazer (⌘Z)", in: editor.window)?.enabled == false && find("Refazer (⇧⌘Z)", in: editor.window)?.enabled == true
            }
            try await pause(700) // fim das animações
            let f = editor.window.frame
            let rect = CGRect(x: f.minX - screen.frame.minX, y: screen.frame.maxY - f.maxY, width: f.width, height: f.height)
            let shot = try await ScreenCapture.snapshot(screen: screen, content: try await ScreenCapture.content(), sourceRect: rect)
            try Output.write(shot, scale: 2, to: folder.appendingPathComponent("foto.png"))
        }
    }

    // MARK: Resultado

    private struct Problem: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// Um teste só passa se nada do que ele confere falhar.
    private static func test(_ name: String, _ body: () async throws -> Void) async {
        if let filter = argument(after: "--so"), !name.localizedCaseInsensitiveContains(filter) { return }
        problems = []
        do {
            await reset()
            try await activate()
            try await body()
        } catch { problems.append("\(error)") }
        let found = problems
        await reset()
        report(name, found)
    }

    private static func report(_ name: String, _ problems: [String]) {
        ran += 1
        print("\(problems.isEmpty ? "PASS" : "FAIL")  \(name)\(problems.isEmpty ? "" : " — \(problems.joined(separator: "; "))")")
        if !problems.isEmpty { failures += 1 }
    }

    private static func expect(_ ok: Bool, _ what: String) { if !ok { problems.append(what) } }

    private static func pause(_ ms: Int) async throws { try await Task.sleep(for: .milliseconds(ms)) }

    private static func wait(_ what: String, _ seconds: Double = 4, _ ok: () -> Bool) async throws {
        let limit = Date().addingTimeInterval(seconds)
        while !ok() {
            guard Date() < limit else { throw Problem("não aconteceu: \(what)") }
            try await pause(20)
        }
    }

    private static func argument(after flag: String, offset: Int = 1) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag), i + offset < args.count else { return nil }
        return args[i + offset]
    }

    /// Fecha tudo o que um teste deixou aberto, mesmo que ele tenha falhado no meio.
    private static func reset() async {
        if NSApp.modalWindow != nil {
            NSApp.abortModal()
            wake()
            try? await wait("diálogo fechado") { NSApp.modalWindow == nil }
        }
        for window in overlays {
            if let escape = keyEvent(kVK_Escape, "\u{1b}", [], .keyDown, window) { window.sendEvent(escape) }
        }
        AllInOneBar.close()
        if RecordingController.shared.isRecording {
            RecordingController.shared.stop()
            try? await wait("gravação encerrada", 8) { !RecordingController.shared.isRecording }
        }
        for window in NSApp.windows where window.isVisible {
            if let sheet = window.attachedSheet {
                (sheet as? NSSavePanel)?.cancel(nil)
                if window.attachedSheet != nil { window.endSheet(sheet, returnCode: .cancel) }
            }
            // Inclui os painéis da rolagem e da gravação e as janelas de teste.
            if window.windowController != nil || window is TargetWindow { window.close() } else if window is EscapablePanel { window.cancelOperation(nil) }
        }
        try? await pause(150)
        removeCaptures()
    }

    private static func activate() async throws {
        NSApp.activate(ignoringOtherApps: true)
        try await wait("o Printou fica ativo") { NSApp.isActive }
    }

    /// Quem está usando o Mac pode tomar o foco no meio do teste: devolve o foco e avisa.
    private static func recoverFocus() async throws {
        guard !NSApp.isActive else { return }
        print("NOTA  outro app tomou o foco; voltando")
        try await activate()
        try await pause(200)
    }

    private static func goToOtherApp() async throws {
        guard let other = previousApp ?? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
              other != .current else { throw Problem("nenhum outro app aberto") }
        NSApp.yieldActivation(to: other)
        other.activate()
        try await wait("ir para o outro app") { !NSApp.isActive }
        try await pause(500)
    }

    // MARK: Eventos, só para as janelas deste processo

    private static func post(_ type: NSEvent.EventType, _ window: NSWindow, _ p: CGPoint) {
        if let event = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                          pressure: type == .leftMouseUp ? 0 : 1) {
            NSApp.postEvent(event, atStart: false)
        }
    }

    private static func wake() {
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                          context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(event, atStart: false) }
    }

    private static func click(_ window: NSWindow, at p: CGPoint) async throws {
        post(.leftMouseDown, window, p)
        try await pause(30)
        post(.leftMouseUp, window, p)
        try await pause(60)
    }

    private static func drag(_ window: NSWindow, from a: CGPoint, to b: CGPoint) async throws {
        post(.leftMouseDown, window, a)
        for t in [0.3, 0.7, 1.0] {
            try await pause(20)
            post(.leftMouseDragged, window, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        try await pause(20)
        post(.leftMouseUp, window, b)
        try await pause(60)
    }

    /// ⌃⌥⇧⌘ + tecla de função, pelo sistema, como um atalho global de verdade.
    private static func pressGlobal(_ code: Int) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)
            event?.flags = [.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn] // teclas F levam o fn
            event?.post(tap: .cghidEventTap)
        }
        // Solta os modificadores no sistema: sem isto ⌃⌥⇧⌘ ficam presos para quem usa o Mac e para os testes seguintes.
        let release = CGEvent(source: nil)
        release?.type = .flagsChanged
        release?.flags = []
        release?.post(tap: .cghidEventTap)
    }

    private static func keyEvent(_ code: Int, _ text: String, _ flags: NSEvent.ModifierFlags, _ type: NSEvent.EventType, _ window: NSWindow) -> NSEvent? {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                         isARepeat: false, keyCode: UInt16(code))
    }

    /// A tecla vai para a janela que está com o teclado, como a de verdade.
    /// `on`: classe que essa janela precisa ter; aí o foco é parte do que se testa e ninguém o devolve.
    private static func key(_ code: Int, _ text: String, _ flags: NSEvent.ModifierFlags = [], on kind: NSWindow.Type? = nil) async throws {
        if kind == nil { try await recoverFocus() }
        try await wait("uma janela com o teclado\(kind.map { " (\($0))" } ?? "")") {
            NSApp.keyWindow.map { w in kind.map { type(of: w) == $0 } ?? true } ?? false
        }
        guard let window = NSApp.keyWindow else { throw Problem("nenhuma janela com o teclado") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = keyEvent(code, text, flags, type, window) { NSApp.postEvent(event, atStart: false) }
            try await pause(20)
        }
        try await pause(40)
    }

    // MARK: Botões e textos, pela árvore de acessibilidade do próprio processo

    private struct Element {
        let label: String, help: String, text: String
        let frame: CGRect // coordenadas globais do Cocoa
        let enabled: Bool
    }

    private static func elements(in window: NSWindow) -> [Element] {
        guard let root = window.contentView else { return [] }
        return elements(root, depth: 0)
    }

    private static func elements(_ object: NSObject, depth: Int) -> [Element] {
        func read(_ key: String) -> Any? { object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil }
        guard depth < 20 else { return [] }
        let element = Element(label: read("accessibilityLabel") as? String ?? "", help: read("accessibilityHelp") as? String ?? "",
                              text: read("accessibilityValue") as? String ?? "",
                              frame: (read("accessibilityFrame") as? NSValue)?.rectValue ?? .zero,
                              enabled: read("isAccessibilityEnabled") as? Bool ?? false)
        let children = read("accessibilityChildren") as? [NSObject] ?? []
        return [element] + children.flatMap { elements($0, depth: depth + 1) }
    }

    private static func find(_ name: String, in window: NSWindow) -> Element? {
        elements(in: window).first { $0.label == name || $0.help == name }
    }

    private static func click(button name: String, in window: NSWindow) async throws {
        try await recoverFocus()
        try await wait("botão \"\(name)\"") { find(name, in: window)?.enabled == true }
        guard let element = find(name, in: window) else { throw Problem("sem o botão \"\(name)\"") }
        try await click(window, at: window.convertPoint(fromScreen: element.frame.center))
    }

    private static func waitPanel(_ button: String) async throws -> NSWindow {
        let panels = { NSApp.windows.filter { $0.isVisible && $0 is EscapablePanel && find(button, in: $0) != nil } }
        try await wait("barra com \"\(button)\"", 8) { !panels().isEmpty }
        guard let panel = panels().first else { throw Problem("sem a barra com \"\(button)\"") }
        try await pause(200)
        return panel
    }

    private static func buttons(in view: NSView?) -> [NSButton] {
        guard let view else { return [] }
        if let button = view as? NSButton { return button.title.isEmpty || button.isHidden ? [] : [button] }
        return view.subviews.flatMap { buttons(in: $0) }
    }

    private static func texts(in view: NSView?) -> [String] {
        guard let view else { return [] }
        return ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap { texts(in: $0) }
    }

    /// Botão de um alerta (folha ou modal).
    private static func click(button title: String, sheet: NSWindow) async throws {
        guard let button = buttons(in: sheet.contentView).first(where: { $0.title == title }) else { throw Problem("a pergunta não tem \"\(title)\"") }
        try await click(sheet, at: button.convert(button.bounds.center, to: nil))
    }

    // MARK: Editor

    private enum Way: CaseIterable { case button, commandW }

    private struct Editor {
        let controller: EditorWindowController
        let window: NSWindow
        let canvas: CanvasView
        var doc: EditorDocument { controller.doc }
        var item: CaptureItem { controller.item }

        /// Ponto da janela a essa distância do centro da imagem (y para baixo).
        @MainActor func point(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            let i = canvas.insets, b = canvas.bounds
            return canvas.convert(CGPoint(x: (i.left + b.width - i.right) / 2 + dx, y: (i.top + b.height - i.bottom) / 2 + dy), to: nil)
        }
    }

    private static func openEditor(image: CGImage? = nil, scale: CGFloat = 1, saved: Bool = true, name: String? = nil) async throws -> Editor {
        guard let image = image ?? sampleImage() else { throw Problem("não consegui criar a imagem de teste") }
        let known = NSApp.windows
        let url = (saved ? work : Output.tempFolder).appendingPathComponent(name ?? "editor-\(UUID().uuidString.prefix(6))").appendingPathExtension("png")
        EditorWindowController.open(item: CaptureItem(kind: .image, image: image, fileURL: url, scale: scale, isInUserFolder: saved))
        guard let window = NSApp.windows.first(where: { $0.windowController is EditorWindowController && !known.contains($0) }),
              let controller = window.windowController as? EditorWindowController,
              let canvas = window.contentView?.subviews.compactMap({ $0 as? CanvasView }).first else { throw Problem("o editor não abriu") }
        try await activate()
        try await wait("o editor fica ativo") { window.isKeyWindow }
        try await pause(100)
        return Editor(controller: controller, window: window, canvas: canvas)
    }

    /// Verde e azul em faixas, 400 × 300: qualquer anotação vermelha aparece.
    private static func sampleImage() -> CGImage? {
        guard let ctx = makeTopLeftContext(width: 400, height: 300) else { return nil }
        for i in 0..<10 {
            ctx.setFillColor(CGColor(red: 0, green: i % 2 == 0 ? 0.6 : 0.3, blue: CGFloat(i) / 10, alpha: 1))
            ctx.fill(CGRect(x: 0, y: i * 30, width: 400, height: 30))
        }
        return ctx.makeImage()
    }

    private static func draw(in editor: Editor, tool: AnnotationTool = .spotlight, from a: (CGFloat, CGFloat) = (-80, -60),
                             to b: (CGFloat, CGFloat) = (80, 60)) async throws {
        editor.doc.tool = tool
        let count = editor.doc.annotations.count
        try await drag(editor.window, from: editor.point(a.0, a.1), to: editor.point(b.0, b.1))
        if tool != .crop { try await wait("desenhar 1 objeto") { editor.doc.annotations.count == count + 1 } }
    }

    private static func beginText(in editor: Editor) async throws {
        editor.doc.tool = .text
        try await click(editor.window, at: editor.point(-50, 0))
        try await wait("campo de texto aberto") { editor.canvas.subviews.contains { $0 is NSTextField } }
    }

    private static func same(_ a: [Annotation], _ b: [Annotation]) -> Bool {
        a.elementsEqual(b) { $0.id == $1.id && $0.hasSameContent(as: $1) }
    }

    private static func close(_ editor: Editor, _ way: Way) async throws {
        switch way {
        case .button:
            guard let button = editor.window.standardWindowButton(.closeButton) else { throw Problem("janela sem o X") }
            try await click(editor.window, at: button.convert(button.bounds.center, to: nil))
        case .commandW:
            try await key(kVK_ANSI_W, "w", .command)
        }
    }

    private static func expectCloses(_ editor: Editor, _ way: Way, _ what: String) async throws {
        let before = sheets
        try await close(editor, way)
        try await wait("\(what): fechar (\(way))") { !editor.window.isVisible }
        expect(sheets == before && NSApp.modalWindow == nil, "\(what): zero perguntas (\(way))")
    }

    @discardableResult
    private static func expectAsks(_ editor: Editor, _ way: Way, _ what: String) async throws -> NSWindow {
        let before = sheets
        try await close(editor, way)
        try await wait("\(what): perguntar (\(way))") { editor.window.attachedSheet != nil }
        guard let sheet = editor.window.attachedSheet else { throw Problem("\(what): sem a pergunta") }
        try await pause(350) // a folha termina de descer
        expect(sheets == before + 1 && editor.window.isVisible, "\(what): 1 pergunta, com o editor aberto (\(way))")
        return sheet
    }

    // MARK: Diálogos modais de verdade do app

    private enum Dialog: CaseIterable { case history, preset, folder }

    private static func open(_ dialog: Dialog) async throws -> NSWindow {
        switch dialog {
        case .history:
            // Modelo sem itens: mesmo um "Limpar" por engano não apagaria nada.
            // Fora de uma Task, como num clique: dentro dela, o diálogo pararia a fila principal.
            RunLoop.main.perform { MainActor.assumeIsolated { HistoryModel().clearAll() } }
            wake()
        case .preset:
            let editor = try await openEditor()
            editor.doc.background = EditorBackground()
            try await click(button: "Fundo (B)", in: editor.window)
            let name = "Salvar o fundo atual como preset…"
            let popover = { NSApp.windows.first { $0.isVisible && $0 !== editor.window && find(name, in: $0) != nil } }
            try await wait("opções de fundo") { popover() != nil }
            try await pause(300)
            guard let window = popover() else { throw Problem("sem as opções de fundo") }
            try await click(button: name, in: window)
        case .folder:
            SettingsWindowController.show()
            guard let window = NSApp.windows.first(where: { $0.windowController is SettingsWindowController }) else { throw Problem("sem os Ajustes") }
            try await pause(500) // a lista termina de montar e os botões param no lugar
            try await click(button: "Escolher…", in: window)
        }
        try await wait("\(dialog): diálogo aberto") { NSApp.modalWindow?.isVisible == true }
        guard let window = NSApp.modalWindow else { throw Problem("\(dialog): sem diálogo") }
        try await pause(200)
        switch dialog {
        case .history: expect(texts(in: window.contentView).contains("Limpar o histórico?"), "é o diálogo do histórico")
        case .preset: expect(texts(in: window.contentView).contains("Nome do preset"), "é o diálogo do preset")
        case .folder: expect((window as? NSOpenPanel)?.canChooseDirectories == true, "é a escolha de pasta")
        }
        return window
    }

    /// Responde "Cancelar".
    private static func answer(_ dialog: Dialog) async throws {
        guard let window = NSApp.modalWindow else { throw Problem("\(dialog): já fechou") }
        if let panel = window as? NSOpenPanel { panel.cancel(nil) } else { try await click(button: "Cancelar", sheet: window) }
        try await wait("\(dialog): fecha com Cancelar") { NSApp.modalWindow == nil }
    }

    // MARK: Captura

    private static var overlays: [NSWindow] { NSApp.windows.filter { $0 is OverlayWindow && $0.isVisible } }

    /// Capturas entregues: a pasta temporária é só deste teste.
    private static var captures: [URL] { files(in: Output.tempFolder).filter { $0.pathExtension != "" && !$0.hasDirectoryPath } }

    private static func files(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private static func removeCaptures() { captures.forEach { try? FileManager.default.removeItem(at: $0) } }

    private static func startSelector(_ action: HotkeyAction) async throws {
        try await pause(100)
        CaptureCoordinator.shared.perform(action)
        try await wait("\(action): seletor em todas as telas", 8) { overlays.count == NSScreen.screens.count }
        try await pause(150)
    }

    /// `rect` em pontos, com origem no topo esquerdo da tela.
    private static func selectArea(_ rect: CGRect, on screen: NSScreen) async throws {
        guard let overlay = overlays.first(where: { $0.frame == screen.frame }) else { throw Problem("sem seletor na tela") }
        let h = overlay.frame.height
        try await drag(overlay, from: CGPoint(x: rect.minX, y: h - rect.minY), to: CGPoint(x: rect.maxX, y: h - rect.maxY))
        try await wait("soltar o mouse fecha o seletor") { overlays.isEmpty }
        // O mouse continua andando: com um diálogo aberto, o AppKit ainda entrega o movimento à janela já fechada.
        for x in [10.0, 20, 30] { post(.mouseMoved, overlay, CGPoint(x: x, y: 40)) }
        try await pause(60)
    }

    private static func clickOverlay(at global: CGPoint) async throws {
        guard let overlay = overlays.first(where: { $0.frame.contains(global) }) else { throw Problem("sem seletor no ponto") }
        try await click(overlay, at: overlay.convertPoint(fromScreen: global))
        try await wait("o clique fecha o seletor") { overlays.isEmpty }
    }

    @discardableResult
    private static func expectCapture(_ size: CGSize, _ what: String) async throws -> CGImage {
        try await wait("\(what): entregar a captura") { !captures.isEmpty }
        try await pause(250)
        expect(captures.count == 1, "\(what): 1 imagem, vieram \(captures.count)")
        guard let image = captures.first.flatMap(readImage) else { throw Problem("\(what): imagem ilegível") }
        expect(image.pixelSize == size, "\(what): \(image.pixelSize), esperado \(size)")
        return image
    }

    /// 1 imagem do tamanho exato do último pressionar-arrastar que o sistema entregou ao seletor, arredondado para fora até o ponto inteiro.
    private static func expectCaptureOfDrag(_ mouse: OverlayMouse, on screen: NSScreen, _ what: String) async throws {
        try await wait("\(what): entregar a captura") { !captures.isEmpty }
        try await pause(250)
        expect(captures.count == 1, "\(what): 1 imagem, vieram \(captures.count)")
        guard let image = captures.first.flatMap(readImage) else { throw Problem("\(what): imagem ilegível") }
        guard let drag = mouse.lastDrag else { throw Problem("\(what): nenhum pressionar e soltar chegou ao seletor — \(mouse.summary)") }
        // O arraste entregue é o pedido (213 × 141 pt), com o desvio dos eventos simulados (até 4 pt visto nas rodadas).
        expect(abs(drag.width - 213) <= 6 && abs(drag.height - 141) <= 6, "\(what): arraste entregue \(drag.size) pt, pedido 213 × 141 pt (±6)")
        let got = CGSize(width: image.pixelSize.width / screen.backingScaleFactor, height: image.pixelSize.height / screen.backingScaleFactor)
        expect(got == drag.integral.size,
               "\(what): captura \(got) pt, arraste entregue ao seletor \(drag) pt (inteiro: \(drag.integral.size)) — \(mouse.summary)")
    }

    /// Pressionar, arrastar e soltar que chegam a este processo, com o ponto global (AppKit) de cada um.
    @MainActor private final class OverlayMouse {
        struct Event { let type: NSEvent.EventType; let point: CGPoint; let overlay: Bool; let active: Bool }
        private(set) var events: [Event] = []
        private var monitor: Any?

        init() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated {
                    let point = event.window.map { $0.convertPoint(toScreen: event.locationInWindow) } ?? event.locationInWindow
                    self?.events.append(Event(type: event.type, point: point, overlay: event.window is OverlayWindow, active: NSApp.isActive))
                }
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Retângulo entre o último pressionar e o último arrastar antes do último soltar, numa janela do seletor.
        /// O retângulo do seletor termina no último ponto arrastado: o soltar não o muda.
        var lastDrag: CGRect? {
            guard let upIndex = events.lastIndex(where: { $0.overlay && $0.type == .leftMouseUp }),
                  let downIndex = events[..<upIndex].lastIndex(where: { $0.overlay && $0.type == .leftMouseDown }) else { return nil }
            let down = events[downIndex].point
            let end = events[downIndex..<upIndex].last(where: { $0.overlay && $0.type == .leftMouseDragged })?.point ?? down
            return CGRect(x: min(down.x, end.x), y: min(down.y, end.y), width: abs(end.x - down.x), height: abs(end.y - down.y))
        }

        var summary: String {
            events.isEmpty ? "nenhum" : events.map {
                "\($0.type.rawValue)@\($0.overlay ? "seletor" : "outra")/ativo=\($0.active)/\(String(format: "%.1f,%.1f", $0.point.x, $0.point.y))"
            }.joined(separator: " ")
        }
    }

    private final class TargetWindow: NSWindow {}

    /// Janela própria para ser capturada, no canto da primeira tela, longe dos diálogos (que abrem no centro).
    private static func targetWindow(size: CGSize) throws -> NSWindow {
        guard let screen = NSScreen.screens.first else { throw Problem("nenhuma tela") }
        let window = TargetWindow(contentRect: CGRect(origin: CGPoint(x: screen.visibleFrame.minX + 60, y: screen.visibleFrame.minY + 140), size: size),
                                  styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
        window.level = .floating
        window.orderFrontRegardless()
        return window
    }

    /// Blocos irregulares que rolam, para a costura ter o que alinhar.
    private final class StripesView: NSView {
        var offset: CGFloat = 0 { didSet { needsDisplay = true } }
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            NSColor.white.setFill()
            bounds.fill()
            for row in 0..<120 {
                var seed = UInt32(row &* 7919 &+ 13)
                for column in 0..<12 {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    NSColor(srgbRed: CGFloat(seed >> 24) / 255, green: CGFloat((seed >> 16) & 255) / 255, blue: CGFloat((seed >> 8) & 255) / 255, alpha: 1).setFill()
                    CGRect(x: CGFloat(column) * 32, y: CGFloat(row) * 11 - offset, width: 28, height: 9).fill()
                }
            }
        }
    }

    private static func readImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> (Int, Int, Int) {
        guard let crop = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)), let ctx = makeTopLeftContext(width: 1, height: 1) else { return (-1, -1, -1) }
        drawImageTopLeft(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1), ctx: ctx)
        guard let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return (-1, -1, -1) }
        return (Int(p[0]), Int(p[1]), Int(p[2]))
    }

    private static func isRed(_ p: (Int, Int, Int)) -> Bool { p.0 > 200 && p.1 < 120 && p.2 < 120 }

    // MARK: Log

    private static func logLines(_ category: String = "editor") throws -> [String] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        return try store.getEntries(matching: NSPredicate(format: "subsystem == %@ AND category == %@", "app.printou.Printou", category))
            .compactMap { $0 as? OSLogEntryLog }
            .map { $0.level == .notice ? $0.composedMessage : "nível errado: \($0.composedMessage)" }
    }

    private static func click(_ editor: Editor, _ tool: String, active: String, modal: String = "nenhum", selector: String = "nao") -> String {
        "clique janela=\(editor.window.windowNumber) ferramenta=\(tool) ativa=\(active) modal=\(modal) seletor=\(selector)"
    }

    /// As linhas novas são exatamente estas, nem mais nem menos. `only`: olha só as que começam assim.
    private static func expectLog(_ what: String, _ lines: [String], only: String = "", _ action: () async throws -> Void) async throws {
        let before = try logLines().count
        try await action()
        try await pause(400)
        let new = try logLines().dropFirst(before).filter { only.isEmpty || $0.hasPrefix(only) }
        expect(Array(new) == lines, "\(what): \(Array(new)), esperado \(lines)")
    }
}
