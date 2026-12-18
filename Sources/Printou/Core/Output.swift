import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Image or video shared by Quick Access, the editor and pinned windows.
@MainActor
final class CaptureItem: ObservableObject, Identifiable {
    enum Kind { case image, video, gif }

    let id = UUID()
    let kind: Kind
    @Published var image: CGImage? // full image or video thumbnail
    @Published var fileURL: URL
    @Published var isInUserFolder: Bool
    let scale: CGFloat

    init(kind: Kind, image: CGImage?, fileURL: URL, scale: CGFloat, isInUserFolder: Bool) {
        self.kind = kind
        self.image = image
        self.fileURL = fileURL
        self.scale = scale
        self.isInUserFolder = isInUserFolder
    }
}

enum Output {
    static var tempFolder: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Printou", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func defaultPattern(for language: AppLanguage, bundle: Bundle = .main) -> String {
        bundle.localizedString(forKey: "Printou {date} at {time}", value: nil, table: nil,
                               localizations: [Locale.Language(identifier: language.rawValue)])
    }

    /// Expand {date}, {time} and {app}, preserving support for {data} and {hora}.
    static func baseName(pattern: String? = nil, date: Date = Date(), app: String? = nil) -> String {
        let pattern = pattern ?? Settings.shared.fileNamePattern
        let app = app ?? NSWorkspace.shared.frontmostApplication?.localizedName ?? "Mac"
        let fallback = defaultPattern(for: .current)
        return expand(pattern: pattern, fallback: fallback, date: date, app: app)
    }

    private static func expand(pattern: String, fallback: String, date: Date, app: String) -> String {
        let day = DateFormatter(), time = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        time.locale = day.locale
        day.dateFormat = "yyyy-MM-dd"
        time.dateFormat = "HH.mm.ss"
        let dayText = day.string(from: date)
        let timeText = time.string(from: date)
        let name = pattern
            .replacingOccurrences(of: "{date}", with: dayText)
            .replacingOccurrences(of: "{time}", with: timeText)
            .replacingOccurrences(of: "{data}", with: dayText)
            .replacingOccurrences(of: "{hora}", with: timeText)
            .replacingOccurrences(of: "{app}", with: app)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard name.isEmpty else { return name }
        return fallback
            .replacingOccurrences(of: "{date}", with: dayText)
            .replacingOccurrences(of: "{time}", with: timeText)
    }

    /// Ask for a filename if enabled, keeping the suggestion on cancellation.
    @MainActor
    static func askName(suggested: String) -> String {
        guard Settings.shared.askForName else { return suggested }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "Capture Name")
        let field = NSTextField(string: suggested)
        field.frame = CGRect(x: 0, y: 0, width: 320, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Use Default Name"))
        alert.window.initialFirstResponder = field
        let response = alert.runModal()
        let name = field.stringValue.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/", with: "-")
        return response == .alertFirstButtonReturn && !name.isEmpty ? name : suggested
    }

    static func uniqueURL(in folder: URL, name: String, ext: String) -> URL {
        var url = folder.appendingPathComponent(name).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) (\(n))").appendingPathExtension(ext)
            n += 1
        }
        return url
    }

    static func encode(_ image: CGImage, format: ImageFormat, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        let type: CFString = switch format {
        case .png: UTType.png.identifier as CFString
        case .jpeg: UTType.jpeg.identifier as CFString
        case .heic: UTType.heic.identifier as CFString
        }
        guard let dest = CGImageDestinationCreateWithData(data, type, 1, nil) else { return nil }
        var props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 72 * scale,
            kCGImagePropertyDPIHeight: 72 * scale,
        ]
        if format != .png {
            props[kCGImageDestinationLossyCompressionQuality] = 0.9
            props[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1)
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Write to the user's folder or, when toUserFolder is false, to a temporary folder
    /// so drag and drop has a backing file.
    static func write(_ image: CGImage, scale: CGFloat, toUserFolder: Bool, format: ImageFormat? = nil, name: String? = nil) throws -> URL {
        let settings = Settings.shared
        let format = format ?? settings.imageFormat
        let folder = toUserFolder ? settings.saveFolder : tempFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var name = name ?? baseName()
        if settings.retinaSuffix, scale >= 2, !name.hasSuffix("@2x") { name += "@2x" }
        let url = uniqueURL(in: folder, name: name, ext: format.fileExtension)
        try write(image, scale: scale, to: url)
        return url
    }

    static func write(_ image: CGImage, scale: CGFloat, to url: URL) throws {
        let ext = url.pathExtension.lowercased()
        let format: ImageFormat = ["jpg", "jpeg"].contains(ext) ? .jpeg : (ext == "heic" ? .heic : .png)
        guard let data = encode(image, format: format, scale: scale) else {
            throw NSError(domain: "Printou", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t encode the image.")])
        }
        try data.write(to: url, options: .atomic)
    }

    /// Copy a file, an image or both according to Settings.
    static func copyToPasteboard(_ image: CGImage, scale: CGFloat, fileURL: URL? = nil) {
        let mode = Settings.shared.clipboardMode
        if mode == .file, let fileURL {
            copyFileToPasteboard(fileURL)
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        if let png = encode(image, format: .png, scale: scale) { item.setData(png, forType: .png) }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        if let tiff = rep.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        if mode == .fileAndImage, let fileURL { item.setString(fileURL.absoluteString, forType: .fileURL) }
        pb.writeObjects([item])
    }

    static func copyFileToPasteboard(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
    }

    /// Move a temporary file into the capture folder.
    static func moveToUserFolder(_ url: URL) throws -> URL {
        let folder = Settings.shared.saveFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = uniqueURL(in: folder, name: url.deletingPathExtension().lastPathComponent, ext: url.pathExtension)
        try FileManager.default.moveItem(at: url, to: dest)
        return dest
    }

    static func cleanTempFolder() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: tempFolder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let limit = Date().addingTimeInterval(-Double(max(1, Settings.shared.historyDays)) * 24 * 3600)
        for f in files {
            let date = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if date < limit { try? fm.removeItem(at: f) }
        }
    }
}

enum History {
    private static let key = "recentCaptures"

    static var recent: [URL] {
        (UserDefaults.standard.stringArray(forKey: key) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func add(_ url: URL) {
        var paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        paths.removeAll { $0 == url.path }
        paths.insert(url.path, at: 0)
        UserDefaults.standard.set(Array(paths.prefix(300)), forKey: key)
        NotificationCenter.default.post(name: .historyChanged, object: nil)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
        NotificationCenter.default.post(name: .historyChanged, object: nil)
    }
}

extension Notification.Name {
    static let historyChanged = Notification.Name("PrintouHistoryChanged")
}

enum Sound {
    private static let base = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/"
    private static var cache: [ShutterSound: NSSound] = [:]

    static func sound(_ kind: ShutterSound) -> NSSound? {
        if let s = cache[kind] { return s }
        let s: NSSound? = switch kind {
        case .system: NSSound(contentsOfFile: base + "Screen Capture.aif", byReference: true)
        case .shutter: NSSound(contentsOfFile: base + "Shutter.aif", byReference: true)
        case .grab: NSSound(contentsOfFile: base + "Grab.aif", byReference: true)
        case .tink: NSSound(named: "Tink")
        case .pop: NSSound(named: "Pop")
        }
        cache[kind] = s
        return s
    }

    static func shutter() {
        guard Settings.shared.playSound else { return }
        let s = sound(Settings.shared.shutterSound) ?? NSSound(named: "Tink")
        s?.stop()
        s?.play()
    }
}

/// Before saving, optionally downscale Retina images to 1x and add a one-pixel border.
enum ImagePostProcess {
    @MainActor
    static func apply(_ image: CGImage, scale: CGFloat, skipBackground: Bool? = nil) -> (CGImage, CGFloat) {
        var img = image, s = scale
        // Hold Shift during capture to skip the automatic background.
        let name = Settings.shared.autoBackgroundPreset
        if !name.isEmpty, !(skipBackground ?? NSEvent.modifierFlags.contains(.shift)),
           let preset = Settings.shared.backgroundPresets.first(where: { $0.name == name }),
           let framed = EditorDocument.applyBackground(EditorBackground(preset), to: img, pixelScale: s) {
            img = framed
        }
        if Settings.shared.scaleRetinaTo1x, scale > 1,
           let ctx = makeTopLeftContext(width: Int(CGFloat(image.width) / scale), height: Int(CGFloat(image.height) / scale)) {
            ctx.interpolationQuality = .high
            drawImageTopLeft(image, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height), ctx: ctx)
            if let out = ctx.makeImage() { img = out; s = 1 }
        }
        if Settings.shared.addBorder, let ctx = makeTopLeftContext(width: img.width, height: img.height) {
            drawImageTopLeft(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height), ctx: ctx)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.25))
            ctx.setLineWidth(s)
            ctx.stroke(CGRect(x: 0, y: 0, width: img.width, height: img.height).insetBy(dx: s / 2, dy: s / 2))
            if let out = ctx.makeImage() { img = out }
        }
        return (img, s)
    }
}
