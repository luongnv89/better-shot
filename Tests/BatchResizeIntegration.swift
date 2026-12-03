import AppKit
import ImageIO
import UniformTypeIdentifiers

@testable import BetterShot

/// Batch resize (#11) through the production renderer: every App Store preset
/// comes out at exactly that size on the chosen background, a broken image is
/// reported without stopping the others, outputs are named by
/// `ScreenshotFileNaming`, and the sources keep every byte.
@main
struct BatchResizeIntegration {
    @MainActor static func main() throws {
        setbuf(stdout, nil)
        precondition(ProcessInfo.processInfo.environment["BETTERSHOT_TESTING"] == "1",
                     "Run through Tests/run-exports.sh")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let landscape = directory.appendingPathComponent("landscape.png")
        let portrait = directory.appendingPathComponent("portrait.jpg")
        let broken = directory.appendingPathComponent("broken.png")
        try write(makeImage(width: 1920, height: 1080), to: landscape, type: .png)
        try write(makeImage(width: 900, height: 1600), to: portrait, type: .jpeg)
        try Data("not an image".utf8).write(to: broken)
        let sources = [landscape, broken, portrait]
        let originals = try sources.map { try Data(contentsOf: $0) }

        try checkPresets(sources: sources, root: directory)
        try checkBackgroundsAndScaling(landscape, root: directory)
        try checkOutputBesideSources(sources)
        for (source, original) in zip(sources, originals) {
            let current = try Data(contentsOf: source)
            precondition(current == original, "\(source.lastPathComponent) must never be modified")
        }
        print("PASS batch resize: 8 App Store presets, backgrounds, Fit/Fill, failure isolation, untouched sources")
    }

    /// Red on the left half, blue on the right, so Fill's crop is visible.
    static func makeImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }

    static func write(_ image: CGImage, to url: URL, type: UTType) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func load(_ url: URL) -> CGImage {
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
        precondition(CGImageSourceGetType(source) as String? == UTType.png.identifier, "outputs are PNG")
        return CGImageSourceCreateImageAtIndex(source, 0, nil)!
    }

    /// RGBA at a top-left pixel coordinate, in sRGB 0...255.
    static func pixel(_ image: CGImage, x column: Int, y row: Int) -> [Int] {
        let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -column, y: row - image.height + 1, width: image.width, height: image.height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<4).map { Int(bytes[$0]) }
    }

    static func matches(_ actual: [Int], _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> Bool {
        let expected = [red, green, blue].map { Int(($0 * 255).rounded()) }
        return zip(actual.prefix(3), expected).allSatisfy { abs($0 - $1) <= 6 } && actual[3] == 255
    }

    /// The screenshot's red half. Its pixels are color-matched on export, so
    /// only the hue is pinned; the background fills are checked exactly.
    static func isScreenshotRed(_ actual: [Int]) -> Bool {
        actual[0] > 160 && actual[1] < 100 && actual[2] < 120 && actual[3] == 255
    }

    static func checkPresets(sources: [URL], root: URL) throws {
        let output = root.appendingPathComponent("presets", isDirectory: true)
        let background = BatchResizeEngine.settings(background: .solid(.green))
        for preset in AnnotationCanvasSizePreset.allCases {
            var progress = 0
            let report = BatchResizeEngine.run(sources: sources, target: preset.size, background: background,
                                               outputDirectory: output, progress: { completed, total, _ in
                precondition(total == 3)
                progress = completed
            })
            precondition(progress == 3, "every image reports progress")
            precondition(report.results.map(\.source) == sources)
            precondition(report.failures.map(\.source) == [sources[1]] && report.results[1].failureMessage != nil,
                         "the broken image is reported and the others still resize")
            let suffix = "-\(preset.width)x\(preset.height).png"
            precondition(report.written.map(\.lastPathComponent) == ["landscape\(suffix)", "portrait\(suffix)"],
                         "names come from ScreenshotFileNaming, got \(report.written)")
            for url in report.written {
                let image = load(url)
                precondition(image.width == preset.width && image.height == preset.height,
                             "\(preset) wrote \(image.width) × \(image.height)")
                // Fit leaves background at the corner for every preset and both sources.
                let corner = pixel(image, x: 2, y: 2)
                precondition(matches(corner, 0.23, 0.61, 0.36),
                             "\(preset) corner must be the green background, got \(corner)")
            }
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: output.path)
        precondition(files.count == 16, "two copies per preset, nothing for the broken image: \(files.sorted())")
    }

    static func checkBackgroundsAndScaling(_ source: URL, root: URL) throws {
        let output = root.appendingPathComponent("looks", isDirectory: true)
        let target = AnnotationCanvasSizePreset.iPhone1242x2688.size
        func render(_ settings: AnnotationBackgroundSettings, _ target: AnnotationCanvasSize) -> CGImage {
            let report = BatchResizeEngine.run(sources: [source], target: target, background: settings,
                                               outputDirectory: output)
            precondition(report.failures.isEmpty, "\(report.failures)")
            return load(report.written[0])
        }

        let transparent = render(BatchResizeEngine.settings(background: .none), target)
        precondition(pixel(transparent, x: 2, y: 2)[3] == 0, "no background leaves the letterbox transparent")
        let fitted = render(BatchResizeEngine.settings(background: .solid(.black)), target)
        // The 1920 × 1080 screenshot fills the width with no padding: red at the left edge mid-height.
        let edge = pixel(fitted, x: 2, y: 1344)
        precondition(isScreenshotRed(edge), "Fit uses the full width without padding, got \(edge)")
        precondition(matches(pixel(fitted, x: 621, y: 2), 0.02, 0.02, 0.024), "Fit shows the chosen background")

        var fill = target
        fill.scaling = .fill
        let filled = render(BatchResizeEngine.settings(background: .solid(.black)), fill)
        precondition(filled.width == 1242 && filled.height == 2688)
        let covered = pixel(filled, x: 2, y: 2)
        precondition(isScreenshotRed(covered), "Fill covers the canvas with the screenshot, got \(covered)")

        let gradient = AnnotationBackgroundGradient.presets[0]
        let graded = render(BatchResizeEngine.settings(background: .gradient(gradient)), target)
        precondition(pixel(graded, x: 2, y: 2)[3] == 255, "a gradient background is opaque")
    }

    /// Writing into the sources' own folder adds copies and replaces nothing.
    static func checkOutputBesideSources(_ sources: [URL]) throws {
        let folder = sources[0].deletingLastPathComponent()
        let target = AnnotationCanvasSize(width: 640, height: 640)
        let settings = BatchResizeEngine.settings(background: .solid(.white))
        func run() -> BatchResizeEngine.Report {
            BatchResizeEngine.run(sources: sources, target: target, background: settings, outputDirectory: folder)
        }
        let first = run()
        let second = run()
        precondition(first.written.map(\.lastPathComponent) == ["landscape-640x640.png", "portrait-640x640.png"])
        precondition(second.written.map(\.lastPathComponent) == ["landscape-640x640-1.png", "portrait-640x640-1.png"],
                     "a second run never overwrites the first, got \(second.written)")
        precondition(Set(first.written + second.written).isDisjoint(with: sources))
    }
}
