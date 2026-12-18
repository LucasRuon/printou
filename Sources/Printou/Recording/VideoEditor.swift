import AVFoundation
import AVKit
import AppKit
import Combine
import SwiftUI

enum VideoResolution: String, CaseIterable, Identifiable {
    case original, p1080, p720
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: String(localized: "Original")
        case .p1080: "1080p"
        case .p720: "720p"
        }
    }
    var preset: String {
        switch self {
        case .original: AVAssetExportPresetHighestQuality
        case .p1080: AVAssetExportPreset1920x1080
        case .p720: AVAssetExportPreset1280x720
        }
    }
    var gifWidth: CGFloat {
        switch self {
        case .original: 1280
        case .p1080: 960
        case .p720: 640
        }
    }
}

enum VideoExporter {
    /// Join recording segments across pauses without re-encoding.
    static func concatenate(_ urls: [URL], to dest: URL) async throws {
        let composition = AVMutableComposition()
        var cursor = CMTime.zero
        var videoTrack: AVMutableCompositionTrack?
        var audioTracks: [AVMutableCompositionTrack] = []
        for url in urls {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration)
            let range = CMTimeRange(start: .zero, duration: duration)
            if let v = try await asset.loadTracks(withMediaType: .video).first {
                if videoTrack == nil {
                    videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
                    videoTrack?.preferredTransform = try await v.load(.preferredTransform)
                }
                try videoTrack?.insertTimeRange(range, of: v, at: cursor)
            }
            for (i, a) in try await asset.loadTracks(withMediaType: .audio).enumerated() {
                while audioTracks.count <= i {
                    guard let t = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { break }
                    audioTracks.append(t)
                }
                if i < audioTracks.count { try audioTracks[i].insertTimeRange(range, of: a, at: cursor) }
            }
            cursor = CMTimeAdd(cursor, duration)
        }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw NSError(domain: "Printou", code: 12, userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t prepare to join segments.")])
        }
        try? FileManager.default.removeItem(at: dest)
        try await session.export(to: dest, as: .mp4)
    }

    /// Concatenate the selected ranges in original video time.
    static func composition(source: URL, ranges: [CMTimeRange], muted: Bool) async throws -> AVMutableComposition {
        let asset = AVURLAsset(url: source)
        let composition = AVMutableComposition()
        guard let video = try await asset.loadTracks(withMediaType: .video).first,
              let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "Printou", code: 10, userInfo: [NSLocalizedDescriptionKey: String(localized: "The video has no video track.")])
        }
        compVideo.preferredTransform = try await video.load(.preferredTransform)
        let audios = muted ? [] : try await asset.loadTracks(withMediaType: .audio)
        let compAudios = audios.compactMap { _ in composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) }
        var cursor = CMTime.zero
        for range in ranges {
            try compVideo.insertTimeRange(range, of: video, at: cursor)
            for (audio, track) in zip(audios, compAudios) { try track.insertTimeRange(range, of: audio, at: cursor) }
            cursor = CMTimeAdd(cursor, range.duration)
        }
        return composition
    }

    static func seconds(_ ranges: [CMTimeRange]) -> [ClosedRange<Double>] {
        ranges.map { $0.start.seconds...$0.end.seconds }
    }

    /// Export a range to MP4, optionally muting or downscaling it.
    static func export(source: URL, range: CMTimeRange, resolution: VideoResolution, muted: Bool, to dest: URL,
                       zoom: [ZoomSegment] = [], events: StudioEvents? = nil) async throws {
        try await export(source: source, ranges: [range], resolution: resolution, muted: muted, to: dest, zoom: zoom, events: events)
    }

    /// Export joined ranges. Ranges, zoom and events all refer to the original timeline.
    static func export(source: URL, ranges: [CMTimeRange], resolution: VideoResolution, muted: Bool, to dest: URL,
                       zoom: [ZoomSegment] = [], events: StudioEvents? = nil) async throws {
        let composition = try await composition(source: source, ranges: ranges, muted: muted)
        guard let session = AVAssetExportSession(asset: composition, presetName: resolution.preset) else {
            throw NSError(domain: "Printou", code: 11, userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t prepare the export.")])
        }
        if !zoom.isEmpty {
            let kept = seconds(ranges)
            session.videoComposition = try await StudioRender.videoComposition(
                for: composition, segments: zoom.remapped(keeping: kept), events: events?.remapped(keeping: kept))
        }
        try? FileManager.default.removeItem(at: dest)
        try await session.export(to: dest, as: .mp4)
    }
}

@MainActor
final class VideoEditorModel: ObservableObject {
    @Published var resolution: VideoResolution = .original
    @Published var muted = false
    @Published var busy: String?
    @Published var trimText = String(localized: "Entire Video")
    @Published var hasAudio = false
    // Zoom (Studio)
    @Published var segments: [ZoomSegment] = []
    @Published var selectedID: UUID?
    @Published var duration: Double = 1
    @Published var playhead: Double = 0
    @Published var hasEvents = false
    // Cuts (split and remove)
    @Published var timeline = EditTimeline(duration: 1)
    @Published var selectedPieceID: UUID?

    var selectedIndex: Int? { segments.firstIndex { $0.id == selectedID } }
}

@MainActor
final class VideoEditorWindowController: NSWindowController, NSWindowDelegate {
    private static var openControllers: [VideoEditorWindowController] = []

    private let item: CaptureItem
    private let playerView = AVPlayerView()
    private let player: AVPlayer
    private let model = VideoEditorModel()
    private var events: StudioEvents?
    private var timeObserver: Any?
    private var cancellable: AnyCancellable?
    private var compositionTask: Task<Void, Never>?

    static func open(item: CaptureItem) {
        let c = VideoEditorWindowController(item: item)
        openControllers.append(c)
        AppPresence.windowOpened()
        c.showWindow(nil)
        c.window?.makeKeyAndOrderFront(nil)
    }

    private init(item: CaptureItem) {
        self.item = item
        player = AVPlayer(url: item.fileURL)
        let visible = NSScreen.withMouse().visibleFrame
        let size = CGSize(width: min(1100, visible.width * 0.85), height: min(720, visible.height * 0.85))
        let window = NSWindow(contentRect: CGRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                                                  width: size.width, height: size.height),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = item.fileURL.lastPathComponent
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = CGSize(width: 760, height: 460)
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1)
        super.init(window: window)
        window.delegate = self

        playerView.player = player
        playerView.controlsStyle = .floating
        playerView.showsFullScreenToggleButton = false
        let bar = NSHostingView(rootView: VideoEditorBar(
            model: model,
            trim: { [weak self] in self?.trim() },
            gif: { [weak self] in self?.exportGIF() },
            frame: { [weak self] in self?.exportFrame() },
            copy: { [weak self] in self?.copyFile() },
            save: { [weak self] in self?.save() }
        ))
        bar.sizingOptions = [.intrinsicContentSize]
        let zoomBar = NSHostingView(rootView: ZoomTrackPanel(
            model: model,
            auto: { [weak self] in self?.autoZoom() },
            add: { [weak self] in self?.addZoomAtPlayhead() },
            seek: { [weak self] t in self?.player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) },
            split: { [weak self] in self?.splitAtPlayhead() },
            toggleRemoved: { [weak self] in self?.toggleRemovedPiece() },
            restoreCuts: { [weak self] in self?.restoreCuts() }
        ))

        let container = NSView()
        for v in [playerView, bar, zoomBar] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(v)
        }
        NSLayoutConstraint.activate([
            playerView.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 64),
            playerView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            playerView.bottomAnchor.constraint(equalTo: zoomBar.topAnchor),
            zoomBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            zoomBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            zoomBar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            zoomBar.heightAnchor.constraint(equalToConstant: 176),
            bar.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 4),
            bar.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        ])
        window.contentView = container

        events = StudioEvents.load(for: item.fileURL)
        model.hasEvents = events != nil
        Task {
            let asset = AVURLAsset(url: item.fileURL)
            let audio = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
            model.hasAudio = !audio.isEmpty
            model.duration = max(0.1, (try? await asset.load(.duration).seconds) ?? 1)
            model.timeline = EditTimeline(duration: model.duration)
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.timeChanged(t.seconds) }
        }
        // Refresh the preview whenever zooms change.
        cancellable = model.$segments.dropFirst()
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPreview() }
    }

    // MARK: Cuts

    /// Skip removed segments during playback.
    private func timeChanged(_ t: Double) {
        model.playhead = t
        guard player.rate != 0, let target = model.timeline.skipTarget(from: t) else { return }
        if target >= model.duration - 0.02 {
            player.pause()
        } else {
            player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    private func splitAtPlayhead() {
        let t = player.currentTime().seconds
        if model.timeline.split(at: t) == nil {
            HUD.show(String(localized: "Move the playhead inside a segment to split it"), symbol: "info.circle.fill")
        }
    }

    /// Remove or restore the selected segment, falling back to the one under the playhead.
    private func toggleRemovedPiece() {
        let id = model.selectedPieceID ?? model.timeline.piece(at: player.currentTime().seconds)?.id
        guard let id else { return }
        model.timeline.toggleRemoved(id: id)
        model.selectedPieceID = id
        if model.timeline.keptRanges().isEmpty { HUD.show(String(localized: "All segments have been removed"), symbol: "exclamationmark.triangle.fill") }
    }

    private func restoreCuts() {
        model.timeline.reset()
        model.selectedPieceID = nil
    }

    /// Retain the trimmed range minus removed segments.
    private func exportRanges() async -> [CMTimeRange] {
        let trim = await currentRange()
        let window = trim.start.seconds...max(trim.start.seconds, trim.end.seconds)
        return model.timeline.keptRanges(in: window).map {
            CMTimeRange(start: CMTime(seconds: $0.lowerBound, preferredTimescale: 600), end: CMTime(seconds: $0.upperBound, preferredTimescale: 600))
        }
    }

    // MARK: Zoom

    private func autoZoom() {
        guard let events else {
            HUD.show(String(localized: "This video has no recorded clicks"), symbol: "info.circle.fill")
            return
        }
        let segs = SmartZoomAnalyzer.segments(for: events, duration: model.duration)
        model.segments = segs
        HUD.show(segs.isEmpty ? String(localized: "No clicks or typing to zoom in on") : String(format: String(localized: "Created %@ zoom(s)"), String(segs.count)), symbol: "plus.magnifyingglass")
    }

    private func addZoomAtPlayhead() {
        let t = model.playhead
        let start = max(0, t - 0.3), end = min(model.duration, start + 2.5)
        let focus = events?.position(at: t) ?? CGPoint(x: 0.5, y: 0.5)
        let seg = ZoomSegment(start: start, end: end, scale: StudioTuning.normalZoom, followCursor: events != nil, focus: focus)
        model.segments.append(seg)
        model.segments.sort { $0.start < $1.start }
        model.selectedID = seg.id
    }

    private func refreshPreview() {
        compositionTask?.cancel()
        let segments = model.segments, events = self.events, url = item.fileURL
        compositionTask = Task {
            let vc = try? await StudioRender.videoComposition(for: AVURLAsset(url: url), segments: segments, events: events)
            guard !Task.isCancelled else { return }
            player.currentItem?.videoComposition = vc
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Actions

    private func currentRange() async -> CMTimeRange {
        let duration = (try? await AVURLAsset(url: item.fileURL).load(.duration)) ?? .zero
        guard let playerItem = player.currentItem else { return CMTimeRange(start: .zero, duration: duration) }
        let start = playerItem.reversePlaybackEndTime.isValid ? playerItem.reversePlaybackEndTime : .zero
        let end = playerItem.forwardPlaybackEndTime.isValid ? playerItem.forwardPlaybackEndTime : duration
        return CMTimeRange(start: start, end: end)
    }

    private func trim() {
        guard playerView.canBeginTrimming else { return }
        playerView.beginTrimming { [weak self] result in
            guard let self, result == .okButton else { return }
            Task { @MainActor in
                let r = await self.currentRange()
                self.model.trimText = "\(Self.format(r.start)) – \(Self.format(r.end))"
            }
        }
    }

    nonisolated private static func format(_ t: CMTime) -> String {
        let s = max(0, t.seconds.isFinite ? t.seconds : 0)
        return String(format: "%02d:%04.1f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60))
    }

    private func destination(ext: String) -> URL {
        let folder = item.isInUserFolder ? item.fileURL.deletingLastPathComponent() : Settings.shared.saveFolder
        let name = item.fileURL.deletingPathExtension().lastPathComponent + String(localized: " (edited)")
        return Output.uniqueURL(in: folder, name: name, ext: ext)
    }

    private func save() {
        guard model.busy == nil else { return }
        model.busy = String(localized: "Exporting video…")
        Task {
            defer { model.busy = nil }
            do {
                let dest = destination(ext: "mp4")
                let ranges = await exportRanges()
                guard !ranges.isEmpty else {
                    HUD.error(String(localized: "Nothing to export. All segments have been removed."))
                    return
                }
                try await VideoExporter.export(source: item.fileURL, ranges: ranges,
                                               resolution: model.resolution, muted: model.muted, to: dest,
                                               zoom: model.segments, events: events)
                History.add(dest)
                HUD.show(String(format: String(localized: "Video saved: %@"), dest.lastPathComponent))
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch {
                HUD.error(String(format: String(localized: "Export failed: %@"), error.localizedDescription))
            }
        }
    }

    private func exportGIF() {
        guard model.busy == nil else { return }
        model.busy = String(localized: "Creating GIF…")
        Task {
            defer { model.busy = nil }
            do {
                let dest = destination(ext: "gif")
                let ranges = await exportRanges()
                guard !ranges.isEmpty else {
                    HUD.error(String(localized: "Nothing to export. All segments have been removed."))
                    return
                }
                let composition = try await VideoExporter.composition(source: item.fileURL, ranges: ranges, muted: true)
                let kept = VideoExporter.seconds(ranges)
                let vc = try? await StudioRender.videoComposition(for: composition, segments: model.segments.remapped(keeping: kept),
                                                                  events: events?.remapped(keeping: kept))
                try await GIFExporter.export(asset: composition, to: dest, maxWidth: model.resolution.gifWidth, videoComposition: vc)
                History.add(dest)
                HUD.show(String(format: String(localized: "GIF saved: %@"), dest.lastPathComponent))
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch {
                HUD.error(String(format: String(localized: "Couldn’t create GIF: %@"), error.localizedDescription))
            }
        }
    }

    /// Send the current frame to Quick Access as a screenshot.
    private func exportFrame() {
        let time = player.currentTime()
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: item.fileURL))
        generator.videoComposition = player.currentItem?.videoComposition
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        Task {
            do {
                let image = try await generator.image(at: time).image
                CaptureCoordinator.shared.deliver(image, scale: item.scale)
            } catch {
                HUD.error(String(format: String(localized: "Couldn’t save the frame: %@"), error.localizedDescription))
            }
        }
    }

    private func copyFile() {
        Output.copyFileToPasteboard(item.fileURL)
        HUD.show(String(localized: "File copied"))
    }

    func windowWillClose(_ notification: Notification) {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.pause()
        Self.openControllers.removeAll { $0 === self }
        AppPresence.windowClosed()
    }
}

private struct VideoEditorBar: View {
    @ObservedObject var model: VideoEditorModel
    let trim: () -> Void
    let gif: () -> Void
    let frame: () -> Void
    let copy: () -> Void
    let save: () -> Void

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 12) {
                    Button(action: trim) { Label(String(localized: "Trim"), systemImage: "timeline.selection") }
                        .buttonStyle(.plain)
                        .help(String(localized: "Select the range on the timeline"))
                    Text(model.trimText).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                    Divider().frame(height: 18)
                    Picker(String(localized: "Resolution"), selection: $model.resolution) {
                        ForEach(VideoResolution.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 100)
                    if model.hasAudio {
                        Toggle(String(localized: "Mute"), isOn: $model.muted).toggleStyle(.checkbox)
                    }
                }
                .padding(.horizontal, 16).frame(height: 40)
                .glassEffect(.regular, in: .capsule)

                if let busy = model.busy {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(busy).font(.system(size: 12))
                    }
                    .padding(.horizontal, 14).frame(height: 40)
                    .glassEffect(.regular, in: .capsule)
                } else {
                    Button(action: frame) { Image(systemName: "photo") }.glassButton().help(String(localized: "Save current frame as an image"))
                    Button(String(localized: "GIF"), systemImage: "photo.stack", action: gif).glassButton()
                    Button(String(localized: "Copy"), action: copy).glassButton()
                    Button(String(localized: "Save"), action: save).glassButton(prominent: true)
                }
            }
            .controlSize(.large)
        }
        .padding(8)
    }
}

/// Studio zoom track above the timeline.
private struct ZoomTrackPanel: View {
    @ObservedObject var model: VideoEditorModel
    let auto: () -> Void
    let add: () -> Void
    let seek: (Double) -> Void
    let split: () -> Void
    let toggleRemoved: () -> Void
    let restoreCuts: () -> Void

    private var finalDuration: Double { model.timeline.keptRanges().reduce(0) { $0 + $1.upperBound - $1.lowerBound } }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Label(String(localized: "Cuts"), systemImage: "scissors").font(.system(size: 12, weight: .semibold))
                Button(String(localized: "Split"), systemImage: "scissors", action: split)
                    .glassButton().keyboardShortcut("s", modifiers: [])
                    .help(String(localized: "Split the segment at the playhead (S)"))
                let selected = model.timeline.piece(id: model.selectedPieceID) ?? model.timeline.piece(at: model.playhead)
                Button(selected?.removed == true ? String(localized: "Restore Segment") : String(localized: "Remove Segment"),
                       systemImage: selected?.removed == true ? "arrow.uturn.backward" : "trash", action: toggleRemoved)
                    .glassButton().keyboardShortcut(.delete, modifiers: [])
                    .disabled(!model.timeline.hasEdits && model.selectedPieceID == nil)
                    .help(String(localized: "Remove the selected segment or the one under the playhead (⌫)"))
                if model.timeline.hasEdits {
                    Button(String(localized: "Reset Cuts"), systemImage: "arrow.counterclockwise", action: restoreCuts).glassButton()
                }
                Spacer()
                if model.timeline.hasRemoved {
                    Text(String(format: String(localized: "Final video: %02d:%04.1f"), Int(finalDuration) / 60, finalDuration.truncatingRemainder(dividingBy: 60)))
                        .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .controlSize(.small)
            CutTrack(model: model, seek: seek).frame(height: 28)
            HStack(spacing: 8) {
                Label(String(localized: "Zoom"), systemImage: "plus.magnifyingglass").font(.system(size: 12, weight: .semibold))
                Button(String(localized: "Auto Zoom"), systemImage: "wand.and.stars", action: auto)
                    .glassButton().disabled(!model.hasEvents)
                    .help(model.hasEvents ? String(localized: "Zoom in on clicks and typing") : String(localized: "Only available for videos recorded with Printou"))
                Button(String(localized: "Add Here"), systemImage: "plus", action: add).glassButton()
                if !model.segments.isEmpty {
                    Button(String(localized: "Remove All"), systemImage: "trash") { model.segments = []; model.selectedID = nil }.glassButton()
                }
                Spacer()
                if let i = model.selectedIndex {
                    Text(String(localized: "Intensity")).font(.system(size: 11)).foregroundStyle(.secondary)
                    Slider(value: $model.segments[i].scale, in: 1.2...4, step: 0.1).frame(width: 120)
                    Text(String(format: "%.1f×", model.segments[i].scale)).font(.system(size: 11).monospacedDigit()).frame(width: 34)
                    Toggle(String(localized: "Follow cursor"), isOn: $model.segments[i].followCursor)
                        .toggleStyle(.checkbox).disabled(!model.hasEvents)
                    Button(role: .destructive) {
                        model.segments.remove(at: i)
                        model.selectedID = nil
                    } label: { Image(systemName: "trash") }
                    .glassButton()
                }
            }
            .controlSize(.small)
            ZoomTrack(model: model, seek: seek).frame(height: 42)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(nsColor: NSColor(calibratedWhite: 0.1, alpha: 1)))
    }
}

/// Show each segment as a block and mark removed segments with dashed red outlines.
private struct CutTrack: View {
    @ObservedObject var model: VideoEditorModel
    let seek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let pps = geo.size.width / max(0.1, model.duration)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06))
                    .contentShape(Rectangle())
                    .onTapGesture { location in seek(Double(location.x / pps)) }
                ForEach(model.timeline.pieces) { p in
                    let selected = p.id == model.selectedPieceID
                    RoundedRectangle(cornerRadius: 6)
                        .fill(p.removed ? Color.red.opacity(0.18) : Color.green.opacity(0.45))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(
                            selected ? Color.white : (p.removed ? Color.red.opacity(0.7) : Color.white.opacity(0.25)),
                            style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: p.removed ? [4, 3] : [])))
                        .overlay {
                            if p.removed, p.duration * pps > 18 { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.red.opacity(0.8)) }
                        }
                        .frame(width: max(2, CGFloat(p.duration) * pps - 2), height: 26)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            model.selectedPieceID = p.id
                            model.selectedID = nil
                            seek(p.start + Double(location.x / pps))
                        }
                        .offset(x: CGFloat(p.start) * pps + 1)
                }
                Rectangle().fill(.white).frame(width: 2, height: 28)
                    .offset(x: CGFloat(model.playhead) * pps - 1)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct ZoomTrack: View {
    @ObservedObject var model: VideoEditorModel
    let seek: (Double) -> Void
    @State private var dragOrigin: (id: UUID, start: Double, end: Double)?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let pps = w / max(0.1, model.duration) // points per second
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06))
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        model.selectedID = nil
                        seek(Double(location.x / pps))
                    }
                ForEach(model.segments) { seg in
                    let selected = seg.id == model.selectedID
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.accentColor.opacity(selected ? 0.85 : 0.5))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(selected ? 0.9 : 0.25), lineWidth: selected ? 2 : 1))
                        .overlay(Text(String(format: "%.1f×", seg.scale)).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white))
                        .frame(width: max(8, CGFloat(seg.duration) * pps), height: 34)
                        .offset(x: CGFloat(seg.start) * pps)
                        .onTapGesture { model.selectedID = seg.id; model.selectedPieceID = nil }
                        .gesture(dragGesture(seg, pps: pps, edge: nil))
                        .overlay(alignment: .leading) { handle(seg, pps: pps, edge: .leading) }
                        .overlay(alignment: .trailing) { handle(seg, pps: pps, edge: .trailing) }
                }
                Rectangle().fill(.white).frame(width: 2, height: 42)
                    .offset(x: CGFloat(model.playhead) * pps - 1)
                    .allowsHitTesting(false)
            }
        }
    }

    private func handle(_ seg: ZoomSegment, pps: CGFloat, edge: HorizontalEdge) -> some View {
        Rectangle().fill(Color.clear).frame(width: 8, height: 34).contentShape(Rectangle())
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(dragGesture(seg, pps: pps, edge: edge))
            .offset(x: CGFloat(seg.start) * pps)
    }

    private func dragGesture(_ seg: ZoomSegment, pps: CGFloat, edge: HorizontalEdge?) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if dragOrigin?.id != seg.id { dragOrigin = (seg.id, seg.start, seg.end) }
                guard let o = dragOrigin, let i = model.segments.firstIndex(where: { $0.id == seg.id }) else { return }
                model.selectedID = seg.id
                let d = Double(value.translation.width / pps)
                switch edge {
                case .leading?: model.segments[i].start = min(max(0, o.start + d), o.end - 0.5)
                case .trailing?: model.segments[i].end = max(min(model.duration, o.end + d), o.start + 0.5)
                default:
                    let len = o.end - o.start
                    let start = min(max(0, o.start + d), model.duration - len)
                    model.segments[i].start = start
                    model.segments[i].end = start + len
                }
            }
            .onEnded { _ in
                dragOrigin = nil
                model.segments.sort { $0.start < $1.start }
            }
    }
}
