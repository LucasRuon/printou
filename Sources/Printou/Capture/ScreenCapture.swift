import AppKit
import ScreenCaptureKit

struct ScreenSnapshot {
    let screen: NSScreen
    let image: CGImage
    /// Pixels per point.
    var scale: CGFloat { CGFloat(image.width) / screen.frame.width }
}

struct WindowInfo {
    let id: CGWindowID
    let frame: CGRect // global Quartz coordinates
    let ownerName: String
    let title: String
    let isPanel: Bool

    static func frontmost(in windows: [WindowInfo], at point: CGPoint) -> WindowInfo? {
        windows.first { $0.frame.contains(point) }
    }

    func visibleRect(on screen: CGRect) -> CGRect {
        frame.intersection(screen).offsetBy(dx: -screen.minX, dy: -screen.minY)
    }
}

/// Reuse this snapshot for areas and windows. Draw the pointer only on full-screen confirmation.
struct CaptureCursor {
    let position: CGPoint // global Quartz coordinates
    let hotSpot: CGPoint
    let size: CGSize
    let image: CGImage

    @MainActor
    static func current() -> CaptureCursor? {
        let point = NSEvent.mouseLocation
        let cursor = NSCursor.currentSystem ?? .arrow
        guard let image = cursor.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return CaptureCursor(position: CGPoint(x: point.x, y: NSScreen.primaryHeight - point.y),
                             hotSpot: cursor.hotSpot, size: cursor.image.size, image: image)
    }
}

enum CaptureError: LocalizedError {
    case displayNotFound, windowNotFound, cropFailed, controlsUnavailable, simulated

    var errorDescription: String? {
        switch self {
        case .displayNotFound: String(localized: "Couldn’t find the display to capture.")
        case .windowNotFound: String(localized: "The window is no longer available.")
        case .cropFailed: String(localized: "Couldn’t crop the image.")
        case .controlsUnavailable: String(localized: "Couldn’t hide the scrolling controls.")
        case .simulated: String(localized: "Simulated display capture failure.")
        }
    }
}

enum ScreenCapture {
    /// Exceptions to recording exclusions, e.g. the desktop icon cover.
    nonisolated(unsafe) static var includedWindowIDs: Set<CGWindowID> = []

    static func content() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    static func display(for screen: NSScreen, in content: SCShareableContent) -> SCDisplay? {
        content.displays.first { $0.displayID == screen.displayID }
    }

    /// Wait until all scrolling controls can be excluded before stitching another frame.
    static func exclusions<Window>(in windows: [Window], controls: Set<CGWindowID>,
                                   id: KeyPath<Window, CGWindowID>) -> [Window]? {
        if controls.isEmpty { return [] }
        let excluded = windows.filter { controls.contains($0[keyPath: id]) }
        return excluded.count == controls.count ? excluded : nil
    }

    /// Capture a display. The source rect uses points relative to its top-left corner.
    static func snapshot(screen: NSScreen, content: SCShareableContent, sourceRect: CGRect? = nil,
                         showsCursor: Bool = false, excluding: Set<CGWindowID> = []) async throws -> CGImage {
        guard let display = display(for: screen, in: content) else { throw CaptureError.displayNotFound }
        guard let excluded = exclusions(in: content.windows, controls: excluding, id: \.windowID) else {
            throw CaptureError.controlsUnavailable
        }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)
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

    /// UI tests can simulate a ScreenCaptureKit failure on the next selector snapshot.
    nonisolated(unsafe) static var failNextPreparation = false

    /// Take one snapshot per display concurrently, preserving the order of `screens`.
    static func snapshotAll(screens: [NSScreen], content: SCShareableContent) async throws -> [ScreenSnapshot] {
        if failNextPreparation {
            failNextPreparation = false
            throw CaptureError.simulated
        }
        nonisolated(unsafe) let list = screens // the snapshot only needs the display number
        let images = try await concurrently(list.indices) { i in try await snapshot(screen: list[i], content: content) }
        return zip(screens, images).map { ScreenSnapshot(screen: $0, image: $1) }
    }

    /// Run the operation concurrently, preserving input order in the results.
    static func concurrently<Items: Collection, Result: Sendable>(
        _ items: Items, _ operation: @escaping @Sendable (Items.Element) async throws -> Result
    ) async throws -> [Result] where Items.Element: Sendable {
        try await withThrowingTaskGroup(of: (Int, Result).self) { group in
            for (i, item) in items.enumerated() {
                group.addTask { (i, try await operation(item)) }
            }
            var results = [Result?](repeating: nil, count: items.count)
            for try await (i, result) in group { results[i] = result }
            return results.compactMap { $0 }
        }
    }

    static func selectionImage(initial: CGImage, frame: CGRect, freeze: Bool, rect: CGRect?,
                               cursor: CaptureCursor?, live: (CGRect?) async throws -> CGImage) async throws -> CGImage {
        guard freeze else { return try await live(rect) }
        let scale = CGFloat(initial.width) / frame.width
        if let rect {
            // A Core Graphics subimage would retain the entire display snapshot.
            guard !rect.isEmpty, let crop = initial.cropping(to: rect.scaled(scale).integral),
                  let space = crop.colorSpace,
                  let ctx = CGContext(data: nil, width: crop.width, height: crop.height,
                                      bitsPerComponent: crop.bitsPerComponent, bytesPerRow: 0,
                                      space: space, bitmapInfo: crop.bitmapInfo.rawValue) else {
                throw CaptureError.cropFailed
            }
            ctx.setBlendMode(.copy)
            ctx.draw(crop, in: CGRect(origin: .zero, size: crop.pixelSize))
            guard let result = ctx.makeImage() else { throw CaptureError.cropFailed }
            return result
        }
        guard let cursor, frame.contains(cursor.position) else { return initial }
        guard let ctx = makeTopLeftContext(width: initial.width, height: initial.height) else { throw CaptureError.cropFailed }
        drawImageTopLeft(initial, in: CGRect(origin: .zero, size: initial.pixelSize), ctx: ctx)
        let origin = cursor.position - frame.origin - cursor.hotSpot
        drawImageTopLeft(cursor.image, in: CGRect(origin: origin, size: cursor.size).scaled(scale), ctx: ctx)
        guard let image = ctx.makeImage() else { throw CaptureError.cropFailed }
        return image
    }

    /// Capture a single window even if obscured, optionally including its shadow.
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

    /// Visible windows in front-to-back Quartz order.
    @MainActor
    static func onScreenWindows(in content: SCShareableContent) -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let applications = Dictionary(uniqueKeysWithValues: content.windows.map {
            ($0.windowID, $0.owningApplication?.bundleIdentifier ?? "")
        })
        let titled = NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
        return windowTargets(list, applications: applications, titled: Set(titled.map { CGWindowID($0.windowNumber) }))
    }

    static func windowTargets(_ list: [[String: Any]], applications: [CGWindowID: String],
                              titled: Set<CGWindowID> = []) -> [WindowInfo] {
        return list.compactMap { d in
            guard let layer = d[kCGWindowLayer as String] as? Int,
                  (0...NSWindow.Level.popUpMenu.rawValue).contains(layer), layer != NSWindow.Level.mainMenu.rawValue,
                  let id = d[kCGWindowNumber as String] as? CGWindowID,
                  let app = applications[id], app != "com.apple.dock", app != "com.apple.WindowManager",
                  !includedWindowIDs.contains(id),
                  let boundsDict = d[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 40, bounds.height > 40,
                  (d[kCGWindowAlpha as String] as? Double ?? 1) > 0.05 else { return nil }
            return WindowInfo(
                id: id, frame: bounds,
                ownerName: d[kCGWindowOwnerName as String] as? String ?? "",
                title: d[kCGWindowName as String] as? String ?? "",
                isPanel: layer > 0 && !titled.contains(id)
            )
        }
    }
}
