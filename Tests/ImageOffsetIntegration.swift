import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@testable import BetterShot

/// Free X/Y image offset (#3) through the production renderer and editor model:
/// export places the screenshot where the shared layout says on ratio, Fit and
/// Fill canvases, the live and settled previews put it at the same relative
/// position, the offset survives the project sidecar while legacy backgrounds
/// decode and encode as before, and undo walks offset steps in order with shape
/// and image steps, one step per slider drag.
@main
struct ImageOffsetIntegration {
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

        let exports = try checkExportPlacement(source: source, output: directory.appendingPathComponent("offset.png"))
        try checkPreviewsMatchExport(image, source: source, output: directory.appendingPathComponent("preview.png"))
        try checkPersistence()
        try checkUndo(source: source)
        try snapshotControls()
        print("PASS image offset: \(exports) exports placed like the layout, previews agree, "
              + "sidecar round-trip, legacy backgrounds, ordered undo")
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

    static func baseSettings() -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.blue)
        settings.shadow = 0
        settings.cornerRadius = 0
        settings.padding = 0.12
        return settings
    }

    static func export(_ settings: AnnotationBackgroundSettings, source: URL, output: URL) throws -> CGImage {
        try AnnotationRenderer.render(sourceURL: source, shapes: [], backgroundSettings: settings,
                                      destinationURL: output, contentType: .png)
        let exported = CGImageSourceCreateWithURL(output as CFURL, nil)!
        return CGImageSourceCreateImageAtIndex(exported, 0, nil)!
    }

    /// The red half's bounds in pixels, rows counted from the top.
    static func redBounds(_ image: CGImage) -> CGRect {
        let width = image.width, height = image.height
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        var minX = width, minY = height, maxX = -1, maxY = -1
        for row in 0..<height {
            for column in 0..<width {
                let offset = (row * width + column) * 4
                guard bytes[offset] > 150, bytes[offset + 1] < 100, bytes[offset + 2] < 100 else { continue }
                minX = min(minX, column); maxX = max(maxX, column)
                minY = min(minY, row); maxY = max(maxY, row)
            }
        }
        precondition(maxX >= 0, "the screenshot's red half must be visible")
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// Where the layout puts the red half, clipped to the canvas.
    static func expectedRed(_ layout: AnnotationBackgroundLayout) -> CGRect {
        let image = layout.imageRect
        return CGRect(x: image.minX, y: image.minY, width: image.width / 2, height: image.height)
            .intersection(CGRect(origin: .zero, size: layout.canvasSize))
    }

    static func close(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat) -> Bool {
        abs(lhs.minX - rhs.minX) <= tolerance && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.maxX - rhs.maxX) <= tolerance && abs(lhs.maxY - rhs.maxY) <= tolerance
    }

    static func checkExportPlacement(source: URL, output: URL) throws -> Int {
        let content = CGSize(width: 640, height: 400)
        let canvases: [(AnnotationBackgroundAspectRatio, AnnotationCanvasSize?)] = [
            (.auto, nil), (.square, nil),
            (.auto, AnnotationCanvasSize(width: 1280, height: 800, scaling: .fit)),
            (.auto, AnnotationCanvasSize(width: 500, height: 500, scaling: .fill))
        ]
        let offsets = [CGPoint.zero, CGPoint(x: -1, y: 1), CGPoint(x: 0.35, y: -0.6), CGPoint(x: 1, y: 0.2)]
        var count = 0
        for (ratio, fixed) in canvases {
            for alignment in [AnnotationBackgroundAlignment.center, .topLeading, .bottom] {
                for offset in offsets {
                    var settings = baseSettings()
                    settings.aspectRatio = ratio
                    settings.fixedCanvasSize = fixed
                    settings.alignment = alignment
                    settings.imageOffset = offset
                    let layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
                    let exported = try export(settings, source: source, output: output)
                    precondition(CGSize(width: exported.width, height: exported.height) == layout.canvasSize,
                                 "an offset must not resize the export")
                    let actual = redBounds(exported)
                    let expected = expectedRed(layout)
                    precondition(close(actual, expected, tolerance: 1.5),
                                 "\(alignment) \(offset) on \(ratio) \(String(describing: fixed)): "
                                 + "export \(actual) vs layout \(expected)")
                    count += 1
                }
            }
        }
        // The default ratio canvas actually moves: -100% X puts the screenshot on the left edge.
        var settings = baseSettings()
        settings.imageOffset.x = -1
        let moved = redBounds(try export(settings, source: source, output: output))
        precondition(moved.minX == 0, "-100% X must reach the left canvas edge, got \(moved)")
        return count
    }

    @MainActor static func checkPreviewsMatchExport(_ image: CGImage, source: URL, output: URL) throws {
        var settings = baseSettings()
        settings.aspectRatio = .sixteenNine
        settings.alignment = .top
        settings.imageOffset = CGPoint(x: 0.4, y: 0.7)
        let exported = try export(settings, source: source, output: output)
        let exportRed = redBounds(exported)
        func normalized(_ rect: CGRect, in size: CGSize) -> CGRect {
            CGRect(x: rect.minX / size.width, y: rect.minY / size.height,
                   width: rect.width / size.width, height: rect.height / size.height)
        }
        let exportShare = normalized(exportRed, in: CGSize(width: exported.width, height: exported.height))

        // The live canvas scales the same layout into its frame.
        let layout = AnnotationBackgroundLayout.make(contentSize: CGSize(width: image.width, height: image.height),
                                                     settings: settings)
        let frame = CGRect(x: 37, y: 11, width: 333, height: 333 * layout.canvasSize.height / layout.canvasSize.width)
        let display = layout.scaled(to: frame)
        let liveRed = CGRect(x: display.imageFrame.minX - frame.minX, y: display.imageFrame.minY - frame.minY,
                             width: display.imageFrame.width / 2, height: display.imageFrame.height)
        let liveShare = normalized(liveRed, in: frame.size)
        precondition(close(liveShare, exportShare, tolerance: 0.005),
                     "live preview \(liveShare) vs export \(exportShare)")

        // The settled scene preview renders a smaller copy through the export path.
        let preview = try AnnotationScenePreviewRenderer.render(
            source: image, shapes: [], settings: settings,
            contentPixelWidth: 320, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        let previewShare = normalized(redBounds(preview), in: CGSize(width: preview.width, height: preview.height))
        precondition(close(previewShare, exportShare, tolerance: 0.01),
                     "settled preview \(previewShare) vs export \(exportShare)")
    }

    /// A background saved before offsets existed.
    static let legacyJSON = """
    {"alignment":"bottomTrailing","aspectRatio":"fourThree","cornerRadius":0.02,"padding":0.1,"shadow":0.4,
     "shadowStyle":"soft","style":{"none":{}}}
    """

    static func checkPersistence() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var settings = baseSettings()
        settings.alignment = .trailing
        settings.imageOffset = CGPoint(x: -0.25, y: 0.75)
        let document = AnnotationDocument(shapes: [], background: settings, baseImageFileName: "base.png")
        let reopened = try JSONDecoder().decode(AnnotationDocument.self, from: encoder.encode(document))
        precondition(reopened.backgroundSettings == settings, "the offset must be saved with the project")

        let legacy = try JSONDecoder().decode(StoredBackground.self, from: Data(legacyJSON.utf8)).settings
        precondition(legacy.imageOffset == .zero && legacy.alignment == .bottomTrailing,
                     "a legacy background opens with no offset and its alignment")
        let reencoded = try encoder.encode(StoredBackground(legacy))
        let keys = Set((try JSONSerialization.jsonObject(with: reencoded) as? [String: Any])?.keys.map { $0 } ?? [])
        precondition(!keys.contains("imageOffsetX") && !keys.contains("imageOffsetY"),
                     "a background without an offset must encode as before, got \(keys.sorted())")
        let offsetOnlyX = legacyJSON.replacingOccurrences(of: "\"padding\"",
                                                          with: "\"imageOffsetX\":7,\"padding\"")
        let clamped = try JSONDecoder().decode(StoredBackground.self, from: Data(offsetOnlyX.utf8)).settings
        precondition(clamped.imageOffset == CGPoint(x: 1, y: 0), "stored offsets clamp to the slider range")
        let withOffset = try encoder.encode(StoredBackground(settings))
        var withoutOffset = settings
        withoutOffset.imageOffset = .zero
        let withoutOffsetData = try encoder.encode(StoredBackground(withoutOffset))
        precondition(withOffset != withoutOffsetData,
                     "an offset must change the encoded background, which keys the PNG cache")
    }

    @MainActor static func checkUndo(source: URL) throws {
        let model = AnnotationEditorModel()
        defer { model.releaseEditorResources() }
        model.load(url: source)
        let originalSize = model.imageSize
        model.backgroundSettings = baseSettings()
        model.markSaved()
        precondition(!model.canUndo)

        func edit(_ change: (inout AnnotationBackgroundSettings) -> Void) {
            var settings = model.backgroundSettings
            change(&settings)
            model.updateBackgroundSettings(settings)
        }

        edit { $0.imageOffset.x = 0.5 }                      // typed value: one step
        edit { $0.padding = 0.2 }                            // other settings are not undo steps
        model.engine.markUndo()                              // a shape
        model.engine.document.add(AnnoShape(x: 10, y: 20, kind: .geo(GeoProps())))
        model.engine.notifyChanged()
        model.setImageOffsetEditing(true)                    // one drag through many values
        for tick in 1...10 { edit { $0.imageOffset.y = -CGFloat(tick) / 25 } }
        model.setImageOffsetEditing(false)
        model.transformImage(.rotateRight)                   // an image change
        edit { $0.imageOffset.x = -0.3 }

        let final = model.backgroundSettings
        model.undo()
        precondition(model.backgroundSettings.imageOffset == CGPoint(x: 0.5, y: -0.4), "undo the last offset first")
        model.undo()
        precondition(model.imageSize == originalSize
                     && model.backgroundSettings.imageOffset == CGPoint(x: 0.5, y: -0.4))
        model.undo()
        precondition(model.backgroundSettings.imageOffset == CGPoint(x: 0.5, y: 0) && model.shapes.count == 1,
                     "a whole drag undoes in one step")
        model.undo()
        precondition(model.shapes.isEmpty && model.backgroundSettings.imageOffset.x == 0.5)
        model.undo()
        precondition(model.backgroundSettings.imageOffset == .zero && !model.canUndo)
        precondition(model.backgroundSettings.padding == 0.2, "undoing the offset leaves other settings alone")

        for _ in 0..<5 { model.redo() }
        precondition(model.backgroundSettings == final && model.shapes.count == 1
                     && model.imageSize == CGSize(width: originalSize.height, height: originalSize.width)
                     && !model.canRedo, "redo replays every step in order")

        model.undo()
        edit { $0.imageOffset.y = 0.1 }
        precondition(!model.canRedo, "a new offset discards the redo branch")
        model.setImageOffsetEditing(true)
        model.setImageOffsetEditing(false)
        model.undo()
        precondition(model.backgroundSettings.imageOffset == CGPoint(x: 0.5, y: -0.4),
                     "a drag that changed nothing adds no step")
    }
}

extension ImageOffsetIntegration {
    /// The background inspector with Offset X/Y below the alignment grid, as the
    /// editor shows it, in both appearances at the narrow and regular sidebar
    /// widths, plus the disabled state under a camera effect. Written to
    /// .build/image-offset-snapshots for review.
    @MainActor static func snapshotControls() throws {
        let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/image-offset-snapshots")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var settings = baseSettings()
        settings.alignment = .topLeading
        settings.imageOffset = CGPoint(x: 0.35, y: -0.6)
        var camera = settings
        camera.camera.rollDegrees = 8
        for (name, state) in [("offset", settings), ("camera-disabled", camera)] {
            for scheme in [ColorScheme.light, .dark] {
                for width: CGFloat in [260, 340] {
                    let view = VStack(alignment: .leading, spacing: 16) {
                        AnnotationBackgroundInspector(settings: .constant(state), wallpaperStore: .shared,
                                                      onEditorAction: {}, onPickWallpaper: {})
                        AnnotationImageOffsetControls(settings: .constant(state)) { _ in }
                    }
                    .padding(12)
                    let url = output.appendingPathComponent("\(name)-\(scheme)-\(Int(width)).png")
                    try snapshot(view, scheme: scheme, width: width, height: 640, to: url)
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
