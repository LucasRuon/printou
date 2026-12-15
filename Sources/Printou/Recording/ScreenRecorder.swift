import AVFoundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Grava um monitor (ou parte dele) em MP4 usando `SCStream` + `SCRecordingOutput`.
final class ScreenRecorder: NSObject, SCStreamDelegate, SCRecordingOutputDelegate, SCStreamOutput, @unchecked Sendable {
    struct Options {
        var fps = 30
        var showsCursor = true
        var systemAudio = false
        var microphone = false
        var microphoneID: String?
        var maxHeight: CGFloat?
        var scaleTo1x = false
        var mono = false
    }

    let outputURL: URL
    private var stream: SCStream?
    private var recordingOutput: SCRecordingOutput?
    private let sampleQueue = DispatchQueue(label: "printou.recorder.samples")
    private var finishContinuation: CheckedContinuation<Void, Error>?
    private var failure: Error?
    private var display: SCDisplay?
    private var config: SCStreamConfiguration?
    private var ownApps: [SCRunningApplication] = []

    init(outputURL: URL) {
        self.outputURL = outputURL
    }

    /// `rect` em pontos, com origem no topo esquerdo do monitor. `nil` grava o monitor inteiro.
    /// As janelas do Printou ficam fora da gravação, exceto as de `including` (teclas, cliques, câmera).
    func start(display: SCDisplay, rect: CGRect?, content: SCShareableContent, options: Options,
               including: [SCWindow] = []) async throws {
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        self.display = display
        ownApps = own
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: including)
        var scale = options.scaleTo1x ? 1 : CGFloat(filter.pointPixelScale)
        let area = rect ?? CGRect(origin: .zero, size: filter.contentRect.size)
        if let maxH = options.maxHeight, area.height * scale > maxH { scale = maxH / area.height }

        let config = SCStreamConfiguration()
        if rect != nil { config.sourceRect = area }
        // H.264 exige dimensões pares.
        config.width = max(2, Int(area.width * scale) / 2 * 2)
        config.height = max(2, Int(area.height * scale) / 2 * 2)
        config.channelCount = options.mono ? 1 : 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        config.showsCursor = options.showsCursor
        config.queueDepth = 6
        config.capturesAudio = options.systemAudio
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = options.microphone
        if let id = options.microphoneID { config.microphoneCaptureDeviceID = id }
        self.config = config

        let outputConfig = SCRecordingOutputConfiguration()
        outputConfig.outputURL = outputURL
        outputConfig.outputFileType = .mp4
        outputConfig.videoCodecType = .h264

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        // Saídas de amostra vazias evitam avisos de "frame descartado" do ScreenCaptureKit.
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        if options.systemAudio { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue) }
        if options.microphone { try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: sampleQueue) }
        let recording = SCRecordingOutput(configuration: outputConfig, delegate: self)
        try stream.addRecordingOutput(recording)
        self.stream = stream
        recordingOutput = recording
        try await stream.startCapture()
    }

    /// Mostra ou esconde o cursor no vídeo sem parar a gravação.
    func setShowsCursor(_ visible: Bool) async {
        guard let stream, let config, config.showsCursor != visible else { return }
        config.showsCursor = visible
        try? await stream.updateConfiguration(config)
    }

    /// Troca as janelas do Printou que aparecem na gravação (ex.: ligar a câmera no meio).
    func updateIncludedWindows(_ windows: [SCWindow]) async throws {
        guard let stream, let display else { return }
        try await stream.updateContentFilter(SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: windows))
    }

    func stop() async throws {
        guard let stream else { return }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            finishContinuation = c
            Task {
                do {
                    try await stream.stopCapture()
                } catch {
                    self.resume(with: error)
                }
            }
            // Segurança: se o delegate não avisar, encerra depois de alguns segundos.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.resume(with: nil) }
        }
        self.stream = nil
        if let failure { throw failure }
    }

    private func resume(with error: Error?) {
        DispatchQueue.main.async {
            guard let c = self.finishContinuation else { return }
            self.finishContinuation = nil
            if let error { c.resume(throwing: error) } else { c.resume() }
        }
    }

    // MARK: Delegates

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {}

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        failure = error
        resume(with: error)
        DispatchQueue.main.async { RecordingController.shared.streamDidStopUnexpectedly(error) }
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) { resume(with: nil) }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        failure = error
        resume(with: error)
    }
}

enum VideoThumbnail {
    static func make(for url: URL) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 960)
        return try? await generator.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image
    }
}

enum GIFExporter {
    static func export(video: URL, to dest: URL, fps: Double = 12, maxWidth: CGFloat = 960, range: CMTimeRange? = nil,
                       videoComposition: AVVideoComposition? = nil) async throws {
        try await export(asset: AVURLAsset(url: video), to: dest, fps: fps, maxWidth: maxWidth, range: range, videoComposition: videoComposition)
    }

    static func export(asset: AVAsset, to dest: URL, fps: Double = 12, maxWidth: CGFloat = 960, range: CMTimeRange? = nil,
                       videoComposition: AVVideoComposition? = nil) async throws {
        let duration = try await asset.load(.duration)
        let range = range ?? CMTimeRange(start: .zero, duration: duration)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxWidth, height: maxWidth * 4)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
        generator.videoComposition = videoComposition

        let count = max(1, Int(range.duration.seconds * fps))
        guard let out = CGImageDestinationCreateWithURL(dest as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw NSError(domain: "Printou", code: 2, userInfo: [NSLocalizedDescriptionKey: "Não consegui criar o GIF."])
        }
        CGImageDestinationSetProperties(out, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
        for i in 0..<count {
            let t = CMTimeAdd(range.start, CMTime(seconds: Double(i) / fps, preferredTimescale: 600))
            let frame = try await generator.image(at: t).image
            CGImageDestinationAddImage(out, frame, frameProps)
        }
        guard CGImageDestinationFinalize(out) else {
            throw NSError(domain: "Printou", code: 3, userInfo: [NSLocalizedDescriptionKey: "Falha ao finalizar o GIF."])
        }
    }
}
