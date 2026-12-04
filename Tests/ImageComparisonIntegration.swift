import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@testable import BetterShot

/// Side-by-side and stacked two-image layouts (#9) through the production
/// exporter, the settled scene preview, the live editor canvas, the History
/// store, the sidecar and the editor model: both orientations place both
/// images pixel-exact on one background with the split and gap asked for,
/// swap trades the slots, both previews match the export, image 2 changes the
/// cache key, device frames and Fill give way to the pair, image 2 is written
/// only at a commit and cleaned up with the edit, the layout and image 2 survive
/// a reopen while old sidecars stay byte for byte, and edits undo in order.
@main
struct ImageComparisonIntegration {
    static let snapshots = URL(fileURLWithPath: ".build/image-comparison-snapshots", isDirectory: true)
    static let teal = AnnotationBackgroundColor("teal", title: "Teal", red: 0.1, green: 0.55, blue: 0.6)
    static let tealPixel = Pixels.RGBA(red: 26, green: 140, blue: 153, alpha: 255)
    static let size = CGSize(width: 240, height: 160)

    @MainActor static func main() throws {
        setbuf(stdout, nil)
        precondition(ProcessInfo.processInfo.environment["BETTERSHOT_TESTING"] == "1",
                     "Run through Tests/run-exports.sh")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try? FileManager.default.removeItem(at: snapshots)
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)

        let fixtures = try Fixtures(directory: directory)
        // First, while History holds only what these checks import.
        try checkPrefillWithoutCandidateInstallsNothing(fixtures)
        try checkPrefillFromRecentCapture(fixtures)
        try checkDropStagesScratchCopy(fixtures)
        try checkExport(fixtures)
        let agreement = try checkPreviewsMatchExport(fixtures)
        try checkCacheKey(fixtures)
        try checkFrameAndFillGiveWay(fixtures)
        try checkCommitAndReopen(fixtures)
        try checkLegacySidecars()
        let effects = try checkCameraBlurAndShadow(fixtures)
        try checkOrientation(fixtures)
        try checkFirstSaveFromOutsideHistory(fixtures)
        try checkUndo(fixtures)
        try snapshotControls()
        try snapshotGalleryPicker(fixtures)
        print("PASS image comparison: both orientations and swap place both images pixel-exact, split and gap, "
              + "previews match the export (\(agreement)), cache key, frames and Fill give way, image 2 written "
              + "only at commit and cleaned up, reopen and legacy sidecars, \(effects), EXIF orientation, "
              + "first save from outside History, ordered undo, pre-fill from recent captures, gallery and drop")
    }

    // MARK: - Fixtures

    struct Fixtures {
        let image: CGImage
        let source: URL
        /// Image 2 at the screenshot's size, and at 1.5x for a 40% split.
        let second: CGImage
        let secondURL: URL
        let largeSecond: CGImage
        let largeSecondURL: URL
        let jpegURL: URL
        let output: URL

        init(directory: URL) throws {
            image = ImageComparisonIntegration.makeImage(size, reversed: false)
            source = directory.appendingPathComponent("source.png")
            try ImageComparisonIntegration.write(image, to: source)
            second = ImageComparisonIntegration.makeImage(size, reversed: true)
            secondURL = directory.appendingPathComponent("second.png")
            try ImageComparisonIntegration.write(second, to: secondURL)
            largeSecond = ImageComparisonIntegration.makeImage(CGSize(width: 360, height: 240), reversed: true)
            largeSecondURL = directory.appendingPathComponent("second-large.png")
            try ImageComparisonIntegration.write(largeSecond, to: largeSecondURL)
            jpegURL = directory.appendingPathComponent("picked photo ✓.jpg")
            try ImageComparisonIntegration.write(largeSecond, to: jpegURL, type: .jpeg)
            output = directory.appendingPathComponent("out.png")
        }
    }

    /// A smooth ramp; `reversed` runs it the other way so the images differ everywhere.
    static func makeImage(_ size: CGSize, reversed: Bool) -> CGImage {
        let width = Int(size.width), height = Int(size.height)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let offset = (row * width + column) * 4
                let across = reversed ? width - 1 - column : column, down = reversed ? height - 1 - row : row
                bytes[offset] = UInt8(40 + across * 180 / width)
                bytes[offset + 1] = UInt8(reversed ? 220 - down * 120 / height : 60 + down * 160 / height)
                bytes[offset + 2] = UInt8(200 - (across + down) * 120 / (width + height))
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    static func write(_ image: CGImage, to url: URL, type: UTType = .png) throws {
        let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
    }

    static func load(_ url: URL) -> Pixels {
        Pixels(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!)
    }

    static func settings() -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(teal)
        settings.padding = 0.1
        settings.shadow = 0
        settings.cornerRadius = 0
        return settings
    }

    static func export(
        _ settings: AnnotationBackgroundSettings, comparison: AnnotationComparisonSource?, fixtures: Fixtures
    ) throws -> Pixels {
        try AnnotationRenderer.render(sourceURL: fixtures.source, shapes: [], backgroundSettings: settings,
                                      comparison: comparison, destinationURL: fixtures.output, contentType: .png)
        return load(fixtures.output)
    }

    static func layout(
        _ settings: AnnotationBackgroundSettings, _ geometry: ComparisonGeometry, second: CGSize
    ) -> AnnotationBackgroundLayout {
        AnnotationBackgroundLayout.make(contentSize: size, settings: settings,
                                        comparison: AnnotationComparisonLayoutInput(geometry: geometry,
                                                                                    secondContentSize: second))
    }

    /// `expected` drawn exactly at `rect` (top-left origin) of `exported`.
    static func assertExact(_ exported: Pixels, _ expected: Pixels, at rect: CGRect, _ message: String) {
        precondition(rect.size == CGSize(width: expected.width, height: expected.height),
                     "\(message): the slot is the image's size, got \(rect)")
        for row in 0..<expected.height {
            for column in 0..<expected.width {
                precondition(exported.rgba(Int(rect.minX) + column, Int(rect.minY) + row) == expected.rgba(column, row),
                             "\(message): pixel-exact at \(column), \(row)")
            }
        }
    }
}

// MARK: - Export

extension ImageComparisonIntegration {
    /// AC1 and AC2 in the exported pixels.
    @MainActor static func checkExport(_ fixtures: Fixtures) throws {
        let original = Pixels(fixtures.image), second = Pixels(fixtures.second)
        for orientation in ComparisonOrientation.allCases {
            for swapped in [false, true] {
                let geometry = ComparisonGeometry(orientation: orientation, swapped: swapped)
                let name = "\(orientation.rawValue)\(swapped ? "-swapped" : "")"
                let exported = try export(settings(), comparison: AnnotationComparisonSource(
                    geometry: geometry, secondImageURL: fixtures.secondURL), fixtures: fixtures)
                try write(exported.image, to: snapshots.appendingPathComponent("\(name).png"))
                let placed = layout(settings(), geometry, second: size)
                guard let slots = placed.comparison else { preconditionFailure("\(name) lays out two slots") }
                precondition(CGSize(width: exported.width, height: exported.height) == placed.canvasSize,
                             "\(name): the export is the layout's canvas")
                assertExact(exported, original, at: placed.imageRect, "\(name) screenshot")
                assertExact(exported, second, at: slots.secondaryImage, "\(name) image 2")

                // Left-right or top-bottom, in slot order, with the background between them.
                let first = swapped ? slots.secondaryImage : placed.imageRect
                let last = swapped ? placed.imageRect : slots.secondaryImage
                let gap: CGRect
                if orientation == .sideBySide {
                    precondition(first.maxX < last.minX && first.minY == last.minY, "\(name): left then right")
                    gap = CGRect(x: first.maxX, y: first.minY, width: last.minX - first.maxX, height: first.height)
                } else {
                    precondition(first.maxY < last.minY && first.minX == last.minX, "\(name): top then bottom")
                    gap = CGRect(x: first.minX, y: first.maxY, width: first.width, height: last.minY - first.maxY)
                }
                // 4% of the pair's 480 or 320 px along the split.
                let expectedGap: CGFloat = orientation == .sideBySide ? 19 : 13
                precondition((orientation == .sideBySide ? gap.width : gap.height) == expectedGap,
                             "\(name): the default gap is 4% of the pair, got \(gap)")
                precondition(close(exported.rgba(Int(gap.midX), Int(gap.midY)), tealPixel),
                             "\(name): the shared background shows in the gap")
            }
        }

        // A 40% split gives the screenshot 240 px and image 2 360 px, image 2's own size,
        // and a 10% gap of the 600 px pair is 60 px.
        let geometry = ComparisonGeometry(splitRatio: 0.4, gap: 0.1)
        let exported = try export(settings(), comparison: AnnotationComparisonSource(
            geometry: geometry, secondImageURL: fixtures.largeSecondURL), fixtures: fixtures)
        let placed = layout(settings(), geometry, second: CGSize(width: 360, height: 240))
        guard let slots = placed.comparison else { preconditionFailure() }
        assertExact(exported, original, at: placed.imageRect, "40% split screenshot")
        assertExact(exported, Pixels(fixtures.largeSecond), at: slots.secondaryImage, "40% split image 2")
        precondition(slots.secondaryImage.minX - placed.imageRect.maxX == 60, "a 10% gap is 60 px")
        try write(exported.image, to: snapshots.appendingPathComponent("split-40-gap-10.png"))
    }

    static func maxDifference(_ lhs: Pixels, _ rhs: Pixels) -> Int {
        zip(lhs.bytes, rhs.bytes).map { abs(Int($0) - Int($1)) }.max() ?? 0
    }

    static func close(_ lhs: Pixels.RGBA, _ rhs: Pixels.RGBA, _ tolerance: Int = 2) -> Bool {
        abs(lhs.red - rhs.red) <= tolerance && abs(lhs.green - rhs.green) <= tolerance
            && abs(lhs.blue - rhs.blue) <= tolerance && abs(lhs.alpha - rhs.alpha) <= tolerance
    }
}

// MARK: - Previews

extension ImageComparisonIntegration {
    /// AC4's "the preview matches the export": the settled scene preview (export
    /// path, half size, image 2 from a preview) and the editor's real canvas.
    @MainActor static func checkPreviewsMatchExport(_ fixtures: Fixtures) throws -> String {
        var report: [String] = []
        for orientation in ComparisonOrientation.allCases {
            var settings = settings()
            settings.cornerRadius = 0.04
            settings.border.isEnabled = true
            settings.border.thickness = 0.03
            let geometry = ComparisonGeometry(orientation: orientation, splitRatio: 0.4, gap: 0.08, swapped: true)
            let exported = try export(settings, comparison: AnnotationComparisonSource(
                geometry: geometry, secondImageURL: fixtures.largeSecondURL), fixtures: fixtures)

            let halfSecond = try AnnotationScenePreviewRenderer.downscaled(
                fixtures.largeSecond, scale: 0.5, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            let settled = Pixels(try AnnotationScenePreviewRenderer.render(
                source: fixtures.image, shapes: [], settings: settings, contentPixelWidth: size.width / 2,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                comparison: AnnotationComparisonImage(geometry: geometry, image: halfSecond,
                                                      pixelSize: CGSize(width: 360, height: 240))))
            try write(settled.image, to: snapshots.appendingPathComponent("\(orientation.rawValue)-settled.png"))
            try write(exported.image, to: snapshots.appendingPathComponent("\(orientation.rawValue)-export.png"))
            let settledMatch = bestAlignment(settled, exported.resized(width: settled.width, height: settled.height))
            precondition(settledMatch.difference < 0.03 && settledMatch.correlation > 0.95,
                         "\(orientation): the settled preview must match the export, \(settledMatch)")

            let model = AnnotationEditorModel()
            defer { model.releaseEditorResources() }
            model.load(url: fixtures.source)
            model.backgroundSettings = settings
            model.chooseSecondImage(at: fixtures.largeSecondURL)
            model.setComparisonGeometry(geometry)
            let live = try renderCanvas(model, image: fixtures.image)
            try write(live.image, to: snapshots.appendingPathComponent("\(orientation.rawValue)-canvas.png"))
            let liveMatch = bestAlignment(live, exported.resized(width: live.width, height: live.height))
            precondition(liveMatch.difference < 0.03 && liveMatch.correlation > 0.95,
                         "\(orientation): the editor canvas must match the export, \(liveMatch)")
            report.append(String(format: "%@ settled r=%.3f canvas r=%.3f", orientation.rawValue,
                                 settledMatch.correlation, liveMatch.correlation))
        }
        return report.joined(separator: ", ")
    }

    /// The editor's real canvas in a window, cropped to its canvas frame.
    @MainActor static func renderCanvas(_ model: AnnotationEditorModel, image: CGImage) throws -> Pixels {
        let viewport = CGSize(width: 900, height: 700)
        let canvasView = AnnotationCanvas(model: model, image: NSImage(cgImage: image, size: size),
                                          onEditorInteraction: {})
        let hosting = NSHostingView(rootView: canvasView.frame(width: viewport.width, height: viewport.height))
        hosting.frame = CGRect(origin: .zero, size: viewport)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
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
        return Pixels(rendered.image.cropping(to: crop)!)
    }

    /// Mean difference and correlation at the best of the nine one-pixel shifts.
    static func bestAlignment(_ preview: Pixels, _ reference: Pixels) -> (difference: Double, correlation: Double) {
        precondition(preview.width == reference.width && preview.height == reference.height)
        var best = (difference: Double.infinity, correlation: -1.0)
        for rowShift in -1...1 {
            for columnShift in -1...1 {
                var lhs: [Double] = [], rhs: [Double] = []
                for row in 1..<(preview.height - 1) {
                    for column in 1..<(preview.width - 1) {
                        lhs.append(preview.luma(column, row))
                        rhs.append(reference.luma(column + columnShift, row + rowShift))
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

// MARK: - Cache key, frames and Fill

extension ImageComparisonIntegration {
    @MainActor static func checkCacheKey(_ fixtures: Fixtures) throws {
        let directory = fixtures.output.deletingLastPathComponent()
        let mutable = directory.appendingPathComponent("mutable-second.png")
        try write(fixtures.second, to: mutable)
        let comparison = AnnotationComparisonSource(geometry: ComparisonGeometry(), secondImageURL: mutable)
        let first = try export(settings(), comparison: comparison, fixtures: fixtures).bytes
        let again = try export(settings(), comparison: comparison, fixtures: fixtures).bytes
        precondition(first == again, "the same comparison renders the same pixels")

        // Same path, new pixels: the key hashes image 2's bytes, so the render is not stale.
        try write(fixtures.image, to: mutable)
        let replaced = try export(settings(), comparison: comparison, fixtures: fixtures)
        precondition(replaced.bytes != first, "replacing image 2's file changes the render")
        let placed = layout(settings(), ComparisonGeometry(), second: size)
        assertExact(replaced, Pixels(fixtures.image), at: placed.comparison!.secondaryImage, "the new image 2")

        let moved = try export(settings(), comparison: AnnotationComparisonSource(
            geometry: ComparisonGeometry(gap: 0.1), secondImageURL: mutable), fixtures: fixtures).bytes
        precondition(moved != replaced.bytes, "the geometry is part of the key")

        // Off: nothing about the render or the document changes.
        let plain = try export(settings(), comparison: nil, fixtures: fixtures)
        let composed = try AnnotationBackgroundRenderer.compose(
            contentImage: fixtures.image, settings: settings(), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        precondition(plain.bytes == Pixels(composed).bytes, "without image 2 the export is the single-image render")
        precondition(plain.width == Int(AnnotationBackgroundLayout.make(contentSize: size, settings: settings())
            .canvasSize.width.rounded(.up)), "without image 2 the canvas is the single-image canvas")
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            AnnotationDocument(shapes: [], background: settings()))) as? [String: Any] ?? [:]
        precondition(json["comparison"] == nil, "a document without a comparison has no comparison key")
    }

    @MainActor static func checkFrameAndFillGiveWay(_ fixtures: Fixtures) throws {
        let comparison = AnnotationComparisonSource(geometry: ComparisonGeometry(), secondImageURL: fixtures.secondURL)
        let unframed = try export(settings(), comparison: comparison, fixtures: fixtures).bytes
        for kind in AnnotationDeviceFrame.allCases where kind.isVisible {
            var framed = settings()
            framed.deviceFrame = kind
            let framedExport = try export(framed, comparison: comparison, fixtures: fixtures)
            precondition(framedExport.bytes == unframed, "\(kind) is not drawn around a pair")
            precondition(framed.deviceFrame == kind, "the stored frame is untouched")
        }

        var fill = settings()
        fill.fixedCanvasSize = AnnotationCanvasSize(width: 1200, height: 900, scaling: .fill)
        var fit = fill
        fit.fixedCanvasSize?.scaling = .fit
        let filled = try export(fill, comparison: comparison, fixtures: fixtures)
        precondition(filled.width == 1200 && filled.height == 900, "a fixed canvas keeps its exact size")
        let fitted = try export(fit, comparison: comparison, fixtures: fixtures)
        precondition(filled.bytes == fitted.bytes, "Fill fits the pair")
        try write(filled.image, to: snapshots.appendingPathComponent("fixed-fill.png"))
    }
}

// MARK: - Commit, reopen and cleanup

extension ImageComparisonIntegration {
    /// The steps `AnnotationEditorWindow.commitEdits` takes for an edit with content.
    @MainActor static func commit(_ model: AnnotationEditorModel) throws {
        let comparison = model.comparisonSource
        let rendered = try AnnotationRenderer.renderToTemporaryFile(
            sourceURL: model.baseImageURL!, shapes: model.shapes, backgroundSettings: model.backgroundSettings,
            comparison: comparison)
        model.detachCommittedSecondImageSteps()
        let result = ScreenshotHistoryStore.shared.commitAnnotations(
            displayURL: model.sourceURL!, baseURL: model.baseImageURL!, renderedURL: rendered,
            document: AnnotationDocument(shapes: model.shapes, bindings: model.bindings,
                                         background: model.backgroundSettings),
            comparison: comparison)
        model.sourceURL = result
        model.baseImageURL = ScreenshotHistoryStore.baseImageURL(for: result)
        model.adoptCommittedComparison(displayURL: result)
        model.markSaved()
    }

    @MainActor static func sidecar(_ displayURL: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: ScreenshotHistoryStore.editDocumentURL(for: displayURL))
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    @MainActor static func checkCommitAndReopen(_ fixtures: Fixtures) throws {
        let store = ScreenshotHistoryStore.shared
        let historyURL = store.importScreenshot(from: fixtures.source, named: "Comparison ✓ \"one\".png")
        let companion = ScreenshotHistoryStore.secondImageURL(for: historyURL)
        precondition(companion.lastPathComponent == "Comparison ✓ \"one\".png.second.png", "the companion's name")
        let fileManager = FileManager.default

        let model = AnnotationEditorModel()
        defer { model.releaseEditorResources() }
        model.load(url: historyURL)
        model.backgroundSettings = settings()
        model.chooseSecondImage(at: fixtures.jpegURL)
        model.setComparisonOrientation(.stacked)
        model.setComparisonGeometry(model.comparison!.geometry.with(splitRatio: 0.6).with(gap: 0.08))
        precondition(!fileManager.fileExists(atPath: companion.path)
                     && !store.hasEditDocument(for: historyURL), "choosing image 2 writes nothing")
        let staged = try export(model.backgroundSettings, comparison: model.comparisonSource, fixtures: fixtures)

        try commit(model)
        precondition(fileManager.fileExists(atPath: companion.path), "a commit writes image 2's companion")
        let decodedJPEG = load(fixtures.jpegURL)
        precondition(load(companion).bytes == decodedJPEG.bytes, "the companion keeps every decoded pixel of image 2")
        precondition(CGImageSourceGetType(CGImageSourceCreateWithURL(companion as CFURL, nil)!) as String?
                     == UTType.png.identifier, "the companion is PNG")
        guard case .committed = model.comparison?.secondImage else { preconditionFailure("the editor adopts it") }
        let json = try sidecar(historyURL)
        let stored = json["comparison"] as? [String: Any] ?? [:]
        precondition((stored["secondImage"] as? [String: Any])?["companionFileName"] as? String
                     == companion.lastPathComponent, "the sidecar names the companion")
        let text = String(data: try Data(contentsOf: ScreenshotHistoryStore.editDocumentURL(for: historyURL)),
                          encoding: .utf8)!
        let pickedFolder = fixtures.jpegURL.deletingLastPathComponent().path
        precondition(!text.contains("picked photo") && !text.contains(pickedFolder),
                     "the picked file's path never reaches the sidecar")
        precondition(load(historyURL).bytes == staged.bytes, "the saved image is the export")

        // Reopen: the layout and image 2 come back, and the export is the same.
        let reopened = AnnotationEditorModel()
        defer { reopened.releaseEditorResources() }
        reopened.load(url: historyURL)
        precondition(reopened.comparison == model.comparison
                     && reopened.secondImageSize == CGSize(width: 360, height: 240),
                     "the layout and image 2 survive a reopen")
        precondition(reopened.comparisonSource?.secondImageURL == companion, "a reopened edit reads the companion")
        let reexported = try export(reopened.backgroundSettings, comparison: reopened.comparisonSource,
                                    fixtures: fixtures)
        // Image 2 now decodes from the PNG companion rather than the picked JPEG,
        // so resampling may differ by a level; the layout and pixels otherwise agree.
        precondition(reexported.width == staged.width && reexported.height == staged.height
                     && maxDifference(reexported, staged) <= 2,
                     "a reopened edit exports the same picture, max difference \(maxDifference(reexported, staged))")
        let preview = reopened.secondPreviewImage
        reopened.setComparisonOrientation(.sideBySide)
        precondition(reopened.secondPreviewImage === preview
                     && reopened.comparisonSource?.secondImageURL == companion,
                     "switching to side by side keeps the second image")

        try checkReplaceAndCleanup(reopened, historyURL: historyURL, decodedJPEG: decodedJPEG, fixtures: fixtures)
    }

    /// Replacing image 2 after a save, removing it, clearing the edit and
    /// deleting the screenshot each leave the companion file right.
    @MainActor static func checkReplaceAndCleanup(
        _ reopened: AnnotationEditorModel, historyURL: URL, decodedJPEG: Pixels, fixtures: Fixtures
    ) throws {
        let store = ScreenshotHistoryStore.shared
        let companion = ScreenshotHistoryStore.secondImageURL(for: historyURL)
        let fileManager = FileManager.default

        // Replace image 2 and save; undo goes back to the first image, not the overwritten file.
        reopened.chooseSecondImage(at: fixtures.secondURL)
        try commit(reopened)
        precondition(load(companion).bytes == Pixels(fixtures.second).bytes, "the companion holds the new image 2")
        reopened.undo()
        guard let restored = reopened.secondImageURL, restored != companion else {
            preconditionFailure("undo after a save restores a private copy of the earlier image 2")
        }
        precondition(load(restored).bytes == decodedJPEG.bytes, "undo restores the earlier image 2's pixels")
        reopened.redo()

        // Remove image 2 but keep the background: the companion and the key go.
        reopened.removeSecondImage()
        try commit(reopened)
        precondition(!fileManager.fileExists(atPath: companion.path), "removing image 2 removes its companion")
        let cleared = try sidecar(historyURL)
        precondition(cleared["comparison"] == nil, "and its sidecar key")

        // Clearing every edit, and deleting the item, also remove it.
        reopened.chooseSecondImage(at: fixtures.secondURL)
        try commit(reopened)
        precondition(fileManager.fileExists(atPath: companion.path))
        _ = store.removeAnnotations(displayURL: historyURL)
        precondition(!fileManager.fileExists(atPath: companion.path), "clearing the edit removes the companion")
        reopened.load(url: historyURL)
        reopened.backgroundSettings = settings()
        reopened.chooseSecondImage(at: fixtures.secondURL)
        try commit(reopened)
        precondition(MediaGalleryItem.localFiles(for: historyURL, kind: .screenshot).contains(companion),
                     "the gallery deletes the companion with the screenshot")
        precondition(!MediaGalleryItem.localFiles(for: fixtures.source, kind: .screenshot)
                        .contains { $0.lastPathComponent.hasSuffix(".second.png") },
                     "outside History there is no companion to delete")
        precondition(store.delete(url: historyURL), "the item is in History")
        precondition(!fileManager.fileExists(atPath: companion.path), "deleting the screenshot removes the companion")
    }

    /// Old sidecars decode and re-encode byte for byte; a damaged comparison drops alone.
    @MainActor static func checkLegacySidecars() throws {
        var legacySettings = settings()
        legacySettings.deviceFrame = .iPhone
        let shape = AnnoShape(x: 10, y: 12, kind: .geo(GeoProps()))
        let legacy = AnnotationDocument(shapes: [shape], background: legacySettings, baseImageFileName: "a.base.png")
        // Sorted keys make the bytes canonical; the default encoder's key order inside
        // shapes can vary between runs, so compare its output as JSON.
        let canonical = JSONEncoder()
        canonical.outputFormatting = [.sortedKeys]
        let legacyData = try canonical.encode(legacy)
        let decoded = try JSONDecoder().decode(AnnotationDocument.self, from: legacyData)
        precondition(decoded.comparison == nil && decoded.version == 2, "an old sidecar has no comparison")
        let reencoded = try canonical.encode(decoded)
        precondition(reencoded == legacyData, "an old sidecar re-encodes byte for byte")
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? NSDictionary
        let rewritten = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? NSDictionary
        precondition(written == rewritten && written?["comparison"] == nil, "and as the app writes it")

        var withComparison = legacy
        withComparison.comparison = StoredComparison(
            geometry: ComparisonGeometry(orientation: .stacked, splitRatio: 0.3),
            secondImage: .companion(forDisplay: URL(fileURLWithPath: "/History/a.png")))
        let data = try JSONEncoder().encode(withComparison)
        let roundTripped = try JSONDecoder().decode(AnnotationDocument.self, from: data)
        precondition(roundTripped == withComparison, "a comparison round-trips through the sidecar")

        var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        var comparison = object["comparison"] as? [String: Any] ?? [:]
        comparison.removeValue(forKey: "secondImage")
        object["comparison"] = comparison
        let damaged = try JSONDecoder().decode(AnnotationDocument.self,
                                               from: JSONSerialization.data(withJSONObject: object))
        precondition(damaged.comparison == nil && damaged.shapes.count == 1
                     && damaged.backgroundSettings.deviceFrame == .iPhone,
                     "a comparison without image 2 is dropped; the annotations and background still open")
    }
}

// MARK: - Camera, scene blur, shadow, orientation, first save

extension ImageComparisonIntegration {
    /// The camera turns the pair as one card in the canvas as in the export,
    /// scene blur covers the pair in the settled preview as in the export, and
    /// both photos cast a shadow.
    @MainActor static func checkCameraBlurAndShadow(_ fixtures: Fixtures) throws -> String {
        let geometry = ComparisonGeometry(splitRatio: 0.4, gap: 0.08)
        let comparison = AnnotationComparisonSource(geometry: geometry, secondImageURL: fixtures.largeSecondURL)
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

        // Zoom scales around the pivot, so the pair's pixels stay centred on the pair's card.
        // (An offscreen snapshot does not capture SwiftUI's projection, so the canvas is
        // checked through the pivot it hands the same projection.)
        var zoomed = settings()
        zoomed.camera.zoom = 0.8
        let zoomedExport = try export(zoomed, comparison: comparison, fixtures: fixtures)
        let placed = layout(zoomed, geometry, second: CGSize(width: 360, height: 240))
        var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
        for row in 0..<zoomedExport.height {
            for column in 0..<zoomedExport.width where !close(zoomedExport.rgba(column, row), tealPixel, 12) {
                minX = min(minX, column); maxX = max(maxX, column); minY = min(minY, row); maxY = max(maxY, row)
            }
        }
        let centre = CGPoint(x: CGFloat(minX + maxX + 1) / 2, y: CGFloat(minY + maxY + 1) / 2)
        precondition(abs(centre.x - placed.cardRect.midX) <= 2 && abs(centre.y - placed.cardRect.midY) <= 2,
                     "the camera turns the pair around the pair's centre, \(centre) vs \(placed.cardRect)")
        let display = placed.scaled(to: CGRect(x: 30, y: 12, width: placed.canvasSize.width / 2,
                                               height: placed.canvasSize.height / 2))
        precondition(display.cameraPivotFrame == display.cardFrame
                     && AnnotationBackgroundRenderer.cameraPivotRect(placed, imageRect: .zero, canvasHeight: 1)
                        == placed.cardRect, "the canvas and the export turn the same card")
        var tilted = settings()
        tilted.camera.rotationYDegrees = 18
        try write(try export(tilted, comparison: comparison, fixtures: fixtures).image,
                  to: snapshots.appendingPathComponent("camera-export.png"))

        var blurred = settings()
        blurred.progressiveBlur.isEnabled = true
        blurred.progressiveBlur.edgeMode = .bleed
        let blurredExport = try export(blurred, comparison: comparison, fixtures: fixtures)
        let sharp = try export(settings(), comparison: comparison, fixtures: fixtures)
        let slots = layout(settings(), geometry, second: CGSize(width: 360, height: 240)).comparison!
        let area = slots.secondaryImage
        var changed = 0
        for row in Int(area.minY)..<Int(area.maxY) {
            for column in Int(area.minX)..<Int(area.maxX)
            where blurredExport.rgba(column, row) != sharp.rgba(column, row) {
                changed += 1
            }
        }
        precondition(changed > Int(area.width * area.height) / 20, "scene blur reaches image 2 (\(changed) pixels)")
        let settled = Pixels(try AnnotationScenePreviewRenderer.render(
            source: fixtures.image, shapes: [], settings: blurred, contentPixelWidth: size.width / 2,
            colorSpace: srgb, comparison: AnnotationComparisonImage(
                geometry: geometry, image: fixtures.largeSecond, pixelSize: CGSize(width: 360, height: 240))))
        let blur = bestAlignment(settled, blurredExport.resized(width: settled.width, height: settled.height))
        precondition(blur.difference < 0.03 && blur.correlation > 0.95,
                     "the settled scene preview blurs the pair as the export does, \(blur)")

        var shadowed = settings()
        shadowed.shadow = 0.6
        let shaded = try export(shadowed, comparison: comparison, fixtures: fixtures)
        for (name, card) in [("screenshot", slots.primaryCard), ("image 2", slots.secondaryCard)] {
            let column = Int(card.midX), row = Int(card.maxY) + 4
            precondition(shaded.luma(column, row) < sharp.luma(column, row) - 0.02,
                         "\(name) casts its own shadow")
        }
        return String(format: "camera pivot, scene blur settled r=%.3f, two shadows", blur.correlation)
    }

    /// Stored 160 x 240, red over blue, tagged to turn 90 degrees clockwise: upright it is
    /// 240 x 160, blue on the left and red on the right, in the size, the export,
    /// and the canvas, with the low-resolution preview on or off.
    @MainActor static func checkOrientation(_ fixtures: Fixtures) throws {
        let oriented = fixtures.output.deletingLastPathComponent().appendingPathComponent("phone photo.jpg")
        try writeOrientedPhoto(to: oriented)
        let key = BetterShotPreferences.lowResolutionEditorPreviewKey
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let comparison = AnnotationComparisonSource(geometry: ComparisonGeometry(), secondImageURL: oriented)
        let exported = try export(settings(), comparison: comparison, fixtures: fixtures)
        let slot = layout(settings(), ComparisonGeometry(), second: CGSize(width: 240, height: 160))
            .comparison!.secondaryImage
        let left = exported.rgba(Int(slot.minX + slot.width / 4), Int(slot.midY))
        let right = exported.rgba(Int(slot.minX + slot.width * 3 / 4), Int(slot.midY))
        precondition(left.blue > 180 && left.red < 80 && right.red > 180 && right.blue < 80,
                     "the export shows image 2 upright, left \(left) right \(right)")
        for lowResolution in [false, true] {
            UserDefaults.standard.set(lowResolution, forKey: key)
            let model = AnnotationEditorModel()
            defer { model.releaseEditorResources() }
            model.load(url: fixtures.source)
            model.backgroundSettings = settings()
            model.chooseSecondImage(at: oriented)
            precondition(model.secondImageSize == CGSize(width: 240, height: 160),
                         "image 2's size is upright (low resolution \(lowResolution))")
            let live = try renderCanvas(model, image: fixtures.image)
            let match = bestAlignment(live, exported.resized(width: live.width, height: live.height))
            precondition(match.difference < 0.03 && match.correlation > 0.95,
                         "the canvas shows image 2 as the export does (low resolution \(lowResolution)), \(match)")
        }
    }

    static func writeOrientedPhoto(to url: URL) throws {
        let context = CGContext(data: nil, width: 160, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 160, height: 120))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 120, width: 160, height: 120))
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!,
                                   [kCGImagePropertyOrientation: 6, kCGImageDestinationLossyCompressionQuality: 1]
                                    as CFDictionary)
        precondition(CGImageDestinationFinalize(destination))
    }

    /// A fresh capture's first save goes into History under a new name: image 2's
    /// companion follows that name, the editor adopts it, and a reopen restores it.
    @MainActor static func checkFirstSaveFromOutsideHistory(_ fixtures: Fixtures) throws {
        let oriented = fixtures.output.deletingLastPathComponent().appendingPathComponent("phone photo.jpg")
        let model = AnnotationEditorModel()
        defer { model.releaseEditorResources() }
        model.load(url: fixtures.source)
        model.backgroundSettings = settings()
        model.chooseSecondImage(at: oriented)
        let staged = try export(model.backgroundSettings, comparison: model.comparisonSource, fixtures: fixtures)
        try commit(model)
        guard let historyURL = model.sourceURL, historyURL != fixtures.source,
              ScreenshotHistoryStore.shared.hasEditDocument(for: historyURL) else {
            preconditionFailure("the first save goes into History")
        }
        let companion = ScreenshotHistoryStore.secondImageURL(for: historyURL)
        guard case .committed(let committed) = model.comparison?.secondImage,
              committed.url(forDisplay: historyURL) == companion else {
            preconditionFailure("the editor adopts the companion beside the new History image")
        }
        let raw = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(companion as CFURL, nil)!, 0, nil)!
        precondition(raw.width == 240 && raw.height == 160, "the companion is stored upright")

        let reopened = AnnotationEditorModel()
        defer { reopened.releaseEditorResources() }
        reopened.load(url: historyURL)
        precondition(reopened.comparison == model.comparison && reopened.secondImageSize == CGSize(width: 240, height: 160),
                     "the first save reopens with its second image")
        let reexported = try export(reopened.backgroundSettings, comparison: reopened.comparisonSource,
                                    fixtures: fixtures)
        precondition(maxDifference(reexported, staged) <= 2, "and exports the same picture")
        precondition(ScreenshotHistoryStore.shared.delete(url: historyURL)
                     && !FileManager.default.fileExists(atPath: companion.path), "deleting it removes the companion")
    }
}

// MARK: - Undo

extension ImageComparisonIntegration {
    @MainActor static func checkUndo(_ fixtures: Fixtures) throws {
        let model = AnnotationEditorModel()
        defer { model.releaseEditorResources() }
        model.load(url: fixtures.source)
        model.backgroundSettings = settings()
        model.markSaved()
        precondition(!model.canUndo && !model.hasUnsavedChanges)

        model.chooseSecondImage(at: fixtures.secondURL)              // choose: one step
        precondition(model.hasUnsavedChanges, "image 2 is an unsaved change")
        model.setComparisonOrientation(.stacked)                     // orientation
        model.swapComparisonImages()                                 // swap
        model.setComparisonEditing(true)                             // one split drag through many values
        for tick in 1...8 {
            model.setComparisonGeometry(model.comparison!.geometry.with(splitRatio: 0.5 - CGFloat(tick) / 40))
        }
        model.setComparisonEditing(false)
        model.setComparisonGeometry(model.comparison!.geometry.with(gap: 0.15)) // a typed gap
        model.setComparisonGeometry(model.comparison!.geometry.with(splitRatio: 5))
        precondition(model.comparison!.geometry.splitRatio == 0.8, "a typed split clamps")
        model.chooseSecondImage(at: fixtures.largeSecondURL)         // replace
        let final = model.comparison

        let failed = model.comparison
        model.chooseSecondImage(at: fixtures.output.deletingLastPathComponent().appendingPathComponent("missing.png"))
        precondition(model.comparison == failed && model.secondImageError != nil,
                     "an unreadable image changes nothing and says why beside the button")

        model.undo()
        precondition(model.comparison?.secondImageURL(displayURL: nil) == fixtures.secondURL
                     && model.secondImageSize == size, "undo the replace first")
        model.undo()
        precondition(model.comparison!.geometry.splitRatio == 0.3, "then the typed split")
        model.undo()
        precondition(model.comparison!.geometry.gap == 0.04, "then the typed gap")
        model.undo()
        precondition(model.comparison!.geometry.splitRatio == 0.5, "a whole drag undoes in one step")
        model.undo()
        precondition(!model.comparison!.geometry.swapped, "then the swap")
        model.undo()
        precondition(model.comparison!.geometry.orientation == .sideBySide
                     && model.comparison?.secondImageURL(displayURL: nil) == fixtures.secondURL,
                     "then the orientation, keeping image 2")
        model.undo()
        precondition(model.comparison == nil && model.secondPreviewImage == nil && !model.canUndo,
                     "choosing image 2 undoes last")
        precondition(!model.hasUnsavedChanges, "back to the saved state")

        for _ in 0..<7 { model.redo() }
        precondition(model.comparison == final && !model.canRedo, "redo replays every step in order")
        checkRemoveUndo(model, final: final, fixtures: fixtures)
    }

    @MainActor static func checkRemoveUndo(
        _ model: AnnotationEditorModel, final: EditorComparison?, fixtures: Fixtures
    ) {
        model.removeSecondImage()
        precondition(model.comparison == nil)
        model.undo()
        precondition(model.comparison == final, "removing image 2 is one undoable step")
        model.setComparisonEditing(true)
        model.setComparisonEditing(false)
        model.undo()
        precondition(model.comparison?.secondImageURL(displayURL: nil) == fixtures.secondURL,
                     "a drag that changed nothing adds no step")
    }
}

// MARK: - Snapshots

extension ImageComparisonIntegration {
    /// The Second Image section in both appearances at the narrow and regular
    /// sidebar widths: empty, arranged side by side, stacked with the
    /// frame-and-Fill note, and a failed choice.
    @MainActor static func snapshotControls() throws {
        var framed = settings()
        framed.deviceFrame = .macBook
        struct State {
            let name: String
            let geometry: ComparisonGeometry?
            var settings = ImageComparisonIntegration.settings()
            var error: String?
        }
        let states = [
            State(name: "empty", geometry: nil),
            State(name: "side-by-side", geometry: ComparisonGeometry(splitRatio: 0.4, gap: 0.06)),
            State(name: "stacked-note", geometry: ComparisonGeometry(orientation: .stacked, swapped: true),
                  settings: framed),
            State(name: "error", geometry: nil, error: "Unable to open photo.heic. Choose another image.")
        ]
        for state in states {
            for scheme in [ColorScheme.light, .dark] {
                for width: CGFloat in [260, 340] {
                    let view = AnnotationComparisonInspector(geometry: state.geometry, settings: state.settings,
                                                             errorMessage: state.error)
                        .padding(12)
                    let url = snapshots.appendingPathComponent("inspector-\(state.name)-\(scheme)-\(Int(width)).png")
                    try snapshot(view, scheme: scheme, width: width, height: 300, to: url)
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

    func resized(width: Int, height: Int) -> Pixels {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Pixels(context.makeImage()!)
    }
}
