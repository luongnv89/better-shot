// Benchmark harness for codebase-optimizer runs. Frozen inputs: every fixture is
// generated deterministically here (no randomness), and each scenario runs once
// per process so caches start cold. Usage: Bench <scenario> <output-dir>
import AVFoundation
import AppKit
import CoreImage
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

@testable import BetterShot

@main
@MainActor
struct Bench {
    @MainActor static func main() {
        let app = NSApplication.shared
        Task { @MainActor in
            do {
                try await run()
                exit(0)
            } catch {
                print("FAIL bench: \(error)")
                exit(1)
            }
        }
        app.run()
    }

    @MainActor static func run() async throws {
        setbuf(stdout, nil)
        precondition(ProcessInfo.processInfo.environment["BETTERSHOT_TESTING"] == "1")
        let arguments = CommandLine.arguments
        precondition(arguments.count == 3, "usage: Bench <image|video|timelines|scene3d> <output-dir>")
        let output = URL(fileURLWithPath: arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let seconds: Double
        switch arguments[1] {
        case "image": seconds = try image(output: output)
        case "video": seconds = try await video(output: output)
        case "timelines": seconds = try timelines(output: output)
        case "scene3d": seconds = try scene3D(output: output)
        default: preconditionFailure("unknown scenario \(arguments[1])")
        }
        print("TIME \(arguments[1]) \(seconds)")
    }

    /// A deterministic 3840x2160 screenshot: two halves, stripes, and blocks.
    static func sourceImage(width: Int = 3840, height: Int = 2160) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        for index in 0..<64 {
            context.setFillColor(CGColor(gray: Double(index % 8) / 8, alpha: 1))
            context.fill(CGRect(x: (index * 97) % width, y: (index * 53) % height, width: 120, height: 40))
        }
        return context.makeImage()!
    }

    static func writePNG(_ image: CGImage, to url: URL) {
        let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
    }

    /// Image editor export: progressive blur with the default framing, PNG output.
    static func image(output: URL) throws -> Double {
        let source = output.appendingPathComponent("image-source.png")
        writePNG(sourceImage(), to: source)
        var background = AnnotationBackgroundSettings()
        background.progressiveBlur.isEnabled = true
        let destination = output.appendingPathComponent("image-output.png")
        let start = Date()
        try AnnotationRenderer.render(sourceURL: source, shapes: [],
            backgroundSettings: background, destinationURL: destination, contentType: .png)
        let seconds = Date().timeIntervalSince(start)
        try FileManager.default.removeItem(at: source)
        return seconds
    }

    static func capture(duration: Double) -> PointerCaptureFile {
        let steps = Int(duration * 60)
        return PointerCaptureFile(travel: (0..<steps).map {
            let t = Double($0) / 60
            return PointerTravelSample(time: t, x: 0.5 + 0.4 * sin(t * 0.7), y: 0.5 + 0.4 * cos(t * 0.31))
        }, presses: (0..<Int(duration / 3)).flatMap {
            [PointerPressEvent(time: Double($0) * 3 + 0.5, x: 0.5, y: 0.5, button: 0, phase: .down),
             PointerPressEvent(time: Double($0) * 3 + 0.6, x: 0.5, y: 0.5, button: 0, phase: .up)]
        })
    }

    /// Video editor export: 10 s 1080p60 with zooms, cursor, camera, crop, and masks.
    static func video(output: URL) async throws -> Double {
        let duration = 10.0
        let movie = output.appendingPathComponent("video-source.mov")
        try await makeMovie(at: movie, image: sourceImage(width: 1920, height: 1080), duration: duration)
        let clips = RecordingClipTimeline.full(sourceDuration: duration)
        let pointerCapture = capture(duration: duration)
        let viewport = ViewportTimeline.build(cues: (0..<3).map {
            ZoomCue(start: Double($0) * 3 + 0.5, end: Double($0) * 3 + 2.5, zoom: 2.5)
        }, capture: pointerCapture, clipTimeline: clips)
        let pointer = PointerTimeline.build(capture: pointerCapture, duration: duration, clipTimeline: clips,
            overrideArtwork: PointerArtworkCapture.styledArtwork(.light))
        let masks = (0..<4).map { index in
            var mask = RecordingMaskSegment()
            mask.rect = CGRect(x: Double(index % 2) * 0.5, y: Double(index / 2) * 0.5, width: 0.3, height: 0.3)
            mask.effect = index.isMultiple(of: 2) ? .blur : .pixelate
            mask.amount = 24
            return mask
        }
        var settings = VideoCompressionSettings()
        settings.speed = .fast
        settings.frameRate = .fps60
        settings.resolution = .p1080
        settings.container = .mp4
        let configuration = RecordingStudioExporter.Configuration(
            screenURL: movie, cameraURL: movie, cameraOffset: 0,
            style: RecordingStudioStyle(), viewportTimeline: viewport,
            pointerTimeline: pointer, showsPressEffects: true,
            keystrokeTimeline: nil, keystrokePlacement: .bottomCenter,
            subtitleTimeline: nil, subtitleStyle: SubtitleBarStyle(),
            canvasSize: CGSize(width: 1920, height: 1080), clipTimeline: clips,
            exportSettings: settings, audioReplacementURL: nil,
            crop: CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9), masks: masks)
        let start = Date()
        let rendered = try await RecordingStudioExporter().export(configuration) { _ in }
        let seconds = Date().timeIntervalSince(start)
        let destination = output.appendingPathComponent("video-output.mp4")
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: rendered, to: destination)
        try FileManager.default.removeItem(at: movie)
        // Decoded frame digests and track facts make the golden check independent of container metadata.
        let asset = AVURLAsset(url: destination)
        var lines = ["duration=\(String(format: "%.4f", try await asset.load(.duration).seconds))"]
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for time in [0.5, 2.0, 3.7, 6.1, 9.0] {
            let (frame, _) = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600))
            let data = frame.dataProvider!.data! as Data
            lines.append("frame \(time) \(frame.width)x\(frame.height) \(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())")
        }
        try (lines.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("video-frames.txt"), atomically: true, encoding: .utf8)
        return seconds
    }

    static func fmt(_ value: Double) -> String { String(format: "%.9f", value) }

    /// Zoom and cursor timeline construction for a one-hour recording, then 60 fps sampling.
    /// Only production calls are timed; formatting the golden output happens afterwards.
    static func timelines(output: URL) throws -> Double {
        let duration = 3600.0
        let pointerCapture = capture(duration: duration)
        let clips = RecordingClipTimeline.full(sourceDuration: duration)
        let steps = Int(duration * 60)
        var viewportFrames: [ViewportFrame] = []
        var cursorFrames: [PointerFrame?] = []
        viewportFrames.reserveCapacity(steps)
        cursorFrames.reserveCapacity(steps)
        let start = Date()
        let cues = ZoomCueSynthesizer.cues(from: pointerCapture, duration: duration)
        let viewport = ViewportTimeline.build(cues: cues, capture: pointerCapture, clipTimeline: clips)
        let pointer = PointerTimeline.build(capture: pointerCapture, duration: duration, clipTimeline: clips)
        for step in 0..<steps {
            let time = Double(step) / 60
            viewportFrames.append(viewport.frame(at: time))
            cursorFrames.append(pointer.frame(at: time))
        }
        let seconds = Date().timeIntervalSince(start)
        var lines = ["cues=\(cues.count)"]
        lines.reserveCapacity(steps + 1)
        for step in 0..<steps {
            let frame = viewportFrames[step]
            var line = "\(fmt(frame.magnification)) \(fmt(frame.anchor.x)) \(fmt(frame.anchor.y))"
            if let cursor = cursorFrames[step] {
                line += " \(fmt(cursor.location.x)) \(fmt(cursor.location.y)) \(fmt(cursor.magnification)) \(fmt(cursor.opacity))"
            }
            lines.append(line)
        }
        try (lines.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("timelines.txt"), atomically: true, encoding: .utf8)
        return seconds
    }

    /// 3D auto scenes over many durations, then pose, defocus and projection sampling.
    /// Only production calls are timed; formatting the golden output happens afterwards.
    static func scene3D(output: URL) throws -> Double {
        var scenes: [(duration: Double, shots: Int, samples: [(CGPoint, Recording3DBlur)])] = []
        scenes.reserveCapacity(400)
        let start = Date()
        for index in 1...400 {
            let duration = Double(index) * 0.75
            let cuts = stride(from: 1.3, to: duration, by: 4.1).map { $0 }
            let count = Recording3DTimeline.maximumAutoShots(duration: duration)
            let shots = Recording3DTimeline.autoScene(count: count, duration: duration, clipCuts: cuts)
            let timeline = Recording3DTimeline(shots: shots, duration: duration)
            var samples: [(CGPoint, Recording3DBlur)] = []
            samples.reserveCapacity(200)
            for step in 0..<200 {
                let time = duration * Double(step) / 200
                let pose = timeline.pose(at: time)
                let point = pose.project(CGPoint(x: 0.3, y: 0.7), in: CGSize(width: 1920, height: 1080))
                samples.append((point, timeline.defocus(at: time)))
            }
            scenes.append((duration, shots.count, samples))
        }
        let seconds = Date().timeIntervalSince(start)
        var lines: [String] = []
        for scene in scenes {
            lines.append("d=\(fmt(scene.duration)) shots=\(scene.shots)")
            for (point, blur) in scene.samples {
                lines.append("\(fmt(point.x)) \(fmt(point.y)) \(blur)")
            }
        }
        try (lines.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("scene3d.txt"), atomically: true, encoding: .utf8)
        return seconds
    }

    @MainActor static func makeMovie(at url: URL, image: CGImage, duration: Double) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: image.width,
            AVVideoHeightKey: image.height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: image.width,
            kCVPixelBufferHeightKey as String: image.height,
        ])
        writer.add(input)
        precondition(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<Int(duration * 30) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            let pixelBuffer = buffer!
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(pixelBuffer), width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: (frame * 13) % image.width, y: image.height / 3, width: 96, height: 96))
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            precondition(adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        precondition(writer.status == .completed)
    }
}
