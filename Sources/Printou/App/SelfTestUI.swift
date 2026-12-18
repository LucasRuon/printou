import AppKit
import Carbon.HIToolbox
import ImageIO
import OSLog

/// UI tests: PrintouTeste --selftest-ui <folder> [--so <name substring>].
/// Opens windows, captures the screen, and targets events at this process's own windows.
/// Leaves the clipboard, capture folder, and installed app's history untouched.
/// --foto <png> <width> <height> saves the editor after undoing all changes to <folder>/foto.png.
@MainActor
enum SelfTestUI {
    private static var failures = 0
    private static var ran = 0
    private static var problems: [String] = []
    /// Number of sheets shown so far.
    private static var sheets = 0
    private static var previousApp: NSRunningApplication?
    private static var folder = FileManager.default.temporaryDirectory.appendingPathComponent("printou-selftest-ui", isDirectory: true)
    /// Delete all files created by the test when it finishes.
    private static var work: URL { folder.appendingPathComponent("temporary", isDirectory: true) }
    private static let prefix = "PrintouTeste-\(UUID().uuidString.prefix(8))"
    nonisolated private static let timeLimit = 240.0

    static func run(_ app: NSApplication) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        // Never run against the installed app's preferences or history.
        guard Bundle.main.bundleIdentifier == nil, ProcessInfo.processInfo.processName == "PrintouTeste" else {
            print("FAIL  ui: run a copy of the executable named PrintouTeste")
            exit(1)
        }
        if let value = argument(after: "--selftest-ui"), !value.hasPrefix("--") { folder = URL(fileURLWithPath: value, isDirectory: true) }
        guard !NSScreen.screens.isEmpty else {
            print("FAIL  ui: no display connected")
            exit(1)
        }
        cleanFiles() // remove files left behind by an interrupted run
        do {
            try FileManager.default.createDirectory(at: work.appendingPathComponent("captures"), withIntermediateDirectories: true)
        } catch {
            print("FAIL  ui: couldn’t create \(work.path) — \(error.localizedDescription)")
            exit(1)
        }
        configure()
        let warming = SelectionSession.warmUp() // match app startup

        let doomed = work
        DispatchQueue.global().asyncAfter(deadline: .now() + timeLimit) {
            print("FAIL  ui: time limit of \(Int(timeLimit)) s exceeded")
            try? FileManager.default.removeItem(at: doomed)
            _exit(1)
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        app.setActivationPolicy(.accessory)
        // Ask SwiftUI to build the accessibility tree so the test can find buttons on screen.
        app.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true), with: "AXEnhancedUserInterface")
        app.mainMenu = MainMenu.build()
        NotificationCenter.default.addObserver(forName: NSWindow.willBeginSheetNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { sheets += 1 }
        }
        Task {
            await warming?.value // in normal use, the first shortcut comes well after startup
            if CommandLine.arguments.contains("--foto") { await photo() } else { await all() }
            cleanFiles()
            print(failures == 0 ? "RESULT: all passed" : "RESULT: \(failures) failure(s)")
            exit(failures == 0 ? 0 : 1)
        }
        app.run()
        exit(1)
    }

    /// Use the PrintouTeste domain. Disable sounds and clipboard access and keep files in the test folder.
    private static func configure() {
        Output.tempFolder = work.appendingPathComponent("captures", isDirectory: true)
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
        if ran == 0 { report("ui: no matching test", ["--so found no matches"]) }
    }

    // MARK: S1 - Undo everything and close

    private static func testClosing() async {
        await test("ui: close immediately with the close button or ⌘W") {
            for way in Way.allCases {
                let undone = try await openEditor()
                try await draw(in: undone)
                try await click(button: "Undo (⌘Z)", in: undone.window)
                try await wait("undo") { undone.doc.annotations.isEmpty }
                try await expectCloses(undone, way, "one spotlight, one undo")
            }
            let deleted = try await openEditor()
            try await draw(in: deleted)
            deleted.doc.tool = .select
            try await click(deleted.window, at: deleted.point(40, 30))
            try await key(kVK_Delete, "\u{7f}")
            try await wait("Delete removes the object") { deleted.doc.annotations.isEmpty }
            try await expectCloses(deleted, .button, "draw and delete")

            let background = try await openEditor()
            try await key(kVK_ANSI_B, "b")
            try await wait("background on") { background.doc.background != nil }
            try await key(kVK_ANSI_B, "b")
            try await wait("background off") { background.doc.background == nil }
            try await expectCloses(background, .button, "toggle background on and off")

            let cropped = try await openEditor()
            try await draw(in: cropped, tool: .crop)
            expect(cropped.doc.isCropped, "image cropped")
            try await click(button: "Undo Crop", in: cropped.window)
            try await wait("crop undone") { !cropped.doc.isCropped }
            try await expectCloses(cropped, .button, "crop and undo crop")

            let saved = try await openEditor()
            try await draw(in: saved)
            try await key(kVK_ANSI_S, "s", .command)
            try await wait("⌘S saved the file") { FileManager.default.fileExists(atPath: saved.item.fileURL.path) }
            try await draw(in: saved)
            try await key(kVK_ANSI_Z, "z", .command)
            try await wait("back to saved state") { saved.doc.annotations.count == 1 }
            try await expectCloses(saved, .button, "matches the last save")

            Settings.shared.autoExpandCanvas = true
            defer { Settings.shared.autoExpandCanvas = false }
            let expanded = try await openEditor()
            let original = expanded.doc.base.pixelSize
            try await draw(in: expanded, tool: .rectangle, from: (-150, -100), to: (260, 60))
            try await wait("canvas expanded") { expanded.doc.base.pixelSize != original }
            try await key(kVK_ANSI_Z, "z", .command)
            try await wait("canvas restored") { expanded.doc.base.pixelSize == original && expanded.doc.annotations.isEmpty }
            try await expectCloses(expanded, .button, "previously expanded canvas")
        }

        await test("ui: draw after undoing everything") {
            let editor = try await openEditor()
            try await click(button: "Spotlight (H)", in: editor.window)
            try await wait("Spotlight tool") { editor.doc.tool == .spotlight }
            try await drag(editor.window, from: editor.point(-60, -40), to: editor.point(60, 40))
            try await wait("one spotlight") { editor.doc.annotations.count == 1 }
            try await click(button: "Undo (⌘Z)", in: editor.window)
            try await wait("all changes undone") { editor.doc.annotations.isEmpty }
            try await wait("Undo disabled and Redo enabled") {
                find("Undo (⌘Z)", in: editor.window)?.enabled == false && find("Redo (⇧⌘Z)", in: editor.window)?.enabled == true
            }
            try await drag(editor.window, from: editor.point(-80, -50), to: editor.point(50, 60))
            try await pause(150)
            expect(editor.doc.annotations.map(\.kind) == [.spotlight], "drag adds exactly one spotlight: \(editor.doc.annotations.count)")
        }

        await test("ui: close while typing text") {
            let typed = try await openEditor()
            try await beginText(in: typed)
            try await key(kVK_ANSI_O, "o")
            try await key(kVK_ANSI_I, "i")
            expect(typed.doc.annotations.isEmpty, "still editing the text")
            try await expectAsks(typed, .button, "\"oi\" without Return")
            expect(typed.doc.annotations.map(\.kind) == [.text] && typed.doc.annotations.first?.text == "oi",
                   "one \"oi\" text object: \(typed.doc.annotations.map(\.text))")

            let empty = try await openEditor()
            try await beginText(in: empty)
            try await expectCloses(empty, .button, "empty field")
            expect(empty.doc.annotations.isEmpty, "empty field does not create an object")
        }

        await test("ui: all four save paths") {
            let image = try await openEditor()
            let project = try await openEditor()
            project.controller.projectURL = work.appendingPathComponent("save.printou")
            for (editor, url, name) in [(image, image.item.fileURL, "Save image"),
                                        (project, work.appendingPathComponent("save.printou"), "Save project")] {
                editor.window.makeKeyAndOrderFront(nil)
                try await draw(in: editor)
                expect(editor.doc.isDirty, "\(name): unsaved changes before saving")
                try await key(kVK_ANSI_S, "s", .command)
                try await wait("\(name): file saved") { FileManager.default.fileExists(atPath: url.path) }
                expect(!editor.doc.isDirty, "\(name) clears the dirty flag")
                try await expectCloses(editor, .button, name)
            }
            // The panel suggests the capture name. A .printou extension selects the project format.
            for (file, suggested, name) in [("save-as.png", "save-as", "Save as image"), ("save-as.printou", "save-as.printou", "Save as project")] {
                let editor = try await openEditor(saved: false, name: suggested)
                try await draw(in: editor)
                expect(editor.doc.isDirty, "\(name): unsaved changes before saving")
                try await click(button: "Save As…", in: editor.window)
                try await wait("\(name): save panel") { editor.window.attachedSheet is NSSavePanel }
                guard let panel = editor.window.attachedSheet as? NSSavePanel else { throw Problem("\(name): missing save panel") }
                try await pause(400)
                let url = work.appendingPathComponent(file)
                try await wait("\(name): panel destination, \(panel.url?.lastPathComponent ?? "none")") { panel.url?.lastPathComponent == file }
                // The buttons live in a separate process. Respond via AppKit with the destination selected by the panel.
                editor.window.endSheet(panel, returnCode: .OK)
                try await wait("\(name): file saved") { FileManager.default.fileExists(atPath: url.path) }
                try await wait("\(name): panel closed") { editor.window.attachedSheet == nil }
                expect(file.hasSuffix(".png") ? readImage(url) != nil : (try? PrintouProject.read(from: url)) != nil, "\(name): file format")
                expect(!editor.doc.isDirty, "\(name) clears the dirty flag")
                try await expectCloses(editor, .button, name)
            }
        }
    }

    // MARK: S2 - Window-specific save prompts

    private static func testQuestion() async {
        await test("ui: save prompt attached to its window") {
            for way in Way.allCases {
                let editor = try await openEditor()
                try await draw(in: editor)
                let sheet = try await expectAsks(editor, way, "modified")
                expect(texts(in: sheet.contentView).contains("Save changes?"), "\(way): prompt text")
                let titles = buttons(in: sheet.contentView).map(\.title)
                expect(titles.count == 3 && Set(titles) == ["Save", "Cancel", "Discard"], "\(way): buttons \(titles)")
                expect(sheet.sheetParent === editor.window, "\(way): attached to this editor")
                expect(NSApp.modalWindow == nil, "\(way): no app-modal dialog")
            }
        }

        await test("ui: choose Save in the prompt") {
            // Test all three ⌘S destinations: the original file, the captures folder for temporary files, and a project.
            for kind in ["file", "temporary", "project"] {
                let editor = try await openEditor(saved: kind != "temporary")
                let project = work.appendingPathComponent("prompt.printou")
                if kind == "project" { editor.controller.projectURL = project }
                let before = Set(files(in: work))
                try await draw(in: editor, tool: .filledRectangle)
                let sheet = try await expectAsks(editor, .button, kind)
                try await click(button: "Save", sheet: sheet)
                try await wait("\(kind): closes after Save") { !editor.window.isVisible }
                if kind == "project" {
                    let read = try PrintouProject.read(from: project).makeDocument()
                    expect(read?.annotations.map(\.kind) == [.filledRectangle], "project saved with annotation")
                    continue
                }
                let created = Set(files(in: work)).subtracting(before)
                expect(created.count == 1 && created.first?.lastPathComponent == editor.item.fileURL.lastPathComponent,
                       "\(kind): write one file to the ⌘S destination: \(created.map(\.lastPathComponent))")
                expect(editor.item.fileURL.deletingLastPathComponent().lastPathComponent == work.lastPathComponent, "\(kind): destination folder")
                guard let image = readImage(editor.item.fileURL) else { throw Problem("\(kind): unreadable file") }
                expect(image.pixelSize == editor.doc.base.pixelSize, "\(kind): image size")
                expect(isRed(pixel(image, 200, 150)) && !isRed(pixel(editor.doc.base, 200, 150)), "\(kind): annotation rendered in pixels")
                expect(pixel(image, 5, 5) == pixel(editor.doc.base, 5, 5), "\(kind): remaining pixels match the original")
            }
        }

        await test("ui: save failure from prompt") {
            let editor = try await openEditor()
            editor.item.fileURL = work.appendingPathComponent("does-not-exist/image.png")
            try await draw(in: editor)
            let before = editor.doc.annotations
            let sheet = try await expectAsks(editor, .button, "failure")
            try await click(button: "Save", sheet: sheet)
            try await wait("\"Couldn’t save\" warning") {
                NSApp.windows.contains { w in w.isVisible && elements(in: w).contains { $0.text.hasPrefix("Couldn’t save") } }
            }
            try await wait("prompt dismissed") { editor.window.attachedSheet == nil }
            try await pause(300)
            expect(editor.window.isVisible, "editor stays open")
            expect(same(editor.doc.annotations, before) && editor.doc.isDirty, "annotations preserved")
        }

        await test("ui: Cancel and Esc dismiss prompt") {
            let editor = try await openEditor()
            try await draw(in: editor)
            for answer in ["Cancel", "Esc"] {
                let before = editor.doc.annotations
                let sheet = try await expectAsks(editor, .button, answer)
                if answer == "Esc" { try await key(kVK_Escape, "\u{1b}") } else { try await click(button: answer, sheet: sheet) }
                try await wait("\(answer): prompt dismissed") { editor.window.attachedSheet == nil }
                try await pause(200)
                expect(editor.window.isVisible, "\(answer): editor stays open")
                expect(same(editor.doc.annotations, before), "\(answer): same annotations")
                try await drag(editor.window, from: editor.point(-90, -60), to: editor.point(-20, 10))
                try await pause(150)
                expect(editor.doc.annotations.count == before.count + 1, "\(answer): next drag adds one object")
            }
        }

        await test("ui: choose Discard in the prompt") {
            let editor = try await openEditor()
            let original = Data((0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
            try original.write(to: editor.item.fileURL)
            try await draw(in: editor)
            let sheet = try await expectAsks(editor, .button, "Discard")
            try await click(button: "Discard", sheet: sheet)
            try await wait("closes after Discard") { !editor.window.isVisible }
            expect((try? Data(contentsOf: editor.item.fileURL)) == original, "file remains byte-for-byte identical")
        }

        await test("ui: other editor remains usable") {
            let a = try await openEditor()
            try await draw(in: a)
            let b = try await openEditor()
            let sheet = try await expectAsks(a, .button, "editor A")
            try await draw(in: b)
            expect(b.doc.annotations.count == 1 && a.doc.annotations.count == 1, "one new object in B only")
            expect(a.window.attachedSheet === sheet && sheet.isVisible, "prompt stays in A")
        }

        await test("ui: save prompt after switching apps") {
            let editor = try await openEditor()
            try await draw(in: editor)
            let sheet = try await expectAsks(editor, .button, "before switching")
            try await goToOtherApp()
            editor.window.makeKeyAndOrderFront(nil)
            try await activate()
            try await pause(300)
            expect(editor.window.attachedSheet === sheet && sheet.sheetParent === editor.window, "still attached to the editor")
            expect(sheet.isVisible && editor.window.frame.intersects(sheet.frame), "still visible over the editor")
            try await click(button: "Cancel", sheet: sheet)
            try await wait("prompt responds") { editor.window.attachedSheet == nil }
            expect(editor.window.isVisible && editor.doc.annotations.count == 1, "editor keeps the annotation")
        }
    }

    // MARK: S3 - Capture remains responsive

    private static func testCapture() async {
        await test("ui: capture area with dialog open") {
            for (i, dialog) in Dialog.allCases.enumerated() {
                let window = try await open(dialog)
                let screen = NSScreen.screens[i % NSScreen.screens.count]
                try await startSelector(.captureArea)
                try await selectArea(CGRect(x: 100, y: 120, width: 213, height: 141), on: screen)
                try await expectCapture(CGSize(width: 213 * screen.backingScaleFactor, height: 141 * screen.backingScaleFactor), "\(dialog)")
                expect(NSApp.modalWindow === window && window.isVisible, "\(dialog): dialog stays open")
                await reset()
            }
        }

        await test("ui: Esc with dialog open") {
            for dialog in Dialog.allCases {
                let window = try await open(dialog)
                try await goToOtherApp() // the shortcut often comes from another app while the dialog is in the background
                try await startSelector(.captureArea)
                try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
                try await wait("\(dialog): Esc dismisses selector") { overlays.isEmpty }
                try await pause(400)
                expect(captures.isEmpty, "\(dialog): zero captures")
                expect(NSApp.modalWindow === window && window.isVisible, "\(dialog): dialog stays open")
                await reset()
            }
        }

        await test("ui: window and full-screen capture with dialog open") {
            let target = try targetWindow(size: CGSize(width: 331, height: 247))
            let dialog = try await open(.history)
            try await startSelector(.captureWindow)
            try await clickOverlay(at: CGPoint(x: target.frame.midX, y: target.frame.midY))
            let scale = target.backingScaleFactor
            let image = try await expectCapture(CGSize(width: target.frame.width * scale, height: target.frame.height * scale), "window")
            let (r, g, b) = pixel(image, image.width / 2, image.height / 2)
            expect(r > 200 && g < 80 && b > 200, "clicked window is magenta: \(r),\(g),\(b)")
            removeCaptures()

            // Prefer a display without the pointer to confirm that the click determines the target.
            let screen = NSScreen.screens.first { $0 != NSScreen.withMouse() } ?? NSScreen.screens[0]
            try await startSelector(.captureFullscreen)
            try await clickOverlay(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            try await expectCapture(CGSize(width: screen.frame.width * screen.backingScaleFactor,
                                           height: screen.frame.height * screen.backingScaleFactor), "full screen")
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "dialog stays open")
        }

        await test("ui: All-in-One with dialog open") {
            let dialog = try await open(.history)
            let screen = NSScreen.screens[0]
            let area = CGRect(x: 300, y: 260, width: 187, height: 133)
            try await startSelector(.allInOne)
            try await selectArea(area, on: screen)
            var bar = try await waitPanel("Capture")
            try await click(button: "Capture", in: bar)
            try await expectCapture(CGSize(width: area.width * screen.backingScaleFactor, height: area.height * screen.backingScaleFactor), "Capture")
            expect(!bar.isVisible, "bar closes after click")
            removeCaptures()

            try await startSelector(.allInOne)
            try await selectArea(area, on: screen)
            bar = try await waitPanel("Capture")
            try await key(kVK_Escape, "\u{1b}")
            try await wait("Esc closes the bar") { !bar.isVisible }
            try await pause(300)
            expect(captures.isEmpty, "Esc: zero captures")
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "dialog stays open")
        }

        await test("ui: scrolling capture with dialog open") {
            let dialog = try await open(.history)
            let target = try targetWindow(size: CGSize(width: 360, height: 300))
            guard let screen = target.screen else { throw Problem("test window is off screen") }
            let stripes = StripesView(frame: CGRect(origin: .zero, size: target.frame.size))
            target.contentView = stripes
            try await pause(200)
            let area = CGRect(x: target.frame.minX - screen.frame.minX + 20, y: screen.frame.maxY - target.frame.maxY + 50, width: 300, height: 220)
            for button in ["Done", "Cancel"] {
                stripes.offset = 0
                try await startSelector(.scrollingCapture)
                try await selectArea(area, on: screen)
                let panel = try await waitPanel("Done")
                for _ in 0..<4 {
                    try await pause(700)
                    stripes.offset += 60
                }
                try await pause(900)
                try await click(button: button, in: panel)
                try await wait("\(button) closes the controls") { !panel.isVisible }
                try await pause(400)
                if button == "Cancel" {
                    expect(captures.isEmpty, "Cancel: zero images")
                } else {
                    // Only a stitched image can be taller than the selected area.
                    let size = captures.first.flatMap(readImage)?.pixelSize ?? .zero
                    expect(captures.count == 1, "Done: expected one image, got \(captures.count)")
                    expect(size.width == area.width * screen.backingScaleFactor && size.height > area.height * screen.backingScaleFactor,
                           "at least two frames stitched: \(size)")
                }
                removeCaptures()
            }
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "dialog stays open")
        }

        await test("ui: recording with dialog open") {
            let dialog = try await open(.history)
            let recorder = RecordingController.shared
            let area = CGRect(x: 200, y: 200, width: 240, height: 180)
            try await startSelector(.recordScreen)
            try await selectArea(area, on: NSScreen.screens[0])
            var bar = try await waitPanel("Record Video")
            try await click(button: "Cancel (Esc)", in: bar)
            try await wait("Cancel closes the bar") { !bar.isVisible }
            try await pause(400)
            expect(!recorder.isRecording && captures.isEmpty, "Cancel: nothing recorded")

            try await startSelector(.recordScreen)
            try await selectArea(area, on: NSScreen.screens[0])
            bar = try await waitPanel("Record Video")
            try await click(button: "Record Video", in: bar)
            try await wait("recording starts", 8) { recorder.isRecording }
            let controls = try await waitPanel("Stop")
            try await wait("elapsed time advances", 4) { recorder.elapsed >= 1 && elements(in: controls).contains { $0.text == "00:01" } }
            try await click(button: "Stop", in: controls)
            try await wait("Stop ends recording", 8) { !recorder.isRecording }
            try await pause(300)
            let video = captures
            expect(video.count == 1 && video.first?.pathExtension == "mp4", "one video: \(video.map(\.pathExtension))")
            expect(((try? video.first?.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) > 1000, "video has content")
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "dialog stays open")
        }

        await test("ui: dialog responds after capture") {
            let presets = { Settings.shared.backgroundPresets.map(\.name) }
            for answer in ["Cancel", "Save"] {
                let window = try await open(.preset)
                try await startSelector(.captureArea)
                try await selectArea(CGRect(x: 80, y: 90, width: 120, height: 100), on: NSScreen.screens[0])
                try await wait("\(answer): one capture") { captures.count == 1 }
                expect(presets().isEmpty, "\(answer): dialog still awaiting response")
                try await click(button: answer, sheet: window)
                try await wait("\(answer): dialog closes") { NSApp.modalWindow == nil }
                try await pause(100)
                // Only Save creates the preset, so this verifies which button the dialog returned.
                expect(presets() == (answer == "Save" ? ["My Background 1"] : []), "\(answer): presets \(presets())")
                await reset()
            }
            Settings.shared.backgroundPresets = []
        }

        await test("ui: capture area with save prompt open") {
            let editor = try await openEditor()
            try await draw(in: editor)
            let sheet = try await expectAsks(editor, .button, "before capture")
            let screen = NSScreen.screens[0]
            try await startSelector(.captureArea)
            try await selectArea(CGRect(x: 150, y: 160, width: 171, height: 119), on: screen)
            try await expectCapture(CGSize(width: 171 * screen.backingScaleFactor, height: 119 * screen.backingScaleFactor), "area")
            expect(editor.window.attachedSheet === sheet, "prompt remains attached to editor")
        }

        await test("ui: global shortcut with dialog open") {
            let dialog = try await open(.history)
            let id: UInt32 = 9_999
            var fired = 0
            let all = UInt32(controlKey | optionKey | shiftKey | cmdKey)
            guard HotKeyCenter.shared.register(id: id, hotkey: Hotkey(keyCode: UInt32(kVK_F19), modifiers: all), handler: {
                fired += 1
                CaptureCoordinator.shared.perform(.captureArea)
            }) else { throw Problem("⌃⌥⇧⌘F19 is already in use") }
            defer { HotKeyCenter.shared.unregister(id: id) }
            pressGlobal(kVK_F19)
            try await wait("shortcut opens selector") { overlays.count == NSScreen.screens.count }
            expect(fired == 1, "action fires once: \(fired)")
            try await pause(150)
            try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
            try await wait("Esc dismisses selector") { overlays.isEmpty }
            expect(NSApp.modalWindow === dialog && dialog.isVisible, "dialog stays open")
        }

        // Open the dialog via a shortcut or menu item instead of a click in an app window.
        await test("ui: app dialog does not block shortcut") {
            let all = UInt32(controlKey | optionKey | shiftKey | cmdKey)
            let shot: UInt32 = 9_998, opener: UInt32 = 9_999
            defer { for id in [shot, opener] { HotKeyCenter.shared.unregister(id: id) } }
            guard HotKeyCenter.shared.register(id: shot, hotkey: Hotkey(keyCode: UInt32(kVK_F19), modifiers: all), handler: {
                CaptureCoordinator.shared.perform(.captureArea)
            }), HotKeyCenter.shared.register(id: opener, hotkey: Hotkey(keyCode: UInt32(kVK_F18), modifiers: all), handler: {
                CaptureCoordinator.shared.perform(.annotateOpenFile)
            }) else { throw Problem("⌃⌥⇧⌘F18 or F19 is already in use") }
            let menu = NSMenu()
            menu.addItem(AppDelegate.action(.annotateOpenFile, symbol: "pencil.and.outline")) // actual app menu item
            for (name, open) in [("shortcut", { pressGlobal(kVK_F18) }), ("menu", { menu.performActionForItem(at: 0) })] {
                open()
                try await wait("\(name): Open Image dialog opened") { NSApp.modalWindow is NSOpenPanel }
                try await pause(300)
                pressGlobal(kVK_F19)
                try await wait("\(name): shortcut opens selector") { overlays.count == NSScreen.screens.count }
                try await pause(150)
                try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
                try await wait("\(name): Esc dismisses selector") { overlays.isEmpty }
                expect(NSApp.modalWindow is NSOpenPanel, "\(name): dialog stays open")
                try await answer(.folder)
            }
        }
    }

    // MARK: S4 - Logging

    private static func testLog() async {
        await test("log: click editor") {
            let other = try await openEditor()
            let editor = try await openEditor()
            editor.doc.tool = .arrow
            other.doc.tool = .spotlight
            try await recoverFocus()
            try await expectLog("click active editor", [click(editor, "arrow", active: "yes")]) {
                try await click(editor.window, at: editor.point(0, 0))
            }
            try await expectLog("click other editor", [click(other, "spotlight", active: "no")]) {
                try await click(other.window, at: other.point(0, 0))
            }
            try await startSelector(.captureArea)
            try await expectLog("click with selector open", [click(other, "spotlight", active: "no", selector: "yes")]) {
                try await click(other.window, at: other.point(0, 0))
            }
            overlays.first?.makeKey() // the selector covers the editor and keeps keyboard focus
            try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
            try await wait("Esc dismisses selector") { overlays.isEmpty }
            try await draw(in: editor)
            let sheet = try await expectAsks(editor, .button, "prompt")
            try await expectLog("clicks on the sheet do not count as editor clicks", []) {
                try await click(sheet, at: CGPoint(x: 6, y: 6))
            }
        }

        await test("log: click with dialog open") {
            let editor = try await openEditor()
            editor.doc.tool = .arrow
            for (dialog, kind) in [(Dialog.history, "_NSAlertPanel \"Clear history?\""), (.folder, "NSOpenPanel")] {
                _ = try await open(dialog)
                try await expectLog("\(dialog)", [click(editor, "arrow", active: "no", modal: kind)]) {
                    try await click(editor.window, at: editor.point(0, 0))
                }
                try await answer(dialog)
            }
        }

        await test("log: close result") {
            let clean = try await openEditor()
            try await expectLog("unchanged", ["close window=\(clean.window.windowNumber) result=closed"], only: "close ") {
                try await expectCloses(clean, .button, "unchanged")
            }
            let dirty = try await openEditor()
            try await draw(in: dirty)
            try await expectLog("modified", ["close window=\(dirty.window.windowNumber) result=asked"], only: "close ") {
                try await expectAsks(dirty, .button, "modified")
            }
        }

        await test("log: no personal data") {
            let secretName = "secret-file-name", secretText = "secrettext"
            let before = try logLines().count
            let editor = try await openEditor(name: secretName)
            try await beginText(in: editor)
            for c in secretText { try await key(0, String(c)) }
            try await click(editor.window, at: editor.point(100, 80))
            try await wait("text typed") { editor.doc.annotations.first?.text == secretText }
            let sheet = try await expectAsks(editor, .button, "with text")
            try await click(editor.window, at: editor.point(120, 90)) // while the sheet is open
            try await click(button: "Cancel", sheet: sheet)
            try await wait("prompt dismissed") { editor.window.attachedSheet == nil }
            let preset = try await open(.preset) // the alert has a typed name in its text field
            try await click(editor.window, at: editor.point(0, 0))
            try await click(button: "Cancel", sheet: preset)
            try await pause(400)
            // All entries for this process, including earlier tests.
            let lines = try logLines()
            // Click the field, confirm, close, click with a sheet open, click Background, click with a dialog open, then count the close event.
            expect(lines.count == before + 7, "expected seven entries to inspect, got \(lines.count - before)")
            expect(["Save changes?", "Preset Name"].allSatisfy { title in lines.contains { $0.contains("modal=_NSAlertPanel \"\(title)\"") } },
                   "log identifies the open dialog")
            let click = #/click window=\d+ tool=[a-zA-Z]+ active=(yes|no) modal=(none|\w+( "[^"]+")?) selector=(yes|no)/#
            let close = #/close window=\d+ result=(closed|asked)/#
            for line in lines {
                expect(line.wholeMatch(of: click) != nil || line.wholeMatch(of: close) != nil, "fixed format: \(line)")
                expect(![secretName, secretText, "My Background", prefix, work.path, ".png", ".printou"].contains { line.contains($0) }, "no personal data: \(line)")
            }
        }
    }

    // MARK: S5 - Selector speed and first click

    private static func testSelector() async {
        await test("selector: shortcut opens within 300 ms") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            try await goToOtherApp() // simulate triggering the shortcut from another app
            let before = try logLines("capture").count
            let start = ProcessInfo.processInfo.systemUptime
            pressGlobal(kVK_F19)
            let ms = try await waitTimed("shortcut opens the selector on every display", since: start) { overlays.count == NSScreen.screens.count }
            expect(ms <= 300, "selector on every display in \(ms) ms (limit 300)")
            expect(shortcutPresses == 1, "action fires once: \(shortcutPresses)")
            try await expectOneReady("shortcut", since: before)
            // The log timer starts when the shortcut fires. The test timer starts just before posting it.
            if let logged = try readyLines(since: before, "shortcut").first?.ms {
                expect(logged <= ms + 5 && logged >= ms - 60, "logged \(logged) ms, measured \(ms) ms (expected \(ms - 60) to \(ms + 5))")
            }
            print("NOTE  first shortcut: \(ms) ms — \(((try? logLines("capture-stages")) ?? []).suffix(2).joined(separator: " · "))")
            try await closeSelector("shortcut")
        }

        await test("selector: menu opens within 300 ms after its delay") {
            let menu = NSMenu()
            menu.addItem(AppDelegate.action(.captureArea, symbol: "viewfinder")) // actual app menu item
            let before = try logLines("capture").count
            let start = ProcessInfo.processInfo.systemUptime
            menu.performActionForItem(at: 0)
            let ms = try await waitTimed("menu opens selector on every display", since: start) { overlays.count == NSScreen.screens.count }
            expect(ms <= 420, "selector on every display \(ms) ms after menu click (limit 120 + 300)")
            expect(ms >= 120, "menu item waits 120 ms for dismissal: \(ms) ms")
            try await expectOneReady("menu", since: before)
            try await closeSelector("menu")
        }

        await test("selector: other actions open within 300 ms") {
            let actions: [HotkeyAction] = [.captureFullscreen, .captureWindow, .allInOne, .captureText, .scrollingCapture, .recordScreen]
            for action in actions {
                try await pause(300) // let the previous capture finish closing
                let before = try logLines("capture").count
                CaptureCoordinator.shared.perform(action)
                try await wait("\(action): selector on every display", 8) { overlays.count == NSScreen.screens.count }
                try await expectOneReady("\(action)", since: before)
                try await closeSelector("\(action)")
                try await pause(400)
                expect(captures.isEmpty, "\(action): Esc, expected zero captures, got \(captures.count)")
                expect(!RecordingController.shared.isRecording, "\(action): no recording in progress")
                removeCaptures()
            }
        }

        await test("selector: first drag with another app active") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            let screen = NSScreen.screens[0]
            let area = CGRect(x: 100, y: 120, width: 213, height: 141) // points from the top-left corner of the screen
            try await goToOtherApp()
            let a = CGPoint(x: screen.cgFrame.minX + area.minX, y: screen.cgFrame.minY + area.minY)
            let b = CGPoint(x: screen.cgFrame.minX + area.maxX, y: screen.cgFrame.minY + area.maxY)
            try await parkSystemMouse(at: a) // start the click where the pointer already is
            pressGlobal(kVK_F19)
            _ = try await waitTimed("shortcut opens selector", since: ProcessInfo.processInfo.systemUptime) { overlays.count == NSScreen.screens.count }
            // Start with a drag, without clicking first or waiting for activation.
            // Allow 100 ms of reaction time. The next test covers earlier clicks.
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
            do { try await wait("releasing the mouse dismisses the selector") { overlays.isEmpty } } catch {
                throw Problem("\(error) — received events: \(mouse.summary)")
            }
            let first = mouse.events.first
            expect(first?.type == .leftMouseDown && first?.overlay == true && first?.active == true,
                   "first event is mouse down in selector with Printou active: \(mouse.summary)")
            try await expectCaptureOfDrag(mouse, on: screen, "first drag")
        }

        await test("selector: early click does not freeze the selector") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            let screen = NSScreen.screens[0]
            let area = CGRect(x: 100, y: 120, width: 213, height: 141) // points from the top-left corner of the screen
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
                let name = otherApp ? "with another app active" : "with Printou active"
                if otherApp { try await goToOtherApp() } else { try await activate() }
                try await parkSystemMouse(at: a)
                let mouse = OverlayMouse()
                defer { mouse.stop() }
                pressGlobal(kVK_F19)
                _ = try await waitTimed("\(name): shortcut opens selector", since: ProcessInfo.processInfo.systemUptime) { overlays.count == NSScreen.screens.count }
                try await systemDrag() // as soon as the selector appears
                try await pause(300)
                print("NOTE  \(name): \(overlays.isEmpty ? "early drag received" : "early drag missed, selector remained open")")
                if !overlays.isEmpty {
                    recovered += 1
                    // A click that precedes system registration must leave the selector usable.
                    expect(overlays.count == NSScreen.screens.count, "\(name): selector remains on every display")
                    expect(NSApp.isActive, "\(name): Printou regains focus")
                    expect(NSApp.keyWindow is OverlayWindow, "\(name): selector gets keyboard focus")
                    try await parkSystemMouse(at: a)
                    try await systemDrag()
                }
                try await wait("\(name): releasing the mouse dismisses the selector") { overlays.isEmpty }
                try await expectCaptureOfDrag(mouse, on: screen, name)
                removeCaptures()
            }
            expect(recovered >= 1, "clicked before the system registered the selector in \(recovered) of 2 runs")
        }

        await test("selector: crosshair cursor from the start") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            try await goToOtherApp()
            NSCursor.arrow.set() // ensure the selector sets the cursor, independent of previous tests
            let mouse = NSEvent.mouseLocation
            pressGlobal(kVK_F19)
            _ = try await waitTimed("shortcut opens selector", since: ProcessInfo.processInfo.systemUptime) { overlays.count == NSScreen.screens.count }
            // Check the visible system cursor, which can differ from the last cursor set by this process.
            @MainActor func systemCross(_ when: String) {
                let cross = NSCursor.crosshair
                guard let shown = NSCursor.currentSystem else { return expect(false, "\(when): no system cursor") }
                expect(shown.hotSpot == cross.hotSpot && shown.image.size == cross.image.size,
                       "\(when): visible hotspot \(shown.hotSpot) size \(shown.image.size), crosshair \(cross.hotSpot) \(cross.image.size)")
            }
            expect(NSCursor.current == NSCursor.crosshair, "cursor on first frame: \(NSCursor.current)")
            systemCross("visible cursor on first frame")
            try await pause(300) // activation arrives without moving the mouse
            expect(NSCursor.current == NSCursor.crosshair, "cursor after activation: \(NSCursor.current)")
            systemCross("visible cursor after activation")
            expect(NSEvent.mouseLocation == mouse, "mouse stayed still throughout the test")
            try await closeSelector("cursor")
        }

        await test("selector: snapshot before the selector appears") {
            expect(Settings.shared.freezeScreen, "Freeze screen during capture enabled")
            let target = try targetWindow(size: CGSize(width: 331, height: 247))
            guard let screen = target.screen else { throw Problem("test window is off screen") }
            try await pause(200) // magenta window already visible
            var turnedGreen = false
            // Turn green on the first run loop iteration with a visible selector window.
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
            expect(turnedGreen, "window turned green with selector visible")
            try await selectArea(area, on: screen)
            let image = try await expectCapture(CGSize(width: area.width * screen.backingScaleFactor, height: area.height * screen.backingScaleFactor),
                                                "area over the window")
            let (r, g, b) = pixel(image, image.width / 2, image.height / 2)
            expect(r > 200 && g < 80 && b > 200, "captured magenta before the selector appeared: \(r),\(g),\(b)")
        }

        await test("selector: retry activation if macOS refuses") {
            try registerShortcut()
            defer {
                HotKeyCenter.shared.unregister(id: shortcutID)
                SelectionSession.skipNextActivation = false
            }
            try await goToOtherApp()
            SelectionSession.skipNextActivation = true // suppress the first activation request to simulate macOS refusal
            let start = ProcessInfo.processInfo.systemUptime
            pressGlobal(kVK_F19)
            _ = try await waitTimed("shortcut opens selector", since: start) { overlays.count == NSScreen.screens.count }
            expect(!SelectionSession.skipNextActivation, "first activation request skipped")
            let ms = try await waitTimed("selector receives keyboard focus", since: start) { NSApp.isActive && NSApp.keyWindow is OverlayWindow }
            expect(ms <= 700, "Printou active and selector focused in \(ms) ms (limit 700)")
            try await closeSelector("retry activation")
            try await pause(300)
            expect(captures.isEmpty, "Esc: expected zero captures, got \(captures.count)")
        }

        await test("selector: repeated shortcut accepts drag") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            guard let screen = NSScreen.screens.first else { throw Problem("no display") }
            pressGlobal(kVK_F19)
            try await pause(10)
            pressGlobal(kVK_F19)
            try await wait("shortcut opens selector") { overlays.count == NSScreen.screens.count }
            try await pause(300)
            expect(overlays.count == NSScreen.screens.count, "one selector per display: \(overlays.count)")
            let area = CGRect(x: 140, y: 160, width: 200, height: 150)
            try await selectArea(area, on: screen)
            try await expectCapture(CGSize(width: area.width * screen.backingScaleFactor, height: area.height * screen.backingScaleFactor),
                                    "drag after repeated shortcut")
            removeCaptures()
        }

        await test("selector: uniform dimming at rest, rectangle while dragging") {
            expect(Settings.shared.freezeScreen, "Freeze screen during capture enabled")
            let target = try targetWindow(size: CGSize(width: 331, height: 247))
            guard let screen = target.screen else { throw Problem("test window is off screen") }
            try await pause(200)
            try await startSelector(.captureArea)
            guard let overlay = overlays.first(where: { $0.frame == screen.frame }) else { throw Problem("missing selector on display") }
            let t = target.frame, s = screen.backingScaleFactor
            // Inside: center of the magenta window. Outside: near the lower-left corner, away from toolbar buttons.
            let shotRect = CGRect(x: t.minX - screen.frame.minX, y: screen.frame.maxY - t.maxY, width: t.width, height: t.height)
            @MainActor func sample() async throws -> (inside: (Int, Int, Int), outside: (Int, Int, Int)) {
                let content = try await ScreenCapture.content()
                let shot = try await ScreenCapture.snapshot(screen: screen, content: content, sourceRect: shotRect)
                return (pixel(shot, Int(t.width / 2 * s), Int(t.height / 2 * s)), pixel(shot, Int(24 * s), Int((t.height - 24) * s)))
            }
            let idle = try await sample()
            expect(idle.inside.0 > 120 && abs(idle.inside.0 - idle.outside.0) <= 8,
                   "uniform dimming before mouse down: inside \(idle.inside), outside \(idle.outside)")
            @MainActor func local(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x - overlay.frame.minX, y: y - overlay.frame.minY) }
            let a = local(t.midX - 60, t.midY + 40), b = local(t.midX + 60, t.midY - 40)
            post(.leftMouseDown, overlay, a)
            for k in [0.5, 1.0] {
                try await pause(20)
                post(.leftMouseDragged, overlay, CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k))
            }
            try await pause(150)
            let dragging = try await sample()
            expect(dragging.inside.0 >= idle.inside.0 + 8, "dragging removes dimming inside the selection: \(dragging.inside), previously \(idle.inside)")
            expect(dragging.inside.0 >= dragging.outside.0 + 50, "while dragging, only the outside remains dim: inside \(dragging.inside), outside \(dragging.outside)")
            post(.leftMouseUp, overlay, b)
            try await wait("releasing the mouse dismisses the selector") { overlays.isEmpty }
            try await pause(300)
            removeCaptures()
        }

        await test("selector: repeated shortcut opens only one") {
            try registerShortcut()
            defer { HotKeyCenter.shared.unregister(id: shortcutID) }
            let before = try logLines("capture").count
            pressGlobal(kVK_F19)
            try await pause(10)
            pressGlobal(kVK_F19)
            try await wait("shortcut opens selector") { overlays.count == NSScreen.screens.count }
            try await pause(400) // allow ample time for a second selector to appear
            expect(shortcutPresses == 2, "received both shortcuts: \(shortcutPresses)")
            expect(overlays.count == NSScreen.screens.count, "one selector per display: \(overlays.count) windows for \(NSScreen.screens.count) displays")
            pressGlobal(kVK_F19) // again with the selector already open
            try await pause(400)
            expect(shortcutPresses == 3, "received third shortcut: \(shortcutPresses)")
            expect(overlays.count == NSScreen.screens.count, "still one selector per display: \(overlays.count)")
            let lines = try readyLines(since: before, "repeated")
            expect(lines.count == 1, "expected one \"selector ready\" entry, got \(lines.count)")
            try await closeSelector("repeated")
            try await pause(400)
            expect(overlays.isEmpty, "Esc closes all selectors: \(overlays.count) windows")
            expect(captures.isEmpty, "Esc: expected zero captures, got \(captures.count)")
        }

        await test("selector: preparation failure allows another attempt") {
            try registerShortcut()
            defer {
                HotKeyCenter.shared.unregister(id: shortcutID)
                ScreenCapture.failNextPreparation = false
            }
            let before = try logLines("capture").count
            ScreenCapture.failNextPreparation = true
            pressGlobal(kVK_F19)
            let message = CaptureError.simulated.localizedDescription
            try await wait("HUD displays the error") { HUD.visibleText == message }
            try await pause(300)
            expect(overlays.isEmpty, "no selector after failure: \(overlays.count) windows")
            let failed = try readyLines(since: before, "failure")
            expect(failed.isEmpty, "no \"selector ready\" entry on failure: \(failed.count)")
            expect(!ScreenCapture.failNextPreparation, "simulated failure applies to one preparation only")
            pressGlobal(kVK_F19)
            try await wait("next shortcut opens selector on every display") { overlays.count == NSScreen.screens.count }
            expect(shortcutPresses == 2, "received both shortcuts: \(shortcutPresses)")
            try await closeSelector("after failure")
        }
    }

    private static let shortcutID: UInt32 = 9_997
    private static var shortcutPresses = 0

    /// Register ⌃⌥⇧⌘F19 for Capture Area via HotKeyCenter like a real shortcut.
    private static func registerShortcut() throws {
        shortcutPresses = 0
        let all = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        guard HotKeyCenter.shared.register(id: shortcutID, hotkey: Hotkey(keyCode: UInt32(kVK_F19), modifiers: all), handler: {
            shortcutPresses += 1
            CaptureCoordinator.shared.perform(.captureArea)
        }) else { throw Problem("⌃⌥⇧⌘F19 is already in use") }
    }

    /// Poll every 3 ms and return milliseconds since start using system uptime.
    private static func waitTimed(_ what: String, since start: TimeInterval, _ ok: () -> Bool) async throws -> Int {
        while !ok() {
            guard ProcessInfo.processInfo.systemUptime - start < 4 else { throw Problem("timed out: \(what)") }
            try await pause(3)
        }
        return Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded())
    }

    private static func closeSelector(_ what: String) async throws {
        try await key(kVK_Escape, "\u{1b}", on: OverlayWindow.self)
        try await wait("\(what): Esc dismisses selector") { overlays.isEmpty }
    }

    /// Read selector-ready entries after the first "before" lines of the capture category.
    private static func readyLines(since before: Int, _ what: String) throws -> [(ms: Int, screens: Int)] {
        let format = #/selector ready ms=(\d+) photos=(\d+) screens=(\d+)/#
        return try logLines("capture").dropFirst(before).compactMap { line in
            guard let match = line.wholeMatch(of: format), let ms = Int(match.1), let screens = Int(match.3) else {
                expect(false, "\(what): fixed format: \(line)")
                return nil
            }
            return (ms, screens)
        }
    }

    /// Exactly one new selector-ready entry within 300 ms, with the correct display count.
    private static func expectOneReady(_ what: String, since before: Int) async throws {
        try await pause(400) // entries reach OSLogStore asynchronously
        let lines = try readyLines(since: before, what)
        expect(lines.count == 1, "\(what): expected one \"selector ready\" entry, got \(lines.count)")
        guard let line = lines.first else { return }
        expect(line.ms <= 300, "\(what): selector ready ms=\(line.ms) (limit 300)")
        expect(line.screens == NSScreen.screens.count, "\(what): screens=\(line.screens), expected \(NSScreen.screens.count)")
    }

    /// Post a system mouse event at a global Quartz point relative to the main display's top-left corner.
    /// Specify the delta to prevent mouse acceleration from overshooting the target.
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

    /// Move the cursor to the point and let it settle before pressing.
    private static func parkSystemMouse(at p: CGPoint) async throws {
        let m = NSEvent.mouseLocation
        lastSystemMouse = CGPoint(x: m.x, y: NSScreen.primaryHeight - m.y)
        postSystemMouse(.mouseMoved, p)
        try await pause(80)
    }

    // MARK: Editor snapshot after undoing all changes

    private static func photo() async {
        await test("ui: editor snapshot") {
            guard let path = argument(after: "--foto"), let width = argument(after: "--foto", offset: 2).flatMap(Double.init),
                  let height = argument(after: "--foto", offset: 3).flatMap(Double.init), (1...10_000).contains(width), (1...10_000).contains(height) else {
                throw Problem("usage: --foto <png> <width> <height>")
            }
            guard let image = readImage(URL(fileURLWithPath: path)) else { throw Problem("couldn’t open \(path)") }
            guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor == 2 }) else { throw Problem("no Retina display") }
            let editor = try await openEditor(image: image, scale: 2)
            let visible = screen.visibleFrame
            editor.window.setFrame(CGRect(x: (visible.midX - width / 2).rounded(), y: (visible.midY - height / 2).rounded(), width: width, height: height), display: true)
            try await pause(300)
            expect(editor.window.frame.size == CGSize(width: width, height: height), "window size: \(editor.window.frame.size)")
            expect(editor.window.screen == screen && screen.frame.contains(editor.window.frame), "window fits on the Retina display")
            try await key(kVK_ANSI_H, "h")
            try await draw(in: editor)
            try await key(kVK_ANSI_Z, "z", .command)
            try await wait("Undo disabled and Redo enabled") {
                editor.doc.annotations.isEmpty && editor.doc.tool == .spotlight &&
                    find("Undo (⌘Z)", in: editor.window)?.enabled == false && find("Redo (⇧⌘Z)", in: editor.window)?.enabled == true
            }
            try await pause(700) // wait for animations to finish
            let f = editor.window.frame
            let rect = CGRect(x: f.minX - screen.frame.minX, y: screen.frame.maxY - f.maxY, width: f.width, height: f.height)
            let shot = try await ScreenCapture.snapshot(screen: screen, content: try await ScreenCapture.content(), sourceRect: rect)
            try Output.write(shot, scale: 2, to: folder.appendingPathComponent("foto.png"))
        }
    }

    // MARK: Results

    private struct Problem: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// A test passes only if every assertion passes.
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
            guard Date() < limit else { throw Problem("timed out: \(what)") }
            try await pause(20)
        }
    }

    private static func argument(after flag: String, offset: Int = 1) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag), i + offset < args.count else { return nil }
        return args[i + offset]
    }

    /// Close anything left open, even if a test failed midway.
    private static func reset() async {
        if NSApp.modalWindow != nil {
            NSApp.abortModal()
            wake()
            try? await wait("dialog dismissed") { NSApp.modalWindow == nil }
        }
        for window in overlays {
            if let escape = keyEvent(kVK_Escape, "\u{1b}", [], .keyDown, window) { window.sendEvent(escape) }
        }
        AllInOneBar.close()
        if RecordingController.shared.isRecording {
            RecordingController.shared.stop()
            try? await wait("recording ended", 8) { !RecordingController.shared.isRecording }
        }
        for window in NSApp.windows where window.isVisible {
            if let sheet = window.attachedSheet {
                (sheet as? NSSavePanel)?.cancel(nil)
                if window.attachedSheet != nil { window.endSheet(sheet, returnCode: .cancel) }
            }
            // Include scrolling and recording panels and test windows.
            if window.windowController != nil || window is TargetWindow { window.close() } else if window is EscapablePanel { window.cancelOperation(nil) }
        }
        try? await pause(150)
        removeCaptures()
    }

    private static func activate() async throws {
        NSApp.activate(ignoringOtherApps: true)
        try await wait("Printou becomes active") { NSApp.isActive }
    }

    /// A user may switch apps mid-test. Restore focus and report the interruption.
    private static func recoverFocus() async throws {
        guard !NSApp.isActive else { return }
        print("NOTE  another app took focus, restoring it")
        try await activate()
        try await pause(200)
    }

    private static func goToOtherApp() async throws {
        guard let other = previousApp ?? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
              other != .current else { throw Problem("no other app running") }
        NSApp.yieldActivation(to: other)
        other.activate()
        try await wait("switch to the other app") { !NSApp.isActive }
        try await pause(500)
    }

    // MARK: Events for this process's windows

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

    /// Post ⌃⌥⇧⌘ plus a function key as a real global shortcut.
    private static func pressGlobal(_ code: Int) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)
            event?.flags = [.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn] // function keys carry the Fn flag
            event?.post(tap: .cghidEventTap)
        }
        // Release the modifiers to avoid leaving ⌃⌥⇧⌘ pressed for the user or later tests.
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

    /// Send the key to the window with keyboard focus.
    /// When a window type is specified, focus is under test. Do not restore it automatically.
    private static func key(_ code: Int, _ text: String, _ flags: NSEvent.ModifierFlags = [], on kind: NSWindow.Type? = nil) async throws {
        if kind == nil { try await recoverFocus() }
        try await wait("a key window\(kind.map { " (\($0))" } ?? "")") {
            NSApp.keyWindow.map { w in kind.map { type(of: w) == $0 } ?? true } ?? false
        }
        guard let window = NSApp.keyWindow else { throw Problem("no key window") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = keyEvent(code, text, flags, type, window) { NSApp.postEvent(event, atStart: false) }
            try await pause(20)
        }
        try await pause(40)
    }

    // MARK: Buttons and text via the process's own accessibility tree

    private struct Element {
        let label: String, help: String, text: String
        let frame: CGRect // global Cocoa coordinates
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
        try await wait("button \"\(name)\"") { find(name, in: window)?.enabled == true }
        guard let element = find(name, in: window) else { throw Problem("missing button \"\(name)\"") }
        try await click(window, at: window.convertPoint(fromScreen: element.frame.center))
    }

    private static func waitPanel(_ button: String) async throws -> NSWindow {
        let panels = { NSApp.windows.filter { $0.isVisible && $0 is EscapablePanel && find(button, in: $0) != nil } }
        try await wait("bar with \"\(button)\"", 8) { !panels().isEmpty }
        guard let panel = panels().first else { throw Problem("missing bar with \"\(button)\"") }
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

    /// Alert button in a sheet or modal dialog.
    private static func click(button title: String, sheet: NSWindow) async throws {
        guard let button = buttons(in: sheet.contentView).first(where: { $0.title == title }) else { throw Problem("prompt has no \"\(title)\" button") }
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

        /// Window point at the given offset from the image center, with y increasing downward.
        @MainActor func point(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            let i = canvas.insets, b = canvas.bounds
            return canvas.convert(CGPoint(x: (i.left + b.width - i.right) / 2 + dx, y: (i.top + b.height - i.bottom) / 2 + dy), to: nil)
        }
    }

    private static func openEditor(image: CGImage? = nil, scale: CGFloat = 1, saved: Bool = true, name: String? = nil) async throws -> Editor {
        guard let image = image ?? sampleImage() else { throw Problem("couldn’t create the test image") }
        let known = NSApp.windows
        let url = (saved ? work : Output.tempFolder).appendingPathComponent(name ?? "editor-\(UUID().uuidString.prefix(6))").appendingPathExtension("png")
        EditorWindowController.open(item: CaptureItem(kind: .image, image: image, fileURL: url, scale: scale, isInUserFolder: saved))
        guard let window = NSApp.windows.first(where: { $0.windowController is EditorWindowController && !known.contains($0) }),
              let controller = window.windowController as? EditorWindowController,
              let canvas = window.contentView?.subviews.compactMap({ $0 as? CanvasView }).first else { throw Problem("editor did not open") }
        try await activate()
        try await wait("editor becomes active") { window.isKeyWindow }
        try await pause(100)
        return Editor(controller: controller, window: window, canvas: canvas)
    }

    /// Green and blue stripes at 400 × 300 make any red annotation easy to spot.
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
        if tool != .crop { try await wait("draw one object") { editor.doc.annotations.count == count + 1 } }
    }

    private static func beginText(in editor: Editor) async throws {
        editor.doc.tool = .text
        try await click(editor.window, at: editor.point(-50, 0))
        try await wait("text field open") { editor.canvas.subviews.contains { $0 is NSTextField } }
    }

    private static func same(_ a: [Annotation], _ b: [Annotation]) -> Bool {
        a.elementsEqual(b) { $0.id == $1.id && $0.hasSameContent(as: $1) }
    }

    private static func close(_ editor: Editor, _ way: Way) async throws {
        switch way {
        case .button:
            guard let button = editor.window.standardWindowButton(.closeButton) else { throw Problem("window has no close button") }
            try await click(editor.window, at: button.convert(button.bounds.center, to: nil))
        case .commandW:
            try await key(kVK_ANSI_W, "w", .command)
        }
    }

    private static func expectCloses(_ editor: Editor, _ way: Way, _ what: String) async throws {
        let before = sheets
        try await close(editor, way)
        try await wait("\(what): close (\(way))") { !editor.window.isVisible }
        expect(sheets == before && NSApp.modalWindow == nil, "\(what): no prompts (\(way))")
    }

    @discardableResult
    private static func expectAsks(_ editor: Editor, _ way: Way, _ what: String) async throws -> NSWindow {
        let before = sheets
        try await close(editor, way)
        try await wait("\(what): prompt (\(way))") { editor.window.attachedSheet != nil }
        guard let sheet = editor.window.attachedSheet else { throw Problem("\(what): missing prompt") }
        try await pause(350) // let the sheet finish sliding down
        expect(sheets == before + 1 && editor.window.isVisible, "\(what): one prompt with editor open (\(way))")
        return sheet
    }

    // MARK: App-modal dialogs

    private enum Dialog: CaseIterable { case history, preset, folder }

    private static func open(_ dialog: Dialog) async throws -> NSWindow {
        switch dialog {
        case .history:
            // Use an empty model to prevent deletion if Clear is clicked accidentally.
            // Run outside a Task, just like a click, to avoid blocking the main queue.
            RunLoop.main.perform { MainActor.assumeIsolated { HistoryModel().clearAll() } }
            wake()
        case .preset:
            let editor = try await openEditor()
            editor.doc.background = EditorBackground()
            try await click(button: "Background (B)", in: editor.window)
            let name = "Save current background as preset…"
            let popover = { NSApp.windows.first { $0.isVisible && $0 !== editor.window && find(name, in: $0) != nil } }
            try await wait("background options") { popover() != nil }
            try await pause(300)
            guard let window = popover() else { throw Problem("missing background options") }
            try await click(button: name, in: window)
        case .folder:
            SettingsWindowController.show()
            guard let window = NSApp.windows.first(where: { $0.windowController is SettingsWindowController }) else { throw Problem("missing Settings") }
            try await pause(500) // wait for the list and buttons to settle
            try await click(button: "Choose…", in: window)
        }
        try await wait("\(dialog): dialog open") { NSApp.modalWindow?.isVisible == true }
        guard let window = NSApp.modalWindow else { throw Problem("\(dialog): missing dialog") }
        try await pause(200)
        switch dialog {
        case .history: expect(texts(in: window.contentView).contains("Clear history?"), "history dialog")
        case .preset: expect(texts(in: window.contentView).contains("Preset Name"), "preset dialog")
        case .folder: expect((window as? NSOpenPanel)?.canChooseDirectories == true, "folder chooser")
        }
        return window
    }

    /// Choose Cancel.
    private static func answer(_ dialog: Dialog) async throws {
        guard let window = NSApp.modalWindow else { throw Problem("\(dialog): already closed") }
        if let panel = window as? NSOpenPanel { panel.cancel(nil) } else { try await click(button: "Cancel", sheet: window) }
        try await wait("\(dialog): Cancel dismisses dialog") { NSApp.modalWindow == nil }
    }

    // MARK: Capture

    private static var overlays: [NSWindow] { NSApp.windows.filter { $0 is OverlayWindow && $0.isVisible } }

    /// Delivered captures live in a temporary folder reserved for this test.
    private static var captures: [URL] { files(in: Output.tempFolder).filter { $0.pathExtension != "" && !$0.hasDirectoryPath } }

    private static func files(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private static func removeCaptures() { captures.forEach { try? FileManager.default.removeItem(at: $0) } }

    private static func startSelector(_ action: HotkeyAction) async throws {
        try await pause(100)
        CaptureCoordinator.shared.perform(action)
        try await wait("\(action): selector on every display", 8) { overlays.count == NSScreen.screens.count }
        try await pause(150)
    }

    /// Rectangle in points from the display's top-left corner.
    private static func selectArea(_ rect: CGRect, on screen: NSScreen) async throws {
        guard let overlay = overlays.first(where: { $0.frame == screen.frame }) else { throw Problem("missing selector on display") }
        let h = overlay.frame.height
        try await drag(overlay, from: CGPoint(x: rect.minX, y: h - rect.minY), to: CGPoint(x: rect.maxX, y: h - rect.maxY))
        try await wait("releasing the mouse dismisses the selector") { overlays.isEmpty }
        // AppKit continues delivering mouse movements to the closed window while a dialog is open.
        for x in [10.0, 20, 30] { post(.mouseMoved, overlay, CGPoint(x: x, y: 40)) }
        try await pause(60)
    }

    private static func clickOverlay(at global: CGPoint) async throws {
        guard let overlay = overlays.first(where: { $0.frame.contains(global) }) else { throw Problem("no selector at point") }
        try await click(overlay, at: overlay.convertPoint(fromScreen: global))
        try await wait("click dismisses selector") { overlays.isEmpty }
    }

    @discardableResult
    private static func expectCapture(_ size: CGSize, _ what: String) async throws -> CGImage {
        try await wait("\(what): capture delivered") { !captures.isEmpty }
        try await pause(250)
        expect(captures.count == 1, "\(what): expected one image, got \(captures.count)")
        guard let image = captures.first.flatMap(readImage) else { throw Problem("\(what): unreadable image") }
        expect(image.pixelSize == size, "\(what): \(image.pixelSize), expected \(size)")
        return image
    }

    /// One image matching the last drag received by the selector, rounded outward to whole points.
    private static func expectCaptureOfDrag(_ mouse: OverlayMouse, on screen: NSScreen, _ what: String) async throws {
        try await wait("\(what): capture delivered") { !captures.isEmpty }
        try await pause(250)
        expect(captures.count == 1, "\(what): expected one image, got \(captures.count)")
        guard let image = captures.first.flatMap(readImage) else { throw Problem("\(what): unreadable image") }
        guard let drag = mouse.lastDrag else { throw Problem("\(what): no mouse down/up pair reached the selector — \(mouse.summary)") }
        // Simulated events can deviate slightly from the requested 213 × 141 pt. Observed drift was up to 4 pt.
        expect(abs(drag.width - 213) <= 6 && abs(drag.height - 141) <= 6, "\(what): received drag \(drag.size) pt, requested 213 × 141 pt (±6)")
        let got = CGSize(width: image.pixelSize.width / screen.backingScaleFactor, height: image.pixelSize.height / screen.backingScaleFactor)
        expect(got == drag.integral.size,
               "\(what): capture \(got) pt, selector received \(drag) pt (integral: \(drag.integral.size)) — \(mouse.summary)")
    }

    /// Mouse down, drag, and mouse up events received by this process, with global AppKit coordinates.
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

        /// Rectangle from the last mouse down to the final drag event before mouse up in a selector window.
        /// The selection ends at the last dragged point. Mouse up does not change it.
        var lastDrag: CGRect? {
            guard let upIndex = events.lastIndex(where: { $0.overlay && $0.type == .leftMouseUp }),
                  let downIndex = events[..<upIndex].lastIndex(where: { $0.overlay && $0.type == .leftMouseDown }) else { return nil }
            let down = events[downIndex].point
            let end = events[downIndex..<upIndex].last(where: { $0.overlay && $0.type == .leftMouseDragged })?.point ?? down
            return CGRect(x: min(down.x, end.x), y: min(down.y, end.y), width: abs(end.x - down.x), height: abs(end.y - down.y))
        }

        var summary: String {
            events.isEmpty ? "none" : events.map {
                "\($0.type.rawValue)@\($0.overlay ? "selector" : "other")/active=\($0.active)/\(String(format: "%.1f,%.1f", $0.point.x, $0.point.y))"
            }.joined(separator: " ")
        }
    }

    private final class TargetWindow: NSWindow {}

    /// Place a test window in a corner of the first screen, away from centered dialogs.
    private static func targetWindow(size: CGSize) throws -> NSWindow {
        guard let screen = NSScreen.screens.first else { throw Problem("no display") }
        let window = TargetWindow(contentRect: CGRect(origin: CGPoint(x: screen.visibleFrame.minX + 60, y: screen.visibleFrame.minY + 140), size: size),
                                  styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
        window.level = .floating
        window.orderFrontRegardless()
        return window
    }

    /// Irregular scrolling blocks provide features for the stitcher to align.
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
            .map { $0.level == .notice ? $0.composedMessage : "unexpected level: \($0.composedMessage)" }
    }

    private static func click(_ editor: Editor, _ tool: String, active: String, modal: String = "none", selector: String = "no") -> String {
        "click window=\(editor.window.windowNumber) tool=\(tool) active=\(active) modal=\(modal) selector=\(selector)"
    }

    /// Expect an exact sequence of new lines. An optional prefix narrows the comparison.
    private static func expectLog(_ what: String, _ lines: [String], only: String = "", _ action: () async throws -> Void) async throws {
        let before = try logLines().count
        try await action()
        try await pause(400)
        let new = try logLines().dropFirst(before).filter { only.isEmpty || $0.hasPrefix(only) }
        expect(Array(new) == lines, "\(what): \(Array(new)), expected \(lines)")
    }
}
