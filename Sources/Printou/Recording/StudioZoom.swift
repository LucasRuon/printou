@preconcurrency import AVFoundation
import CoreImage
import Foundation

/// Um trecho de zoom na linha do tempo do vídeo.
struct ZoomSegment: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Double
    var end: Double
    var scale: Double = 2
    /// Segue o cursor; se falso, fica parado em `focus`.
    var followCursor = true
    var focus = CGPoint(x: 0.5, y: 0.5) // normalizado, topo esquerdo

    var duration: Double { end - start }
}

/// Parâmetros do zoom (ajustados a partir do estudo do CleanShot, ver docs/engenharia-reversa.md).
enum StudioTuning {
    static var transition: Double = 0.6 // segundos para entrar/sair do zoom
    static var minSegment: Double = 1.5
    static var maxSegment: Double = 8
    static var mergeGap: Double = 1.2
    static var clickLead: Double = 0.5 // começa antes do clique
    static var clickTail: Double = 1.8 // fica depois do clique
    static var normalZoom: Double = 2
    static var typingZoom: Double = 1.6
    /// Mola criticamente amortecida para seguir o cursor (quanto maior, mais rápido).
    static var followStiffness: Double = 7
}

/// Gera os trechos de zoom a partir dos cliques e da digitação gravados.
enum SmartZoomAnalyzer {
    static func segments(for events: StudioEvents, duration: Double) -> [ZoomSegment] {
        var windows: [(start: Double, end: Double, scale: Double, points: [CGPoint])] = []
        for c in events.clicks where !c.right {
            windows.append((c.t - StudioTuning.clickLead, c.t + StudioTuning.clickTail, StudioTuning.normalZoom, [CGPoint(x: c.x, y: c.y)]))
        }
        // Digitação: rajadas de teclas com menos de 1 s entre elas.
        var burst: [Double] = []
        func flush() {
            guard burst.count >= 3, let first = burst.first, let last = burst.last else { burst = []; return }
            let p = events.position(at: first) ?? CGPoint(x: 0.5, y: 0.5)
            windows.append((first - 0.3, last + 1.0, StudioTuning.typingZoom, [p]))
            burst = []
        }
        for k in events.keys {
            if let last = burst.last, k.t - last > 1 { flush() }
            burst.append(k.t)
        }
        flush()

        windows.sort { $0.start < $1.start }
        var merged: [(start: Double, end: Double, scale: Double, points: [CGPoint])] = []
        for w in windows {
            if var last = merged.last, w.start - last.end < StudioTuning.mergeGap,
               w.end - last.start <= StudioTuning.maxSegment {
                last.end = max(last.end, w.end)
                last.scale = max(last.scale, w.scale)
                last.points += w.points
                merged[merged.count - 1] = last
            } else {
                merged.append(w)
            }
        }
        return merged.compactMap { w in
            var start = max(0, w.start), end = min(duration, w.end)
            if end - start < StudioTuning.minSegment {
                let mid = (start + end) / 2
                start = max(0, mid - StudioTuning.minSegment / 2)
                end = min(duration, start + StudioTuning.minSegment)
            }
            guard end - start >= 0.5 else { return nil }
            let cx = w.points.map(\.x).reduce(0, +) / Double(w.points.count)
            let cy = w.points.map(\.y).reduce(0, +) / Double(w.points.count)
            return ZoomSegment(start: start, end: end, scale: w.scale, followCursor: true, focus: CGPoint(x: cx, y: cy))
        }
    }
}

/// Caminho da "câmera" (zoom e centro) calculado quadro a quadro.
struct CameraPath: Sendable {
    struct Frame: Sendable { var zoom: Double; var center: CGPoint }
    let fps: Double
    let frames: [Frame]

    init(segments: [ZoomSegment], events: StudioEvents?, duration: Double, fps: Double = 60) {
        self.fps = fps
        let count = max(1, Int(duration * fps) + 1)
        var result: [Frame] = []
        result.reserveCapacity(count)
        var center = CGPoint(x: 0.5, y: 0.5)
        var velocity = CGPoint.zero
        let dt = 1 / fps
        let k = StudioTuning.followStiffness
        for i in 0..<count {
            let t = Double(i) * dt
            // Nível de zoom com entrada e saída suaves.
            var zoom = 1.0
            var target = CGPoint(x: 0.5, y: 0.5)
            for s in segments where t >= s.start - StudioTuning.transition && t <= s.end + StudioTuning.transition {
                let rampIn = smoothstep((t - (s.start - StudioTuning.transition)) / StudioTuning.transition)
                let rampOut = 1 - smoothstep((t - s.end) / StudioTuning.transition)
                let w = min(rampIn, rampOut)
                let z = 1 + (s.scale - 1) * w
                if z > zoom {
                    zoom = z
                    target = s.followCursor ? (events?.position(at: t) ?? s.focus) : s.focus
                }
            }
            // Mola criticamente amortecida: segue sem tremer.
            let ax = k * k * (target.x - center.x) - 2 * k * velocity.x
            let ay = k * k * (target.y - center.y) - 2 * k * velocity.y
            velocity.x += ax * dt
            velocity.y += ay * dt
            center.x += velocity.x * dt
            center.y += velocity.y * dt
            if zoom <= 1.0001 { center = CGPoint(x: 0.5, y: 0.5); velocity = .zero }
            result.append(Frame(zoom: zoom, center: center))
        }
        frames = result
    }

    func frame(at t: Double) -> Frame {
        let i = min(frames.count - 1, max(0, Int((t * fps).rounded())))
        return frames[i]
    }

    /// Retângulo visível (normalizado, topo esquerdo), mantido dentro do quadro.
    func visibleRect(at t: Double) -> CGRect {
        let f = frame(at: t)
        let w = 1 / f.zoom, h = 1 / f.zoom
        let x = min(max(f.center.x - w / 2, 0), 1 - w)
        let y = min(max(f.center.y - h / 2, 0), 1 - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

private func smoothstep(_ x: Double) -> Double {
    let t = min(1, max(0, x))
    return t * t * (3 - 2 * t)
}

// MARK: - Renderização (pré-visualização e exportação)

final class StudioInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let path: CameraPath
    let trackID: CMPersistentTrackID

    init(timeRange: CMTimeRange, trackID: CMPersistentTrackID, path: CameraPath) {
        self.timeRange = timeRange
        self.trackID = trackID
        self.path = path
        requiredSourceTrackIDs = [NSNumber(value: trackID)]
    }
}

final class StudioCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let queue = DispatchQueue(label: "printou.studio.compositor")

    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }

    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async {
            guard let instruction = request.videoCompositionInstruction as? StudioInstruction,
                  let source = request.sourceFrame(byTrackID: instruction.trackID),
                  let output = request.renderContext.newPixelBuffer() else {
                request.finish(with: NSError(domain: "Printou", code: 20))
                return
            }
            let t = request.compositionTime.seconds
            let rect = instruction.path.visibleRect(at: t)
            let w = CGFloat(CVPixelBufferGetWidth(source)), h = CGFloat(CVPixelBufferGetHeight(source))
            var image = CIImage(cvPixelBuffer: source)
            if rect.width < 0.999 {
                // CIImage tem origem embaixo à esquerda: converte o Y.
                let crop = CGRect(x: rect.minX * w, y: (1 - rect.maxY) * h, width: rect.width * w, height: rect.height * h)
                image = image.cropped(to: crop)
                    .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
                    .transformed(by: CGAffineTransform(scaleX: w / crop.width, y: h / crop.height))
            }
            self.context.render(image, to: output)
            request.finish(withComposedVideoFrame: output)
        }
    }

    func cancelAllPendingVideoCompositionRequests() {}
}

enum StudioRender {
    /// Composição de vídeo com o zoom aplicado (serve para tocar e para exportar).
    static func videoComposition(for asset: AVAsset, segments: [ZoomSegment], events: StudioEvents?) async throws -> AVVideoComposition? {
        guard !segments.isEmpty, let track = try await asset.loadTracks(withMediaType: .video).first else { return nil }
        let duration = try await asset.load(.duration)
        let size = try await track.load(.naturalSize)
        let fps = Double(try await track.load(.nominalFrameRate))
        let path = CameraPath(segments: segments, events: events, duration: duration.seconds, fps: max(30, fps))
        let instruction = StudioInstruction(timeRange: CMTimeRange(start: .zero, duration: duration), trackID: track.trackID, path: path)
        var config = AVVideoComposition.Configuration()
        config.customVideoCompositorClass = StudioCompositor.self
        config.instructions = [instruction]
        config.renderSize = size
        config.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(30, fps.rounded())))
        return AVVideoComposition(configuration: config)
    }
}

extension StudioEvents {
    /// Desloca os tempos (para quando o vídeo é cortado e passa a começar em `offset`).
    func shifted(by offset: Double) -> StudioEvents {
        var e = self
        e.moves = moves.map { .init(t: $0.t - offset, x: $0.x, y: $0.y) }
        e.clicks = clicks.map { .init(t: $0.t - offset, x: $0.x, y: $0.y, right: $0.right) }
        e.keys = keys.map { .init(t: $0.t - offset) }
        return e
    }
}

extension Array where Element == ZoomSegment {
    func shifted(by offset: Double) -> [ZoomSegment] {
        map { var s = $0; s.start -= offset; s.end -= offset; return s }
    }
}
