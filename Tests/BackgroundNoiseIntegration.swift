import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@testable import BetterShot

/// Background noise (#5) through the production renderer, the settled scene
/// preview, the live canvas fill, the project sidecar, and the editor model:
/// zero draws nothing, grain lands only on the background and never on the
/// screenshot, both previews carry the export's grain at their own scale,
/// the amount survives saving while legacy backgrounds keep their keys, and
/// Noise edits undo in order with other steps, one step per slider drag.
@main
struct BackgroundNoiseIntegration {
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
        let output = directory.appendingPathComponent("noise.png")

        try checkExport(source: source, output: output)
        let agreement = try checkPreviewsMatchExport(image, source: source, output: output)
        try checkPersistence()
        try checkUndo(source: source)
        try snapshotControls()
        print("PASS background noise: zero is off, grain stays off the screenshot, previews agree with the "
              + "export (\(agreement)), sidecar round-trip, legacy keys, ordered undo")
    }

    /// A 640 × 400 screenshot, red on the left half and green on the right.
    static func makeScreenshot() -> CGImage {
        let context = CGContext(
            data: nil, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 400))
        context.setFillColor(CGColor(red: 0.1, green: 0.8, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 320, y: 0, width: 320, height: 400))
        return context.makeImage()!
    }

    /// A mid-grey canvas, so both the light and the dark specks show.
    static func baseSettings(noise: CGFloat = 0) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(AnnotationBackgroundColor("grey", title: "Grey", red: 0.5, green: 0.5, blue: 0.5))
        settings.shadow = 0
        settings.cornerRadius = 0
        settings.padding = 0.3
        settings.noise = noise
        return settings
    }

    static func export(_ settings: AnnotationBackgroundSettings, source: URL, output: URL) throws -> Pixels {
        try AnnotationRenderer.render(sourceURL: source, shapes: [], backgroundSettings: settings,
                                      destinationURL: output, contentType: .png)
        let exported = CGImageSourceCreateWithURL(output as CFURL, nil)!
        return Pixels(CGImageSourceCreateImageAtIndex(exported, 0, nil)!)
    }

    /// The canvas behind the card, as a share of the canvas.
    static func normalizedCard(_ settings: AnnotationBackgroundSettings, contentSize: CGSize) -> CGRect {
        let layout = AnnotationBackgroundLayout.make(contentSize: contentSize, settings: settings)
        let card = layout.imageRect
        return CGRect(x: card.minX / layout.canvasSize.width, y: card.minY / layout.canvasSize.height,
                      width: card.width / layout.canvasSize.width, height: card.height / layout.canvasSize.height)
    }

    // MARK: - Export

    static func checkExport(source: URL, output: URL) throws {
        let contentSize = CGSize(width: 640, height: 400)
        let card = normalizedCard(baseSettings(), contentSize: contentSize)
        let plain = try export(baseSettings(), source: source, output: output)
        let plainBackground = plain.samples(outside: card, margin: 2)
        precondition(standardDeviation(plainBackground) < 0.0001,
                     "zero noise must leave the fill flat, got \(standardDeviation(plainBackground))")

        let grained = try export(baseSettings(noise: 0.7), source: source, output: output)
        precondition(grained.width == plain.width && grained.height == plain.height, "noise never resizes the canvas")
        let deviation = standardDeviation(grained.samples(outside: card, margin: 2))
        precondition(deviation > 0.02, "70% noise must show grain on the background, got \(deviation)")
        precondition(abs(mean(grained.samples(outside: card, margin: 2)) - mean(plainBackground)) < 0.01,
                     "grain must not shift the background's tone")
        precondition(grained.samples(inside: card) == plain.samples(inside: card),
                     "grain must never touch the screenshot's pixels")

        var none = baseSettings(noise: 0.7)
        none.style = .none
        var noneWithoutNoise = none
        noneWithoutNoise.noise = 0
        let noneGrained = try export(none, source: source, output: output)
        let nonePlain = try export(noneWithoutNoise, source: source, output: output)
        precondition(noneGrained.luma == nonePlain.luma, "without a background there is no grain")
    }

    // MARK: - Previews

    /// The settled preview (export path at half size) and the live canvas
    /// fill (SwiftUI at half size) against the export scaled to the same size:
    /// the same grain, cell for cell.
    @MainActor static func checkPreviewsMatchExport(_ image: CGImage, source: URL, output: URL) throws -> String {
        let contentSize = CGSize(width: image.width, height: image.height)
        let settings = baseSettings(noise: 0.8)
        let card = normalizedCard(settings, contentSize: contentSize)
        let exported = try export(settings, source: source, output: output)
        let settled = Pixels(try AnnotationScenePreviewRenderer.render(
            source: image, shapes: [], settings: settings,
            contentPixelWidth: 320, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))

        let layout = AnnotationBackgroundLayout.make(contentSize: contentSize, settings: settings)
        let liveView = AnnotationBackgroundStageFill(style: settings.style, noise: settings.noise)
            .frame(width: layout.canvasSize.width / 2, height: layout.canvasSize.height / 2)
        let renderer = ImageRenderer(content: liveView)
        renderer.scale = 1
        guard let liveImage = renderer.cgImage else { preconditionFailure("the live fill failed to render") }
        let live = Pixels(liveImage)

        var report: [String] = []
        for (name, preview) in [("settled", settled), ("live", live)] {
            let reference = exported.resized(width: preview.width, height: preview.height)
            let previewSamples = preview.samples(outside: card, margin: 2)
            let exportSamples = reference.samples(outside: card, margin: 2)
            let correlation = self.correlation(previewSamples, exportSamples)
            let absoluteDifferences: [Double] = zip(previewSamples, exportSamples).map { abs($0 - $1) }
            let totalDifference: Double = absoluteDifferences.reduce(0, +)
            let difference: Double = totalDifference / Double(previewSamples.count)
            let ratio = standardDeviation(previewSamples) / standardDeviation(exportSamples)
            precondition(correlation > 0.8 && difference < 0.03 && ratio > 0.75 && ratio < 1.33,
                         "\(name) preview grain must match the export: correlation \(correlation), "
                         + "difference \(difference), strength ratio \(ratio)")
            report.append("\(name) r=\(String(format: "%.2f", correlation))")
        }

        let shifted = AnnotationBackgroundStageFill(style: settings.style, noise: settings.noise)
            .frame(width: layout.canvasSize.width / 2 + 40, height: layout.canvasSize.height / 2)
        let shiftedRenderer = ImageRenderer(content: shifted)
        shiftedRenderer.scale = 1
        let other = Pixels(shiftedRenderer.cgImage!).resized(width: live.width, height: live.height)
        let unrelated = correlation(other.samples(outside: card, margin: 2),
                                    exported.resized(width: live.width, height: live.height)
                                        .samples(outside: card, margin: 2))
        precondition(unrelated < 0.5, "a canvas of other proportions must not pass as the same grain: \(unrelated)")
        return report.joined(separator: ", ")
    }

    // MARK: - Persistence

    static func checkPersistence() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func keys(_ data: Data) throws -> Set<String> {
            Set((try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]).keys)
        }

        let plainData = try encoder.encode(StoredBackground(baseSettings()))
        let plainKeys = try keys(plainData)
        precondition(!plainKeys.contains("noise"), "zero noise must not add a key")
        let legacy = try JSONDecoder().decode(StoredBackground.self, from: plainData)
        precondition(legacy.settings.noise == 0, "a legacy background decodes with no grain")
        let reencoded = try encoder.encode(legacy)
        precondition(reencoded == plainData, "a legacy background re-encodes exactly as before")

        let grained = baseSettings(noise: 0.35)
        let grainedData = try encoder.encode(StoredBackground(grained))
        let grainedKeys = try keys(grainedData)
        precondition(grainedKeys == plainKeys.union(["noise"]), "noise adds exactly one key")
        let decoded = try JSONDecoder().decode(StoredBackground.self, from: grainedData).settings
        precondition(decoded == grained, "the noise amount survives the sidecar")

        let json = String(data: grainedData, encoding: .utf8)!
        for (written, expected) in [("5", 1.0), ("-1", 0.0), ("0.5", 0.5)] as [(String, CGFloat)] {
            let edited = json.replacingOccurrences(of: "\"noise\":0.35", with: "\"noise\":\(written)")
            precondition(edited != json, "the fixture must carry the noise key")
            let value = try JSONDecoder().decode(StoredBackground.self, from: Data(edited.utf8)).settings.noise
            precondition(value == expected, "noise \(written) must load as \(expected), got \(value)")
        }
        var damaged = StoredBackground(grained)
        damaged.noise = .nan
        precondition(damaged.settings.noise == 0, "an unreadable amount is no grain")

        let plainDocument = try encoder.encode(AnnotationDocument(shapes: [], background: baseSettings()))
        let grainedDocument = try encoder.encode(AnnotationDocument(shapes: [], background: grained))
        precondition(plainDocument != grainedDocument, "noise must change the PNG cache key")
    }

    // MARK: - Undo

    @MainActor static func checkUndo(source: URL) throws {
        let model = AnnotationEditorModel()
        defer { model.releaseEditorResources() }
        model.load(url: source)
        model.backgroundSettings = baseSettings()
        model.markSaved()
        precondition(!model.canUndo)

        func edit(_ change: (inout AnnotationBackgroundSettings) -> Void) {
            var settings = model.backgroundSettings
            change(&settings)
            model.updateBackgroundSettings(settings)
        }

        edit { $0.noise = 0.4 }                              // typed value: one step
        edit { $0.padding = 0.2 }                            // other settings are not undo steps
        model.setBackgroundNoiseEditing(true)                // one drag through many values
        for tick in 1...8 { edit { $0.noise = 0.4 + CGFloat(tick) / 20 } }
        model.setBackgroundNoiseEditing(false)
        let dragged = model.backgroundSettings.noise
        edit { $0.imageOffset.x = 0.3 }                      // an offset step after it

        let final = model.backgroundSettings
        model.undo()
        precondition(model.backgroundSettings.imageOffset == .zero && model.backgroundSettings.noise == dragged,
                     "undo the offset first")
        model.undo()
        precondition(model.backgroundSettings.noise == 0.4, "a whole drag undoes in one step")
        model.undo()
        precondition(model.backgroundSettings.noise == 0 && !model.canUndo, "the typed value undoes last")
        precondition(model.backgroundSettings.padding == 0.2, "undoing noise leaves other settings alone")

        for _ in 0..<3 { model.redo() }
        precondition(model.backgroundSettings == final && !model.canRedo, "redo replays every step in order")

        model.undo()
        edit { $0.noise = 0.1 }
        precondition(!model.canRedo, "a new noise value discards the redo branch")
        model.setBackgroundNoiseEditing(true)
        model.setBackgroundNoiseEditing(false)
        model.undo()
        precondition(model.backgroundSettings.noise == dragged, "a drag that changed nothing adds no step")
    }
}

// MARK: - Snapshots

extension BackgroundNoiseIntegration {
    /// The background inspector with the Noise slider under the fill picker,
    /// in both appearances at the narrow and regular sidebar widths, plus the
    /// disabled state without a background. Written to .build/noise-snapshots
    /// for review.
    @MainActor static func snapshotControls() throws {
        let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/noise-snapshots")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var noBackground = baseSettings(noise: 0.35)
        noBackground.style = .none
        for (name, state) in [("noise", baseSettings(noise: 0.35)), ("no-background", noBackground)] {
            for scheme in [ColorScheme.light, .dark] {
                for width: CGFloat in [260, 340] {
                    let view = AnnotationBackgroundInspector(settings: .constant(state), wallpaperStore: .shared,
                                                             onEditorAction: {}, onPickWallpaper: {})
                        .padding(12)
                    let url = output.appendingPathComponent("\(name)-\(scheme)-\(Int(width)).png")
                    try snapshot(view, scheme: scheme, width: width, height: 900, to: url)
                }
            }
        }
    }

    @MainActor static func snapshot<V: View>(
        _ view: V, scheme: ColorScheme, width: CGFloat, height: CGFloat, to url: URL
    ) throws {
        let appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        let hosting = NSHostingView(rootView: view
            .environment(\.colorScheme, scheme)
            .background(EditorChrome.workspace)
            .frame(width: width, height: height, alignment: .top))
        hosting.appearance = appearance
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = hosting
        defer { window.contentView = nil; window.close() }
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            preconditionFailure("The inspector failed to render")
        }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}

// MARK: - Pixels

extension BackgroundNoiseIntegration {
    /// Luma per pixel, rows counted from the top.
    struct Pixels {
        let image: CGImage
        let width: Int
        let height: Int
        let luma: [Double]

        init(_ image: CGImage) {
            self.image = image
            width = image.width
            height = image.height
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            luma = (0..<(width * height)).map { (index: Int) -> Double in
                let offset: Int = index * 4
                let red: Double = Double(bytes[offset])
                let green: Double = Double(bytes[offset + 1])
                let blue: Double = Double(bytes[offset + 2])
                let weighted: Double = 0.2126 * red + 0.7152 * green + 0.0722 * blue
                return weighted / 255.0
            }
        }

        /// The same picture at another size, with high-quality resampling.
        func resized(width newWidth: Int, height newHeight: Int) -> Pixels {
            let context = CGContext(
                data: nil, width: newWidth, height: newHeight, bitsPerComponent: 8, bytesPerRow: newWidth * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
            return Pixels(context.makeImage()!)
        }

        private func cardRect(_ unit: CGRect, margin: CGFloat) -> CGRect {
            CGRect(x: unit.minX * CGFloat(width), y: unit.minY * CGFloat(height),
                   width: unit.width * CGFloat(width), height: unit.height * CGFloat(height))
                .insetBy(dx: -margin, dy: -margin)
        }

        /// Background pixels, skipping the card and `margin` pixels around it
        /// and the outermost ring, where resampling meets the edge.
        func samples(outside unit: CGRect, margin: CGFloat = 0) -> [Double] {
            let card = cardRect(unit, margin: margin)
            var values: [Double] = []
            for row in 1..<(height - 1) {
                for column in 1..<(width - 1)
                where !card.contains(CGPoint(x: CGFloat(column) + 0.5, y: CGFloat(row) + 0.5)) {
                    values.append(luma[row * width + column])
                }
            }
            return values
        }

        /// The screenshot's pixels, two pixels in from the card's edge.
        func samples(inside unit: CGRect) -> [Double] {
            let card = cardRect(unit, margin: -2)
            var values: [Double] = []
            for row in 0..<height {
                for column in 0..<width where card.contains(CGPoint(x: CGFloat(column) + 0.5, y: CGFloat(row) + 0.5)) {
                    values.append(luma[row * width + column])
                }
            }
            return values
        }
    }

    static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }

    static func standardDeviation(_ values: [Double]) -> Double {
        let average = mean(values)
        return (values.reduce(0) { $0 + ($1 - average) * ($1 - average) } / Double(values.count)).squareRoot()
    }

    static func correlation(_ lhs: [Double], _ rhs: [Double]) -> Double {
        precondition(lhs.count == rhs.count, "compare samples of the same region")
        let meanL = mean(lhs), meanR = mean(rhs)
        var covariance = 0.0, varianceL = 0.0, varianceR = 0.0
        for index in lhs.indices {
            covariance += (lhs[index] - meanL) * (rhs[index] - meanR)
            varianceL += (lhs[index] - meanL) * (lhs[index] - meanL)
            varianceR += (rhs[index] - meanR) * (rhs[index] - meanR)
        }
        return covariance / (varianceL * varianceR).squareRoot()
    }
}
