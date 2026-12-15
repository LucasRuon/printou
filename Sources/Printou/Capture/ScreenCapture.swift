import AppKit
import ScreenCaptureKit

struct ScreenSnapshot {
    let screen: NSScreen
    let image: CGImage
    /// Pixels por ponto desta imagem.
    var scale: CGFloat { CGFloat(image.width) / screen.frame.width }
}

struct WindowInfo {
    let id: CGWindowID
    let frame: CGRect // coordenadas globais do Quartz
    let ownerName: String
    let title: String
}

enum CaptureError: LocalizedError {
    case displayNotFound, windowNotFound, cropFailed

    var errorDescription: String? {
        switch self {
        case .displayNotFound: "Não encontrei o monitor para capturar."
        case .windowNotFound: "A janela não está mais disponível."
        case .cropFailed: "Não foi possível recortar a imagem."
        }
    }
}

enum ScreenCapture {
    static var ownPID: pid_t { ProcessInfo.processInfo.processIdentifier }

    /// Janelas do Printou que devem aparecer nas capturas (ex.: a capa dos ícones da mesa).
    nonisolated(unsafe) static var includedWindowIDs: Set<CGWindowID> = []

    static func content() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    static func display(for screen: NSScreen, in content: SCShareableContent) -> SCDisplay? {
        content.displays.first { $0.displayID == screen.displayID }
    }

    /// Filtro do monitor inteiro, sem as janelas do próprio Printou.
    static func filter(for display: SCDisplay, in content: SCShareableContent) -> SCContentFilter {
        let own = content.applications.filter { $0.processID == ownPID }
        let included = content.windows.filter { includedWindowIDs.contains($0.windowID) }
        return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: included)
    }

    /// Foto de um monitor. `sourceRect` está em pontos, com origem no topo esquerdo do monitor.
    static func snapshot(screen: NSScreen, content: SCShareableContent, sourceRect: CGRect? = nil,
                         showsCursor: Bool = false) async throws -> CGImage {
        guard let display = display(for: screen, in: content) else { throw CaptureError.displayNotFound }
        let filter = filter(for: display, in: content)
        let scale = CGFloat(filter.pointPixelScale)
        let rect = sourceRect ?? CGRect(origin: .zero, size: filter.contentRect.size)
        let config = SCStreamConfiguration()
        if let sourceRect { config.sourceRect = sourceRect }
        config.width = max(1, Int((rect.width * scale).rounded()))
        config.height = max(1, Int((rect.height * scale).rounded()))
        config.showsCursor = showsCursor
        config.captureResolution = .best
        if Settings.shared.convertToSRGB { config.colorSpaceName = CGColorSpace.sRGB }
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    static func snapshotAll(content: SCShareableContent) async throws -> [ScreenSnapshot] {
        var result: [ScreenSnapshot] = []
        for screen in NSScreen.screens {
            let image = try await snapshot(screen: screen, content: content)
            result.append(ScreenSnapshot(screen: screen, image: image))
        }
        return result
    }

    /// Captura só a janela (mesmo se estiver coberta), com ou sem sombra.
    static func windowImage(id: CGWindowID, content: SCShareableContent, shadow: Bool) async throws -> (CGImage, CGFloat) {
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw CaptureError.windowNotFound }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = max(1, Int((filter.contentRect.width * scale).rounded()))
        config.height = max(1, Int((filter.contentRect.height * scale).rounded()))
        config.ignoreShadowsSingleWindow = !shadow
        config.shouldBeOpaque = false
        config.showsCursor = false
        config.captureResolution = .best
        if Settings.shared.convertToSRGB { config.colorSpaceName = CGColorSpace.sRGB }
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return (image, scale)
    }

    /// Janelas visíveis, da frente para trás (ordem do Quartz).
    static func onScreenWindows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        return list.compactMap { d in
            guard (d[kCGWindowLayer as String] as? Int) == 0,
                  let id = d[kCGWindowNumber as String] as? CGWindowID,
                  let pid = d[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let boundsDict = d[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 40, bounds.height > 40,
                  (d[kCGWindowAlpha as String] as? Double ?? 1) > 0.05 else { return nil }
            return WindowInfo(
                id: id, frame: bounds,
                ownerName: d[kCGWindowOwnerName as String] as? String ?? "",
                title: d[kCGWindowName as String] as? String ?? ""
            )
        }
    }
}
