import AppKit
import Carbon.HIToolbox
import Combine

// MARK: - Opções

protocol SettingOption: RawRepresentable, CaseIterable, Identifiable, Hashable where RawValue == String, AllCases: RandomAccessCollection {
    var title: String { get }
}

extension SettingOption {
    var id: String { rawValue }
}

enum ImageFormat: String, SettingOption {
    case png, jpeg, heic
    var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        }
    }
    var title: String { rawValue.uppercased() }
}

enum KeystrokeMode: String, SettingOption {
    case off, shortcuts, all
    var title: String {
        switch self {
        case .off: "Não mostrar"
        case .shortcuts: "Só atalhos (⌘, ⌃, ⌥)"
        case .all: "Todas as teclas"
        }
    }
}

enum ShutterSound: String, SettingOption {
    case system, shutter, grab, tink, pop
    var title: String {
        switch self {
        case .system: "Padrão do sistema"
        case .shutter: "Obturador"
        case .grab: "Clique"
        case .tink: "Tink"
        case .pop: "Pop"
        }
    }
}

enum QuickAccessPosition: String, SettingOption {
    case left, right
    var title: String { self == .left ? "Esquerda" : "Direita" }
}

enum AutoCloseAction: String, SettingOption {
    case close, saveAndClose
    var title: String { self == .close ? "Só fechar" : "Salvar e fechar" }
}

enum WindowBackground: String, SettingOption, Codable {
    case transparent, desktop, custom, sunset, ocean, forest, graphite
    var title: String {
        switch self {
        case .transparent: "Transparente"
        case .desktop: "Papel de parede da mesa"
        case .custom: "Imagem personalizada"
        case .sunset: "Degradê pôr do sol"
        case .ocean: "Degradê oceano"
        case .forest: "Degradê floresta"
        case .graphite: "Grafite"
        }
    }
}

enum RecordingResolution: String, SettingOption {
    case original, p2160, p1440, p1080, p720
    var title: String {
        switch self {
        case .original: "Original"
        case .p2160: "4K (2160p)"
        case .p1440: "1440p"
        case .p1080: "1080p"
        case .p720: "720p"
        }
    }
    /// Altura máxima em pixels (nil = sem limite).
    var maxHeight: CGFloat? {
        switch self {
        case .original: nil
        case .p2160: 2160
        case .p1440: 1440
        case .p1080: 1080
        case .p720: 720
        }
    }
}

enum ClipboardMode: String, SettingOption {
    case fileAndImage, image, file
    var title: String {
        switch self {
        case .fileAndImage: "Arquivo e imagem (padrão)"
        case .image: "Só a imagem"
        case .file: "Só o arquivo"
        }
    }
}

enum OCRLanguage: String, SettingOption {
    case auto, ptBR = "pt-BR", enUS = "en-US", es = "es-ES", fr = "fr-FR", de = "de-DE", it = "it-IT"
    var title: String {
        switch self {
        case .auto: "Detectar automaticamente"
        case .ptBR: "Português"
        case .enUS: "Inglês"
        case .es: "Espanhol"
        case .fr: "Francês"
        case .de: "Alemão"
        case .it: "Italiano"
        }
    }
}

// MARK: - Atalhos

struct Hotkey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32 // máscara do Carbon

    var display: String { modifierSymbols + Hotkey.keyName(keyCode) }

    var modifierSymbols: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s
    }

    var cocoaModifiers: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        return f
    }

    var menuKeyEquivalent: String {
        let name = Hotkey.keyName(keyCode)
        return name.count == 1 ? name.lowercased() : ""
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    static func keyName(_ keyCode: UInt32) -> String {
        let special: [Int: String] = [
            kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Espaço", kVK_Delete: "⌫", kVK_Escape: "⎋",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_DownArrow: "↓", kVK_UpArrow: "↑",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let s = special[Int(keyCode)] { return s }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return "?" }
            var deadKeys: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &length, &chars)
            return String(utf16CodeUnits: chars, count: length).uppercased()
        }
    }
}

enum HotkeyAction: String, CaseIterable, Codable, Identifiable {
    // Geral
    case allInOne, toggleDesktopIcons, openCaptureHistory, restoreLastCapture
    // Capturas
    case captureArea, capturePreviousArea, captureFullscreen, captureWindow, selfTimer
    case captureAreaCopy, captureAreaSave, captureAreaAnnotate, captureAreaPin
    // Gravação
    case recordScreen, recordGIF, pauseRecording, restartRecording, toggleCamera
    // Rolagem
    case scrollingCapture
    // OCR
    case captureText, captureTextWithBreaks, captureTextWithoutBreaks
    // Acesso rápido
    case toggleOverlays, saveAllOverlays, closeAllOverlays
    // Fixar
    case pinChooseImage, pinClipboard, togglePins, closeAllPins, pinLastCapture
    // Anotar
    case annotateOpenFile, annotateClipboard, annotateLastCapture

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allInOne: "Tudo em um"
        case .toggleDesktopIcons: "Mostrar/ocultar ícones da mesa"
        case .openCaptureHistory: "Abrir histórico de capturas"
        case .restoreLastCapture: "Reabrir última captura"
        case .captureArea: "Capturar área"
        case .capturePreviousArea: "Capturar área anterior"
        case .captureFullscreen: "Capturar tela inteira"
        case .captureWindow: "Capturar janela"
        case .selfTimer: "Captura com timer"
        case .captureAreaCopy: "Capturar área e copiar"
        case .captureAreaSave: "Capturar área e salvar"
        case .captureAreaAnnotate: "Capturar área e anotar"
        case .captureAreaPin: "Capturar área e fixar na tela"
        case .recordScreen: "Gravar tela / parar gravação"
        case .recordGIF: "Gravar GIF"
        case .pauseRecording: "Pausar/retomar gravação"
        case .restartRecording: "Reiniciar gravação"
        case .toggleCamera: "Ligar/desligar câmera"
        case .scrollingCapture: "Captura com rolagem"
        case .captureText: "Capturar texto (OCR)"
        case .captureTextWithBreaks: "Capturar texto com quebras de linha"
        case .captureTextWithoutBreaks: "Capturar texto sem quebras de linha"
        case .toggleOverlays: "Mostrar/ocultar miniaturas"
        case .saveAllOverlays: "Salvar todas as miniaturas"
        case .closeAllOverlays: "Fechar todas as miniaturas"
        case .pinChooseImage: "Escolher imagem e fixar"
        case .pinClipboard: "Fixar imagem copiada"
        case .togglePins: "Mostrar/ocultar imagens fixadas"
        case .closeAllPins: "Fechar todas as imagens fixadas"
        case .pinLastCapture: "Fixar última captura"
        case .annotateOpenFile: "Abrir arquivo para anotar"
        case .annotateClipboard: "Anotar imagem copiada"
        case .annotateLastCapture: "Anotar última captura"
        }
    }

    var section: String {
        switch self {
        case .allInOne, .toggleDesktopIcons, .openCaptureHistory, .restoreLastCapture: "Geral"
        case .captureArea, .capturePreviousArea, .captureFullscreen, .captureWindow, .selfTimer,
             .captureAreaCopy, .captureAreaSave, .captureAreaAnnotate, .captureAreaPin: "Capturas"
        case .recordScreen, .recordGIF, .pauseRecording, .restartRecording, .toggleCamera: "Gravação de tela"
        case .scrollingCapture: "Captura com rolagem"
        case .captureText, .captureTextWithBreaks, .captureTextWithoutBreaks: "Texto (OCR)"
        case .toggleOverlays, .saveAllOverlays, .closeAllOverlays: "Acesso rápido"
        case .pinChooseImage, .pinClipboard, .togglePins, .closeAllPins, .pinLastCapture: "Fixar na tela"
        case .annotateOpenFile, .annotateClipboard, .annotateLastCapture: "Anotar"
        }
    }

    static var sections: [String] {
        var seen: [String] = []
        for a in allCases where !seen.contains(a.section) { seen.append(a.section) }
        return seen
    }

    var defaultHotkey: Hotkey? {
        let m = UInt32(controlKey | shiftKey)
        let key: Int? = switch self {
        case .captureFullscreen: kVK_ANSI_3
        case .captureArea: kVK_ANSI_4
        case .captureWindow: kVK_ANSI_5
        case .capturePreviousArea: kVK_ANSI_6
        case .captureText: kVK_ANSI_7
        case .scrollingCapture: kVK_ANSI_8
        case .recordScreen: kVK_ANSI_9
        case .allInOne: kVK_ANSI_2
        default: nil
        }
        return key.map { Hotkey(keyCode: UInt32($0), modifiers: m) }
    }

    var carbonID: UInt32 { UInt32(Self.allCases.firstIndex(of: self)! + 1) }

    static var defaults: [HotkeyAction: Hotkey] {
        Dictionary(uniqueKeysWithValues: allCases.compactMap { a in a.defaultHotkey.map { (a, $0) } })
    }
}

// MARK: - Persistência

final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    // Geral
    @Published var showMenuBarIcon: Bool { didSet { d.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    @Published var hideDesktopIcons: Bool { didSet { d.set(hideDesktopIcons, forKey: "hideDesktopIcons") } }
    @Published var playSound: Bool { didSet { d.set(playSound, forKey: "playSound") } }
    @Published var shutterSound: ShutterSound { didSet { d.set(shutterSound.rawValue, forKey: "shutterSound") } }

    // Depois de capturar: imagem
    @Published var showQuickAccess: Bool { didSet { d.set(showQuickAccess, forKey: "showQuickAccess") } }
    @Published var copyToClipboard: Bool { didSet { d.set(copyToClipboard, forKey: "copyToClipboard") } }
    @Published var saveToFile: Bool { didSet { d.set(saveToFile, forKey: "saveToFile") } }
    @Published var afterShotAnnotate: Bool { didSet { d.set(afterShotAnnotate, forKey: "afterShotAnnotate") } }
    @Published var afterShotPin: Bool { didSet { d.set(afterShotPin, forKey: "afterShotPin") } }
    // Depois de capturar: gravação
    @Published var afterRecQuickAccess: Bool { didSet { d.set(afterRecQuickAccess, forKey: "afterRecQuickAccess") } }
    @Published var afterRecCopy: Bool { didSet { d.set(afterRecCopy, forKey: "afterRecCopy") } }
    @Published var afterRecSave: Bool { didSet { d.set(afterRecSave, forKey: "afterRecSave") } }
    @Published var afterRecEditor: Bool { didSet { d.set(afterRecEditor, forKey: "afterRecEditor") } }

    // Acesso rápido
    @Published var qaPosition: QuickAccessPosition { didSet { d.set(qaPosition.rawValue, forKey: "qaPosition") } }
    @Published var qaFollowActiveScreen: Bool { didSet { d.set(qaFollowActiveScreen, forKey: "qaFollowActiveScreen") } }
    @Published var qaSize: Double { didSet { d.set(qaSize, forKey: "qaSize") } }
    @Published var qaAutoClose: Bool { didSet { d.set(qaAutoClose, forKey: "qaAutoClose") } }
    @Published var qaAutoCloseAction: AutoCloseAction { didSet { d.set(qaAutoCloseAction.rawValue, forKey: "qaAutoCloseAction") } }
    @Published var qaAutoCloseInterval: Double { didSet { d.set(qaAutoCloseInterval, forKey: "qaAutoCloseInterval") } }
    @Published var qaCloseAfterDrag: Bool { didSet { d.set(qaCloseAfterDrag, forKey: "qaCloseAfterDrag") } }
    @Published var qaSaveAsks: Bool { didSet { d.set(qaSaveAsks, forKey: "qaSaveAsks") } }

    // Fundo de janelas
    @Published var windowBackground: WindowBackground { didSet { d.set(windowBackground.rawValue, forKey: "windowBackground") } }
    @Published var windowPadding: Double { didSet { d.set(windowPadding, forKey: "windowPadding") } }
    @Published var windowShadow: Bool { didSet { d.set(windowShadow, forKey: "windowShadow") } }

    // Capturas
    @Published var imageFormat: ImageFormat { didSet { d.set(imageFormat.rawValue, forKey: "imageFormat") } }
    @Published var convertToSRGB: Bool { didSet { d.set(convertToSRGB, forKey: "convertToSRGB") } }
    @Published var scaleRetinaTo1x: Bool { didSet { d.set(scaleRetinaTo1x, forKey: "scaleRetinaTo1x") } }
    @Published var addBorder: Bool { didSet { d.set(addBorder, forKey: "addBorder") } }
    @Published var freezeScreen: Bool { didSet { d.set(freezeScreen, forKey: "freezeScreen") } }
    @Published var selfTimerSeconds: Int { didSet { d.set(selfTimerSeconds, forKey: "selfTimerSeconds") } }
    @Published var showCursorOnScreenshots: Bool { didSet { d.set(showCursorOnScreenshots, forKey: "showCursorOnScreenshots") } }
    @Published var showCoordinates: Bool { didSet { d.set(showCoordinates, forKey: "showCoordinates") } }
    @Published var crosshair: Bool { didSet { d.set(crosshair, forKey: "crosshair") } }
    @Published var magnifier: Bool { didSet { d.set(magnifier, forKey: "magnifier") } }

    // Gravação
    @Published var recShowControls: Bool { didSet { d.set(recShowControls, forKey: "recShowControls") } }
    @Published var recRememberSelection: Bool { didSet { d.set(recRememberSelection, forKey: "recRememberSelection") } }
    @Published var recTimeInMenuBar: Bool { didSet { d.set(recTimeInMenuBar, forKey: "recTimeInMenuBar") } }
    @Published var recDimScreen: Bool { didSet { d.set(recDimScreen, forKey: "recDimScreen") } }
    @Published var recCountdown: Bool { didSet { d.set(recCountdown, forKey: "recCountdown") } }
    @Published var recordShowCursor: Bool { didSet { d.set(recordShowCursor, forKey: "recordShowCursor") } }
    @Published var showClicks: Bool { didSet { d.set(showClicks, forKey: "showClicks") } }
    @Published var keystrokeMode: KeystrokeMode { didSet { d.set(keystrokeMode.rawValue, forKey: "keystrokeMode") } }
    @Published var recordCamera: Bool { didSet { d.set(recordCamera, forKey: "recordCamera") } }
    @Published var recordFPS: Int { didSet { d.set(recordFPS, forKey: "recordFPS") } }
    @Published var recMaxResolution: RecordingResolution { didSet { d.set(recMaxResolution.rawValue, forKey: "recMaxResolution") } }
    @Published var recScaleRetinaTo1x: Bool { didSet { d.set(recScaleRetinaTo1x, forKey: "recScaleRetinaTo1x") } }
    @Published var recordSystemAudio: Bool { didSet { d.set(recordSystemAudio, forKey: "recordSystemAudio") } }
    @Published var recordMicrophone: Bool { didSet { d.set(recordMicrophone, forKey: "recordMicrophone") } }
    @Published var recMono: Bool { didSet { d.set(recMono, forKey: "recMono") } }
    @Published var gifFPS: Int { didSet { d.set(gifFPS, forKey: "gifFPS") } }
    @Published var gifWidth: Int { didSet { d.set(gifWidth, forKey: "gifWidth") } }

    // Anotar
    @Published var inverseArrow: Bool { didSet { d.set(inverseArrow, forKey: "inverseArrow") } }
    @Published var smoothDrawing: Bool { didSet { d.set(smoothDrawing, forKey: "smoothDrawing") } }
    @Published var objectShadow: Bool { didSet { d.set(objectShadow, forKey: "objectShadow") } }
    @Published var editorAlwaysOnTop: Bool { didSet { d.set(editorAlwaysOnTop, forKey: "editorAlwaysOnTop") } }
    @Published var showDockIcon: Bool { didSet { d.set(showDockIcon, forKey: "showDockIcon") } }

    // Avançado
    @Published var askForName: Bool { didSet { d.set(askForName, forKey: "askForName") } }
    @Published var fileNamePattern: String { didSet { d.set(fileNamePattern, forKey: "fileNamePattern") } }
    @Published var retinaSuffix: Bool { didSet { d.set(retinaSuffix, forKey: "retinaSuffix") } }
    @Published var clipboardMode: ClipboardMode { didSet { d.set(clipboardMode.rawValue, forKey: "clipboardMode") } }
    @Published var historyDays: Int { didSet { d.set(historyDays, forKey: "historyDays") } }
    @Published var ocrLanguage: OCRLanguage { didSet { d.set(ocrLanguage.rawValue, forKey: "ocrLanguage") } }
    @Published var ocrKeepLineBreaks: Bool { didSet { d.set(ocrKeepLineBreaks, forKey: "ocrKeepLineBreaks") } }
    @Published var allInOneRemember: Bool { didSet { d.set(allInOneRemember, forKey: "allInOneRemember") } }
    @Published var pinRounded: Bool { didSet { d.set(pinRounded, forKey: "pinRounded") } }
    @Published var pinShadow: Bool { didSet { d.set(pinShadow, forKey: "pinShadow") } }
    @Published var pinBorder: Bool { didSet { d.set(pinBorder, forKey: "pinBorder") } }
    @Published var urlSchemeAPI: Bool { didSet { d.set(urlSchemeAPI, forKey: "urlSchemeAPI") } }

    var saveFolder: URL {
        get {
            UserDefaults.standard.string(forKey: "saveFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue.path, forKey: "saveFolder")
        }
    }

    // Novos (comparação com o CleanShot)
    @Published var autoExpandCanvas: Bool { didSet { d.set(autoExpandCanvas, forKey: "autoExpandCanvas") } }
    @Published var recShowPrepBar: Bool { didSet { d.set(recShowPrepBar, forKey: "recShowPrepBar") } }
    @Published var recMicrophoneID: String { didSet { d.set(recMicrophoneID, forKey: "recMicrophoneID") } }
    @Published var recCameraID: String { didSet { d.set(recCameraID, forKey: "recCameraID") } }
    @Published var recHideCursorIdle: Bool { didSet { d.set(recHideCursorIdle, forKey: "recHideCursorIdle") } }
    @Published var recHideCursorTyping: Bool { didSet { d.set(recHideCursorTyping, forKey: "recHideCursorTyping") } }
    @Published var customWallpaperPath: String { didSet { d.set(customWallpaperPath, forKey: "customWallpaperPath") } }
    @Published var myColors: [String] { didSet { d.set(myColors, forKey: "myColors") } }
    @Published var autoBackgroundPreset: String { didSet { d.set(autoBackgroundPreset, forKey: "autoBackgroundPreset") } }
    @Published var backgroundPresets: [BackgroundPreset] {
        didSet { d.set(try? JSONEncoder().encode(backgroundPresets), forKey: "backgroundPresets") }
    }

    @Published var hotkeys: [HotkeyAction: Hotkey] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(hotkeys), forKey: "hotkeys.v2") }
    }

    private init() {
        autoExpandCanvas = d.object(forKey: "autoExpandCanvas") as? Bool ?? false
        recShowPrepBar = d.object(forKey: "recShowPrepBar") as? Bool ?? true
        recMicrophoneID = d.string(forKey: "recMicrophoneID") ?? ""
        recCameraID = d.string(forKey: "recCameraID") ?? ""
        recHideCursorIdle = d.object(forKey: "recHideCursorIdle") as? Bool ?? false
        recHideCursorTyping = d.object(forKey: "recHideCursorTyping") as? Bool ?? false
        customWallpaperPath = d.string(forKey: "customWallpaperPath") ?? ""
        myColors = d.stringArray(forKey: "myColors") ?? []
        autoBackgroundPreset = d.string(forKey: "autoBackgroundPreset") ?? ""
        backgroundPresets = d.data(forKey: "backgroundPresets").flatMap { try? JSONDecoder().decode([BackgroundPreset].self, from: $0) } ?? []
        showMenuBarIcon = d.object(forKey: "showMenuBarIcon") as? Bool ?? true
        hideDesktopIcons = d.object(forKey: "hideDesktopIcons") as? Bool ?? false
        playSound = d.object(forKey: "playSound") as? Bool ?? true
        shutterSound = d.string(forKey: "shutterSound").flatMap(ShutterSound.init(rawValue:)) ?? ShutterSound.system
        showQuickAccess = d.object(forKey: "showQuickAccess") as? Bool ?? true
        copyToClipboard = d.object(forKey: "copyToClipboard") as? Bool ?? false
        saveToFile = d.object(forKey: "saveToFile") as? Bool ?? true
        afterShotAnnotate = d.object(forKey: "afterShotAnnotate") as? Bool ?? false
        afterShotPin = d.object(forKey: "afterShotPin") as? Bool ?? false
        afterRecQuickAccess = d.object(forKey: "afterRecQuickAccess") as? Bool ?? true
        afterRecCopy = d.object(forKey: "afterRecCopy") as? Bool ?? false
        afterRecSave = d.object(forKey: "afterRecSave") as? Bool ?? true
        afterRecEditor = d.object(forKey: "afterRecEditor") as? Bool ?? false
        qaPosition = d.string(forKey: "qaPosition").flatMap(QuickAccessPosition.init(rawValue:)) ?? QuickAccessPosition.left
        qaFollowActiveScreen = d.object(forKey: "qaFollowActiveScreen") as? Bool ?? true
        qaSize = d.object(forKey: "qaSize") as? Double ?? 1.0
        qaAutoClose = d.object(forKey: "qaAutoClose") as? Bool ?? false
        qaAutoCloseAction = d.string(forKey: "qaAutoCloseAction").flatMap(AutoCloseAction.init(rawValue:)) ?? AutoCloseAction.close
        qaAutoCloseInterval = d.object(forKey: "qaAutoCloseInterval") as? Double ?? 30.0
        qaCloseAfterDrag = d.object(forKey: "qaCloseAfterDrag") as? Bool ?? true
        qaSaveAsks = d.object(forKey: "qaSaveAsks") as? Bool ?? false
        windowBackground = d.string(forKey: "windowBackground").flatMap(WindowBackground.init(rawValue:)) ?? WindowBackground.transparent
        windowPadding = d.object(forKey: "windowPadding") as? Double ?? 48.0
        windowShadow = d.object(forKey: "windowShadow") as? Bool ?? true
        imageFormat = d.string(forKey: "imageFormat").flatMap(ImageFormat.init(rawValue:)) ?? ImageFormat.png
        convertToSRGB = d.object(forKey: "convertToSRGB") as? Bool ?? true
        scaleRetinaTo1x = d.object(forKey: "scaleRetinaTo1x") as? Bool ?? false
        addBorder = d.object(forKey: "addBorder") as? Bool ?? false
        freezeScreen = d.object(forKey: "freezeScreen") as? Bool ?? true
        selfTimerSeconds = d.object(forKey: "selfTimerSeconds") as? Int ?? 5
        showCursorOnScreenshots = d.object(forKey: "showCursorOnScreenshots") as? Bool ?? false
        showCoordinates = d.object(forKey: "showCoordinates") as? Bool ?? true
        crosshair = d.object(forKey: "crosshair") as? Bool ?? true
        magnifier = d.object(forKey: "magnifier") as? Bool ?? true
        recShowControls = d.object(forKey: "recShowControls") as? Bool ?? true
        recRememberSelection = d.object(forKey: "recRememberSelection") as? Bool ?? false
        recTimeInMenuBar = d.object(forKey: "recTimeInMenuBar") as? Bool ?? true
        recDimScreen = d.object(forKey: "recDimScreen") as? Bool ?? true
        recCountdown = d.object(forKey: "recCountdown") as? Bool ?? false
        recordShowCursor = d.object(forKey: "recordShowCursor") as? Bool ?? true
        showClicks = d.object(forKey: "showClicks") as? Bool ?? true
        keystrokeMode = d.string(forKey: "keystrokeMode").flatMap(KeystrokeMode.init(rawValue:)) ?? KeystrokeMode.shortcuts
        recordCamera = d.object(forKey: "recordCamera") as? Bool ?? false
        recordFPS = d.object(forKey: "recordFPS") as? Int ?? 30
        recMaxResolution = d.string(forKey: "recMaxResolution").flatMap(RecordingResolution.init(rawValue:)) ?? RecordingResolution.original
        recScaleRetinaTo1x = d.object(forKey: "recScaleRetinaTo1x") as? Bool ?? false
        recordSystemAudio = d.object(forKey: "recordSystemAudio") as? Bool ?? false
        recordMicrophone = d.object(forKey: "recordMicrophone") as? Bool ?? false
        recMono = d.object(forKey: "recMono") as? Bool ?? false
        gifFPS = d.object(forKey: "gifFPS") as? Int ?? 15
        gifWidth = d.object(forKey: "gifWidth") as? Int ?? 800
        inverseArrow = d.object(forKey: "inverseArrow") as? Bool ?? false
        smoothDrawing = d.object(forKey: "smoothDrawing") as? Bool ?? true
        objectShadow = d.object(forKey: "objectShadow") as? Bool ?? true
        editorAlwaysOnTop = d.object(forKey: "editorAlwaysOnTop") as? Bool ?? false
        showDockIcon = d.object(forKey: "showDockIcon") as? Bool ?? true
        askForName = d.object(forKey: "askForName") as? Bool ?? false
        fileNamePattern = d.object(forKey: "fileNamePattern") as? String ?? "Printou {data} às {hora}"
        retinaSuffix = d.object(forKey: "retinaSuffix") as? Bool ?? false
        clipboardMode = d.string(forKey: "clipboardMode").flatMap(ClipboardMode.init(rawValue:)) ?? ClipboardMode.fileAndImage
        historyDays = d.object(forKey: "historyDays") as? Int ?? 3
        ocrLanguage = d.string(forKey: "ocrLanguage").flatMap(OCRLanguage.init(rawValue:)) ?? OCRLanguage.auto
        ocrKeepLineBreaks = d.object(forKey: "ocrKeepLineBreaks") as? Bool ?? true
        allInOneRemember = d.object(forKey: "allInOneRemember") as? Bool ?? true
        pinRounded = d.object(forKey: "pinRounded") as? Bool ?? true
        pinShadow = d.object(forKey: "pinShadow") as? Bool ?? true
        pinBorder = d.object(forKey: "pinBorder") as? Bool ?? true
        urlSchemeAPI = d.object(forKey: "urlSchemeAPI") as? Bool ?? false
        if let data = UserDefaults.standard.data(forKey: "hotkeys.v2"),
           let saved = try? JSONDecoder().decode([HotkeyAction: Hotkey].self, from: data) {
            hotkeys = saved
        } else {
            hotkeys = HotkeyAction.defaults
        }
    }

    func resetHotkeys() { hotkeys = HotkeyAction.defaults }
}

/// Fundo salvo com nome (ferramenta de fundo do editor).
struct BackgroundPreset: Codable, Identifiable, Equatable {
    var id: String { name }
    var name: String
    var style: WindowBackground
    var padding: Double
    var cornerRadius: Double
    var shadow: Bool
}

extension NSColor {
    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }

    convenience init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
