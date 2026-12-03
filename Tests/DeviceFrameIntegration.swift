import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@testable import BetterShot

/// Device frames (#7) through the production exporter, the settled scene
/// preview and the live canvas's own frame views: the screenshot's pixels
/// come out untouched inside the chrome, each part lands on its side, the
/// frame sits on the background with padding and casts the card shadow, both
/// previews draw the frame the export draws, the export cache tells frames
/// apart, and a screenshot with no frame still takes the PNG copy fast path.
@main
struct DeviceFrameIntegration {
    static let frames = AnnotationDeviceFrame.allCases.filter(\.isVisible)
    static let snapshots = URL(fileURLWithPath: ".build/device-frame-snapshots", isDirectory: true)

    @MainActor static func main() throws {
        setbuf(stdout, nil)
        precondition(ProcessInfo.processInfo.environment["BETTERSHOT_TESTING"] == "1",
                     "Run through Tests/run-exports.sh")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try? FileManager.default.removeItem(at: snapshots)
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)

        var agreement: [String] = []
        for size in [CGSize(width: 480, height: 300), CGSize(width: 220, height: 470)] {
            let image = makeScreenshot(size)
            let source = directory.appendingPathComponent("source-\(Int(size.width)).png")
            try write(image, to: source)
            let output = directory.appendingPathComponent("framed.png")
            for kind in frames {
                let exported = try checkExport(kind, image: image, source: source, output: output)
                try checkComposition(kind, image: image, source: source, output: output)
                _ = exported
                let smooth = makeScreenshot(size, smooth: true)
                let smoothSource = directory.appendingPathComponent("smooth-\(Int(size.width)).png")
                try write(smooth, to: smoothSource)
                agreement.append(try checkPreviewsMatchExport(
                    kind, image: smooth, exported: try export(settings(kind), source: smoothSource, output: output)))
            }
            try checkCameraCarriesTheFrame(image: image, source: source, output: output)
        }
        agreement.append(try checkEditorCanvas(directory: directory))
        try checkWholePixelPlacement(directory: directory)
        try checkCacheAndFastPath(directory: directory)
        print("PASS device frames: screenshots stay pixel-exact inside iPhone, MacBook and Terminal chrome, "
              + "parts land on their sides, frames sit on background, padding and shadow, previews match the "
              + "export (\(agreement.joined(separator: ", "))), cache keys differ per frame, "
              + "no frame keeps the fast path")
    }

    // MARK: - Fixtures

    /// A screenshot whose colour changes with every pixel row and column, so
    /// any shift, scale or overdraw changes some value. The smooth variant
    /// keeps previews comparable: downscaling a pixel pattern measures the
    /// resampler, not the frame.
    static func makeScreenshot(_ size: CGSize, smooth: Bool = false) -> CGImage {
        let width = Int(size.width), height = Int(size.height)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let offset = (row * width + column) * 4
                if smooth {
                    bytes[offset] = UInt8(40 + column * 180 / width)
                    bytes[offset + 1] = UInt8(60 + row * 160 / height)
                    bytes[offset + 2] = UInt8(200 - (column + row) * 120 / (width + height))
                } else {
                    bytes[offset] = UInt8((column * 7 + row) % 256)
                    bytes[offset + 1] = UInt8((row * 5 + 40) % 256)
                    bytes[offset + 2] = UInt8((column * 3 + row * 2 + 90) % 256)
                }
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    static func write(_ image: CGImage, to url: URL) throws {
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
    }

    static let background = AnnotationBackgroundColor("teal", title: "Teal", red: 0.1, green: 0.55, blue: 0.6)

    static func settings(_ kind: AnnotationDeviceFrame, shadow: CGFloat = 0.5) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(background)
        settings.padding = 0.25
        settings.shadow = shadow
        settings.deviceFrame = kind
        return settings
    }

    static func export(_ settings: AnnotationBackgroundSettings, source: URL, output: URL) throws -> Pixels {
        try AnnotationRenderer.render(sourceURL: source, shapes: [], backgroundSettings: settings,
                                      destinationURL: output, contentType: .png)
        return Pixels(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(output as CFURL, nil)!, 0, nil)!)
    }

    /// Where the exporter put the frame, top-left origin, in export pixels.
    static func placement(_ settings: AnnotationBackgroundSettings, image: CGImage) -> AnnotationDeviceFrameGeometry {
        let contentSize = CGSize(width: image.width, height: image.height)
        let layout = AnnotationBackgroundLayout.make(contentSize: contentSize, settings: settings)
        let canvas = CGSize(width: ceil(layout.canvasSize.width), height: ceil(layout.canvasSize.height))
        return AnnotationBackgroundRenderer.exportDeviceFrame(settings, layout: layout, contentSize: contentSize,
                                                              canvas: canvas)!.geometry
    }

}

extension DeviceFrameIntegration {
    // MARK: - Export

    static func checkExport(_ kind: AnnotationDeviceFrame, image: CGImage, source: URL, output: URL) throws -> Pixels {
        let settings = settings(kind)
        let exported = try export(settings, source: source, output: output)
        try write(exported.image, to: snapshots.appendingPathComponent("\(kind.rawValue)-\(image.width).png"))
        let geometry = placement(settings, image: image)
        let screen = geometry.screenRect
        let label = "\(kind) \(image.width)x\(image.height)"
        precondition(screen.size == CGSize(width: image.width, height: image.height)
                     && screen.minX == screen.minX.rounded() && screen.minY == screen.minY.rounded(),
                     "\(label): the screenshot keeps its size on whole pixels")

        // Every screenshot pixel away from the rounded corners and the island is untouched.
        let original = Pixels(image)
        let radius = Int(ceil(max(geometry.screenRadii.top, geometry.screenRadii.bottom))) + 1
        let island = kind == .iPhone ? geometry.islandRect.insetBy(dx: -2, dy: -2) : .null
        var compared = 0
        for row in 0..<image.height {
            for column in 0..<image.width {
                let inCorner = (column < radius || column >= image.width - radius)
                    && (row < radius || row >= image.height - radius)
                let point = CGPoint(x: screen.minX + CGFloat(column) + 0.5, y: screen.minY + CGFloat(row) + 0.5)
                guard !inCorner, !island.contains(point) else { continue }
                let exportedPixel = exported.rgba(Int(screen.minX) + column, Int(screen.minY) + row)
                precondition(exportedPixel == original.rgba(column, row),
                             "\(label): screenshot pixel (\(column), \(row)) changed")
                compared += 1
            }
        }
        precondition(compared > image.width * image.height * 3 / 4, "\(label): most of the screenshot was compared")
        checkParts(kind, geometry: geometry, exported: exported, label: label)
        return exported
    }

    /// Each frame's parts sit on their own side of the screenshot.
    static func checkParts(_ kind: AnnotationDeviceFrame, geometry: AnnotationDeviceFrameGeometry,
                           exported: Pixels, label: String) {
        switch kind {
        case .iPhone:
            let middle = exported.rgba(Int(geometry.islandRect.midX), Int(geometry.islandRect.midY))
            precondition(middle.red < 10 && middle.green < 10, "\(label): the island sits on the top of the screen")
            let bezel = exported.rgba(Int(geometry.frameRect.midX),
                                      Int(geometry.frameRect.maxY - 1 - geometry.metrics.bezel / 2))
            precondition(bezel.red < 70 && bezel.blue < 70, "\(label): a dark bezel under the screen, got \(bezel)")
        case .macBook:
            let base = exported.rgba(Int(geometry.baseRect.minX + geometry.baseRect.width * 0.2),
                                     Int(geometry.baseRect.midY))
            precondition(base.red > 140 && base.green > 140, "\(label): a silver base below, got \(base)")
            let lid = exported.rgba(Int(geometry.lidRect.minX + geometry.lidRect.width * 0.2),
                                    Int(geometry.frameRect.minY + geometry.metrics.top / 2))
            precondition(lid.red < 90, "\(label): a dark lid above, got \(lid)")
        case .terminal:
            let close = geometry.trafficLightCenters[0]
            let light = exported.rgba(Int(close.x), Int(close.y))
            precondition(light.red > 200 && light.green < 140, "\(label): the red light at the top left, got \(light)")
            let bar = exported.rgba(Int(geometry.titleBarRect.maxX - 12), Int(geometry.titleBarRect.midY))
            precondition(bar.red > 30 && bar.red < 80 && abs(bar.red - bar.blue) < 8,
                         "\(label): a grey title bar on top, got \(bar)")
        case .none:
            break
        }
    }

    // MARK: - Background, padding, shadow

    static func checkComposition(_ kind: AnnotationDeviceFrame, image: CGImage, source: URL, output: URL) throws {
        let label = "\(kind) \(image.width)x\(image.height)"
        let shaded = settings(kind)
        let exported = try export(shaded, source: source, output: output)
        let geometry = placement(shaded, image: image)
        let padding = CGFloat(min(image.width, image.height)) * shaded.padding
        precondition(abs(CGFloat(exported.width) - ceil(geometry.frameRect.width + padding * 2)) <= 1,
                     "\(label): padding surrounds the frame")
        let corner = exported.rgba(1, 1)
        precondition(abs(corner.red - 26) <= 2 && abs(corner.green - 140) <= 2,
                     "\(label): the background shows around the frame, got \(corner)")

        let flat = try export(settings(kind, shadow: 0), source: source, output: output)
        precondition(flat.width == exported.width && flat.height == exported.height, "\(label): shadow never resizes")
        // The shadow falls outside the silhouette and never inside it.
        let below = Int(geometry.frameRect.maxY) + Int(padding * 0.15)
        let column = Int(geometry.frameRect.midX)
        precondition(exported.luma(column, below) < flat.luma(column, below) - 0.03,
                     "\(label): the frame casts a shadow below it")
        let inside = geometry.frameRect.insetBy(dx: 3, dy: 3)
        for row in stride(from: Int(inside.minY), to: Int(inside.maxY), by: 3) {
            for column in stride(from: Int(inside.minX), to: Int(inside.maxX), by: 3)
            where geometry.outline.contains(CGPoint(x: CGFloat(column) + 0.5, y: CGFloat(row) + 0.5))
                && geometry.outline(outset: -2).contains(CGPoint(x: CGFloat(column) + 0.5, y: CGFloat(row) + 0.5)) {
                precondition(exported.rgba(column, row) == flat.rgba(column, row),
                             "\(label): the shadow must not reach inside the frame at (\(column), \(row))")
            }
        }
    }

    /// A camera tilt projects the chrome with the card instead of leaving it flat.
    static func checkCameraCarriesTheFrame(image: CGImage, source: URL, output: URL) throws {
        for kind in frames {
            var tilted = settings(kind)
            tilted.camera.rotationYDegrees = 18
            let flat = try export(settings(kind), source: source, output: output)
            let projected = try export(tilted, source: source, output: output)
            try write(projected.image,
                      to: snapshots.appendingPathComponent("\(kind.rawValue)-\(image.width)-tilted.png"))
            precondition(projected.width == flat.width && projected.height == flat.height)
            func chrome(_ pixels: Pixels) -> Int {
                var count = 0
                for row in stride(from: 0, to: pixels.height, by: 2) {
                    for column in stride(from: 0, to: pixels.width, by: 2) where pixels.luma(column, row) < 0.12 {
                        count += 1
                    }
                }
                return count
            }
            let flatChrome = chrome(flat), projectedChrome = chrome(projected)
            precondition(projectedChrome > flatChrome / 2 && projectedChrome < flatChrome * 2,
                         "\(kind): the tilted export still carries the chrome (\(projectedChrome) vs \(flatChrome))")
            precondition(projected.luma != flat.luma, "\(kind): the tilt moves the framed card")
        }
    }

}

extension DeviceFrameIntegration {
    // MARK: - Previews

    /// The settled preview (compose at half size) and the live canvas's frame
    /// views (SwiftUI) against the export scaled to their size.
    @MainActor static func checkPreviewsMatchExport(
        _ kind: AnnotationDeviceFrame, image: CGImage, exported: Pixels
    ) throws -> String {
        let settings = settings(kind)
        let contentSize = CGSize(width: image.width, height: image.height)
        let settled = Pixels(try AnnotationScenePreviewRenderer.render(
            source: image, shapes: [], settings: settings,
            contentPixelWidth: contentSize.width / 2, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))

        // The live views at one point per export pixel, in a view as large as the
        // export's whole-pixel bitmap, so the two compare pixel for pixel.
        let layout = AnnotationBackgroundLayout.make(contentSize: contentSize, settings: settings)
        let display = layout.scaled(to: CGRect(origin: .zero, size: layout.canvasSize))
        let geometry = AnnotationScreenshotFrameGeometry.forCanvas(
            imageRect: display.imageFrame, contentSize: contentSize, cardRect: display.cardFrame,
            settings: settings, cornerMultipliers: layout.cornerRadiusMultipliers(for: settings))
        guard let frame = geometry.deviceFrame else { preconditionFailure("\(kind): the canvas gets the frame") }
        let radii = geometry.imageCornerRadii
        let corners = RectangleCornerRadii(topLeading: radii.topLeft, bottomLeading: radii.bottomLeft,
                                           bottomTrailing: radii.bottomRight, topTrailing: radii.topRight)
        let imageFrame = geometry.imageRect
        let view = ZStack(alignment: .topLeading) {
            Color(nsColor: background.nsColor)
            AnnotationDeviceFrameBacking(geometry: frame, settings: settings, castsShadow: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Image(nsImage: NSImage(cgImage: image, size: contentSize))
                .resizable()
                .frame(width: imageFrame.width, height: imageFrame.height)
                .clipShape(UnevenRoundedRectangle(cornerRadii: corners, style: .continuous))
                .position(x: imageFrame.midX, y: imageFrame.midY)
            AnnotationDeviceFrameChrome(geometry: frame, layer: .front)
        }
        .frame(width: display.canvasFrame.width, height: display.canvasFrame.height)
        .frame(width: CGFloat(exported.width), height: CGFloat(exported.height), alignment: .topLeading)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let liveImage = renderer.cgImage else { preconditionFailure("the live frame failed to render") }
        let live = Pixels(liveImage)
        try write(liveImage, to: snapshots.appendingPathComponent("\(kind.rawValue)-\(image.width)-live.png"))
        try write(settled.image, to: snapshots.appendingPathComponent("\(kind.rawValue)-\(image.width)-settled.png"))
        try write(exported.resized(width: live.width, height: live.height).image,
                  to: snapshots.appendingPathComponent("\(kind.rawValue)-\(image.width)-reference.png"))

        var report: [String] = []
        for (name, preview) in [("settled", settled), ("live", live)] {
            let reference = exported.resized(width: preview.width, height: preview.height)
            // Each render snaps the screenshot to its own pixel grid, so allow a one-pixel shift.
            let (difference, correlation) = bestAlignment(preview, reference)
            precondition(difference < 0.03 && correlation > 0.97,
                         "\(kind) \(image.width): the \(name) preview must draw the export's frame, "
                         + "difference \(difference), correlation \(correlation)")
            report.append(String(format: "%@ r=%.3f", name, correlation))
        }
        return "\(kind.rawValue) " + report.joined(separator: " ")
    }

    /// The screenshot lands on whole pixels wherever the card sits: with no
    /// background or padding, stuck to a canvas edge, or pushed by the offset.
    static func checkWholePixelPlacement(directory: URL) throws {
        var variants: [(String, (inout AnnotationBackgroundSettings) -> Void)] = [
            ("no background", { $0.style = .none }),
            ("no padding", { $0.padding = 0 })
        ]
        for alignment in AnnotationBackgroundAlignment.allCases {
            variants.append(("aligned \(alignment.rawValue)", { $0.alignment = alignment; $0.padding = 0.07 }))
        }
        for offset in [CGPoint(x: 1, y: 1), CGPoint(x: -1, y: -1), CGPoint(x: 0.37, y: -0.61)] {
            variants.append(("offset \(offset)", { $0.imageOffset = offset; $0.padding = 0.13 }))
        }
        let sizes = [CGSize(width: 1440, height: 900), CGSize(width: 1920, height: 1080),
                     CGSize(width: 1179, height: 2556), CGSize(width: 333, height: 777)]
        for size in sizes {
            for kind in frames {
                for (name, change) in variants {
                    var settings = settings(kind)
                    change(&settings)
                    let layout = AnnotationBackgroundLayout.make(contentSize: size, settings: settings)
                    let canvas = CGSize(width: ceil(layout.canvasSize.width), height: ceil(layout.canvasSize.height))
                    let geometry = AnnotationBackgroundRenderer.exportDeviceFrame(
                        settings, layout: layout, contentSize: size, canvas: canvas)!.geometry
                    let screen = geometry.screenRect
                    precondition(screen.minX == screen.minX.rounded() && screen.minY == screen.minY.rounded()
                                 && screen.size == size, "\(kind) \(size) \(name): the screenshot sits on whole pixels")
                    let frame = geometry.frameRect
                    precondition(frame.minX >= -1e-6 && frame.minY >= -1e-6 && frame.maxX <= canvas.width + 1e-6
                                 && frame.maxY <= canvas.height + 1e-6, "\(kind) \(size) \(name): the whole frame fits")
                }
            }
        }

        // And the pixels themselves, for a frame with no background and no padding.
        let image = makeScreenshot(CGSize(width: 361, height: 229))
        let source = directory.appendingPathComponent("bare.png")
        try write(image, to: source)
        for kind in frames {
            var bare = AnnotationBackgroundSettings()
            bare.deviceFrame = kind
            let exported = try export(bare, source: source, output: directory.appendingPathComponent("bare-out.png"))
            let screen = placement(bare, image: image).screenRect
            let original = Pixels(image)
            let middle = CGRect(x: image.width / 4, y: image.height / 3,
                                width: image.width / 2, height: image.height / 3)
            for row in Int(middle.minY)..<Int(middle.maxY) {
                for column in Int(middle.minX)..<Int(middle.maxX) {
                    precondition(exported.rgba(Int(screen.minX) + column, Int(screen.minY) + row)
                                 == original.rgba(column, row), "\(kind): a bare frame keeps the pixels exact")
                }
            }
        }
    }

    /// The editor's real canvas, hosted in a window, draws the framed card the
    /// export draws (its frame views, screenshot clip and shadow together).
    @MainActor static func checkEditorCanvas(directory: URL) throws -> String {
        let size = CGSize(width: 480, height: 300)
        let image = makeScreenshot(size, smooth: true)
        let source = directory.appendingPathComponent("canvas.png")
        try write(image, to: source)
        let output = directory.appendingPathComponent("canvas-out.png")
        var report: [String] = []
        for kind in frames {
            let model = AnnotationEditorModel()
            defer { model.releaseEditorResources() }
            model.load(url: source)
            model.backgroundSettings = settings(kind)
            let viewport = CGSize(width: 720, height: 520)
            let canvasView = AnnotationCanvas(model: model, image: NSImage(cgImage: image, size: size),
                                              onEditorInteraction: {})
            let hosting = NSHostingView(rootView: canvasView.frame(width: viewport.width, height: viewport.height))
            hosting.frame = CGRect(origin: .zero, size: viewport)
            let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered,
                                  defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = hosting
            defer { window.contentView = nil; window.close() }
            hosting.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
                preconditionFailure("the editor canvas failed to render")
            }
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            let rendered = Pixels(bitmap.cgImage!)
            let scale = CGFloat(rendered.width) / viewport.width
            let canvas = model.displayCanvasFrame(in: viewport)
            let crop = CGRect(x: canvas.minX * scale, y: canvas.minY * scale,
                              width: canvas.width * scale, height: canvas.height * scale).integral
            let cropped = Pixels(rendered.image.cropping(to: crop)!)
            try write(cropped.image, to: snapshots.appendingPathComponent("\(kind.rawValue)-canvas.png"))
            let reference = try export(settings(kind), source: source, output: output)
                .resized(width: cropped.width, height: cropped.height)
            let (difference, correlation) = bestAlignment(cropped, reference)
            precondition(difference < 0.03 && correlation > 0.95,
                         "\(kind): the editor canvas must draw the export's frame, difference \(difference), "
                         + "correlation \(correlation)")
            report.append(String(format: "%@ canvas r=%.3f", kind.rawValue, correlation))
        }
        return report.joined(separator: " ")
    }

}

extension DeviceFrameIntegration {
    // MARK: - Cache and fast path

    static func checkCacheAndFastPath(directory: URL) throws {
        let image = makeScreenshot(CGSize(width: 300, height: 200))
        let source = directory.appendingPathComponent("cache.png")
        try write(image, to: source)
        let output = directory.appendingPathComponent("cache-out.png")
        var renders: [AnnotationDeviceFrame: Data] = [:]
        for kind in frames + [frames[0]] {
            try AnnotationRenderer.render(sourceURL: source, shapes: [], backgroundSettings: settings(kind),
                                          destinationURL: output, contentType: .png)
            let data = try Data(contentsOf: output)
            if let earlier = renders[kind] {
                precondition(earlier == data, "the same frame renders the same file")
            }
            renders[kind] = data
        }
        precondition(Set(renders.values).count == frames.count, "each frame gets its own cached export")

        // No frame and nothing else: the source PNG is copied as is.
        try AnnotationRenderer.render(sourceURL: source, shapes: [], backgroundSettings: AnnotationBackgroundSettings(),
                                      destinationURL: output, contentType: .png)
        let copied = try Data(contentsOf: output), original = try Data(contentsOf: source)
        precondition(copied == original, "no frame keeps the PNG copy fast path")
        var frameOnly = AnnotationBackgroundSettings()
        frameOnly.deviceFrame = .terminal
        try AnnotationRenderer.render(sourceURL: source, shapes: [], backgroundSettings: frameOnly,
                                      destinationURL: output, contentType: .png)
        let framed = Pixels(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(output as CFURL, nil)!, 0, nil)!)
        let insets = AnnotationDeviceFrameMetrics(kind: .terminal, contentSize: CGSize(width: 300, height: 200))!.insets
        precondition(framed.width == 300 && CGFloat(framed.height) == ceil(200 + insets.top),
                     "a frame alone grows the export by exactly its chrome")
    }

    /// Mean difference and correlation of the two images' interiors at the
    /// best of the nine one-pixel shifts.
    static func bestAlignment(_ preview: Pixels, _ reference: Pixels) -> (difference: Double, correlation: Double) {
        precondition(preview.width == reference.width && preview.height == reference.height)
        let previewLuma = preview.luma, referenceLuma = reference.luma
        var best = (difference: Double.infinity, correlation: -1.0)
        for rowShift in -1...1 {
            for columnShift in -1...1 {
                var lhs: [Double] = [], rhs: [Double] = []
                for row in 1..<(preview.height - 1) {
                    for column in 1..<(preview.width - 1) {
                        lhs.append(previewLuma[row * preview.width + column])
                        rhs.append(referenceLuma[(row + rowShift) * preview.width + column + columnShift])
                    }
                }
                let correlation = self.correlation(lhs, rhs)
                if correlation > best.correlation {
                    best = (zip(lhs, rhs).map { abs($0 - $1) }.reduce(0, +) / Double(lhs.count), correlation)
                }
            }
        }
        return best
    }

    static func correlation(_ lhs: [Double], _ rhs: [Double]) -> Double {
        let count = Double(lhs.count)
        let meanL = lhs.reduce(0, +) / count, meanR = rhs.reduce(0, +) / count
        var covariance = 0.0, varianceL = 0.0, varianceR = 0.0
        for (left, right) in zip(lhs, rhs) {
            covariance += (left - meanL) * (right - meanR)
            varianceL += (left - meanL) * (left - meanL)
            varianceR += (right - meanR) * (right - meanR)
        }
        return covariance / max(1e-12, (varianceL * varianceR).squareRoot())
    }
}

/// RGBA pixels in sRGB, rows counted from the top.
struct Pixels {
    let image: CGImage
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        bytes = Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                          count: width * height * 4))
        self.image = context.makeImage()!
    }

    struct RGBA: Equatable {
        var red: Int, green: Int, blue: Int, alpha: Int
    }

    func rgba(_ column: Int, _ row: Int) -> RGBA {
        let offset = (row * width + column) * 4
        return RGBA(red: Int(bytes[offset]), green: Int(bytes[offset + 1]), blue: Int(bytes[offset + 2]),
                    alpha: Int(bytes[offset + 3]))
    }

    func luma(_ column: Int, _ row: Int) -> Double {
        let pixel = rgba(column, row)
        return (0.2126 * Double(pixel.red) + 0.7152 * Double(pixel.green) + 0.0722 * Double(pixel.blue)) / 255
    }

    var luma: [Double] {
        (0..<(width * height)).map { luma($0 % width, $0 / width) }
    }

    func resized(width: Int, height: Int) -> Pixels {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Pixels(context.makeImage()!)
    }
}
