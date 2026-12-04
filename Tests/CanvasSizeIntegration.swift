import AppKit
import ImageIO
import UniformTypeIdentifiers

@testable import BetterShot

/// Exact pixel canvases (#2) through the production renderer: every App Store
/// preset and custom size exports at exactly that size, Fit and Fill frame the
/// screenshot differently, the settled preview keeps the export's proportions,
/// and saved backgrounds without a size decode and encode as before.
@main
struct CanvasSizeIntegration {
    /// The eight App Store sizes, in order, as the issue lists them.
    static let specifiedSizes = [
        CGSize(width: 1280, height: 800), CGSize(width: 1440, height: 900),
        CGSize(width: 2560, height: 1600), CGSize(width: 2880, height: 1800),
        CGSize(width: 1242, height: 2688), CGSize(width: 2688, height: 1242),
        CGSize(width: 1284, height: 2778), CGSize(width: 2778, height: 1284)
    ]

    @MainActor static func main() throws {
        setbuf(stdout, nil)
        precondition(ProcessInfo.processInfo.environment["BETTERSHOT_TESTING"] == "1",
                     "Run through Tests/run-exports.sh")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = makeScreenshot()
        let source = directory.appendingPathComponent("source.png")
        let destination = CGImageDestinationCreateWithURL(source as CFURL, UTType.png.identifier as CFString, 1, nil)
        CGImageDestinationAddImage(destination!, image, nil)
        precondition(CGImageDestinationFinalize(destination!))
        // One destination for every size: the renderer's single-entry PNG
        // cache must still tell the sizes apart.
        let exporter = Exporter(source: source, output: directory.appendingPathComponent("fixed-size.png"))

        try checkPresetsAndCustomSizes(exporter)
        try checkFitAndFill(exporter)
        try checkPreviewProportions(image)
        try checkLegacyBackgrounds()
        print("PASS exact App Store and custom canvas sizes, Fit/Fill, preview proportions, and legacy backgrounds")
    }

    /// A 1920 × 1080 landscape screenshot, red on the left and blue on the right.
    static func makeScreenshot() -> CGImage {
        let context = CGContext(
            data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1920, height: 1080))
        context.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 960, y: 0, width: 960, height: 1080))
        return context.makeImage()!
    }

    struct Exporter {
        let source: URL
        let output: URL

        func export(_ settings: AnnotationBackgroundSettings) throws -> CGImage {
            try AnnotationRenderer.render(sourceURL: source, shapes: [], backgroundSettings: settings,
                                          destinationURL: output, contentType: .png)
            let exported = CGImageSourceCreateWithURL(output as CFURL, nil)!
            return CGImageSourceCreateImageAtIndex(exported, 0, nil)!
        }
    }

    static func checkPresetsAndCustomSizes(_ exporter: Exporter) throws {
        precondition(AnnotationCanvasSizePreset.allCases.count == specifiedSizes.count)
        // No background and no shapes: the size alone must render, not copy the source PNG.
        var settings = AnnotationBackgroundSettings()
        for (preset, size) in zip(AnnotationCanvasSizePreset.allCases, specifiedSizes) {
            for scaling in AnnotationCanvasScaling.allCases {
                settings.fixedCanvasSize = AnnotationCanvasSize(width: preset.width, height: preset.height,
                                                                scaling: scaling)
                let exported = try exporter.export(settings)
                precondition(CGSize(width: exported.width, height: exported.height) == size,
                             "\(preset) \(scaling) exported \(exported.width) × \(exported.height), expected \(size)")
            }
        }
        let customSizes = [
            (requested: (width: 333, height: 777), expected: CGSize(width: 333, height: 777)),
            (requested: (width: 20_000, height: 0), expected: CGSize(width: 8192, height: 1))
        ]
        for custom in customSizes {
            settings.fixedCanvasSize = AnnotationCanvasSize(width: custom.requested.width,
                                                            height: custom.requested.height)
            let exported = try exporter.export(settings)
            precondition(CGSize(width: exported.width, height: exported.height) == custom.expected,
                         "custom \(custom.requested) exported \(exported.width) × \(exported.height)")
        }
        var framed = AnnotationBackgroundSettings()
        framed.style = .solid(AnnotationBackgroundColor("test", title: "Test", red: 0.15, green: 0.15, blue: 0.15))
        framed.border.isEnabled = true
        framed.fixedCanvasSize = AnnotationCanvasSize(width: 1284, height: 2778)
        let framedImage = try exporter.export(framed)
        precondition(framedImage.width == 1284 && framedImage.height == 2778,
                     "A background and border keep the exact size")
    }

    /// A landscape screenshot on a portrait canvas: Fit leaves the top empty, Fill covers it.
    static func checkFitAndFill(_ exporter: Exporter) throws {
        var settings = AnnotationBackgroundSettings()
        settings.fixedCanvasSize = AnnotationCanvasSize(width: 1242, height: 2688, scaling: .fit)
        let fitted = try exporter.export(settings)
        precondition(alpha(of: fitted, column: 621, row: 20) == 0, "Fit must leave the canvas around the screenshot")
        settings.fixedCanvasSize?.scaling = .fill
        let filled = try exporter.export(settings)
        precondition(alpha(of: filled, column: 621, row: 20) == 255, "Fill must cover the whole canvas")
        // Same aspect as the screenshot, so the card meets every canvas corner.
        settings.fixedCanvasSize = AnnotationCanvasSize(width: 1280, height: 720, scaling: .fill)
        let exact = try exporter.export(settings)
        for (column, row) in [(0, 0), (1279, 0), (0, 719), (1279, 719)] {
            precondition(alpha(of: exact, column: column, row: row) == 255,
                         "Fill must cover the canvas corner (\(column), \(row))")
        }
        // A white border would otherwise ring the canvas edges; Fill shows the screenshot there.
        settings.border.isEnabled = true
        let bordered = try exporter.export(settings)
        for (column, row, isRed) in [(0, 0, true), (0, 719, true), (1279, 0, false), (1279, 719, false)] {
            let pixel = rgba(of: bordered, column: column, row: row)
            let isScreenshot = isRed ? pixel[0] > 150 && pixel[2] < 100 : pixel[2] > 150 && pixel[0] < 100
            precondition(isScreenshot, "Fill must draw no border at (\(column), \(row)), got \(pixel)")
        }
    }

    static func alpha(of image: CGImage, column: Int, row: Int) -> UInt8 {
        rgba(of: image, column: column, row: row)[3]
    }

    /// Red, green, blue, and alpha of one pixel, counting rows from the top.
    static func rgba(of image: CGImage, column: Int, row: Int) -> [UInt8] {
        let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let offset = (row * image.width + column) * 4
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<4).map { bytes[offset + $0] }
    }

    static func checkPreviewProportions(_ image: CGImage) throws {
        var settings = AnnotationBackgroundSettings()
        settings.fixedCanvasSize = AnnotationCanvasSize(width: 1280, height: 800)
        let preview = try AnnotationScenePreviewRenderer.render(
            source: image, shapes: [], settings: settings,
            contentPixelWidth: 400, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        // Fit with the default 8% padding draws the 1920 px screenshot 1152 px wide
        // on the 1280 px canvas, so a 400 px preview of it needs a 1280 × 400 / 1152 px canvas.
        let previewRatio = CGFloat(preview.width) / CGFloat(preview.height)
        precondition(abs(preview.width - 444) <= 1 && abs(previewRatio - 1.6) < 0.01,
                     "The settled preview must shrink the canvas with the screenshot, got \(preview.width)")
    }

    /// A background saved before fixed sizes existed.
    static let legacyJSON = """
    {"alignment":"top","aspectRatio":"sixteenNine","cornerRadius":0.02,"padding":0.1,"shadow":0.4,
     "shadowStyle":"soft","style":{"none":{}}}
    """

    static func decode(_ json: String) throws -> AnnotationBackgroundSettings {
        try decode(Data(json.utf8))
    }

    static func decode(_ data: Data) throws -> AnnotationBackgroundSettings {
        try JSONDecoder().decode(StoredBackground.self, from: data).settings
    }

    static func checkLegacyBackgrounds() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let legacy = try decode(legacyJSON)
        precondition(legacy.fixedCanvasSize == nil && legacy.aspectRatio == .sixteenNine && legacy.alignment == .top,
                     "Legacy backgrounds keep their ratio canvas")
        let reencoded = try encoder.encode(StoredBackground(legacy))
        let object = try JSONSerialization.jsonObject(with: reencoded) as? [String: Any]
        let keys = Set(object?.keys.map { $0 } ?? [])
        precondition(keys == ["alignment", "aspectRatio", "border", "camera", "cornerRadius", "padding",
                              "progressiveBlur", "shadow", "shadowStyle", "style", "watermark"],
                     "A background without a fixed size must encode only the existing keys, got \(keys.sorted())")
        let redecoded = try decode(reencoded)
        precondition(redecoded == legacy, "Legacy backgrounds round-trip unchanged")

        var sized = AnnotationBackgroundSettings()
        sized.fixedCanvasSize = AnnotationCanvasSize(width: 2778, height: 1284, scaling: .fill)
        let sizedJSON = try encoder.encode(StoredBackground(sized))
        let sizedBack = try decode(sizedJSON)
        precondition(sizedBack == sized, "A fixed size and its scaling must round-trip")
        let widthOnly = legacyJSON.replacingOccurrences(of: "\"padding\"", with: "\"canvasWidth\":640,\"padding\"")
        let widthOnlySettings = try decode(widthOnly)
        precondition(widthOnlySettings.fixedCanvasSize == nil, "A size needs both dimensions")
        let outOfRange = legacyJSON.replacingOccurrences(
            of: "\"padding\"",
            with: "\"canvasWidth\":99999,\"canvasHeight\":0,\"canvasScaling\":\"stretch\",\"padding\"")
        let clamped = try decode(outOfRange)
        precondition(clamped.fixedCanvasSize == AnnotationCanvasSize(width: 8192, height: 1),
                     "Stored sizes clamp to 1...8192 and unknown scaling falls back to Fit")
    }
}
