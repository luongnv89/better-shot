import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@testable import BetterShot

/// The device-frame picker (#8) through the production exporter, the settled
/// scene preview, the live canvas views, the project sidecar, background
/// presets and the editor model: MacBook display padding leaves the
/// screenshot pixel-exact, the padding shows the screen's black or the canvas
/// background the right way up, both previews paint the export's display,
/// the choice survives the sidecar while legacy backgrounds keep their keys,
/// and frame edits undo in order with one step per padding drag.
@main
struct DeviceFramePickerIntegration {
    static let snapshots = URL(fileURLWithPath: ".build/device-frame-picker-snapshots", isDirectory: true)
    static let teal = AnnotationBackgroundColor("teal", title: "Teal", red: 0.1, green: 0.55, blue: 0.6)
    /// Light at the top of the canvas, dark at the bottom.
    static let ramp = AnnotationBackgroundGradient(
        id: "ramp", title: "Ramp",
        colors: [AnnotationBackgroundColor("light", title: "Light", red: 0.95, green: 0.9, blue: 0.7),
                 AnnotationBackgroundColor("dark", title: "Dark", red: 0.1, green: 0.15, blue: 0.35)],
        startPoint: .top, endPoint: .bottom)

    @MainActor static func main() throws {
        setbuf(stdout, nil)
        precondition(ProcessInfo.processInfo.environment["BETTERSHOT_TESTING"] == "1",
                     "Run through Tests/run-exports.sh")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try? FileManager.default.removeItem(at: snapshots)
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)

        let image = makeScreenshot(CGSize(width: 480, height: 300))
        let source = directory.appendingPathComponent("source.png")
        try write(image, to: source)
        let output = directory.appendingPathComponent("framed.png")

        try checkDisplayExport(image: image, source: source, output: output)
        let agreement = try checkPreviewsMatchExport(image: image, source: source, output: output)
        try checkPersistence()
        checkPresets()
        try checkUndo(source: source)
        try snapshotControls()
        print("PASS device frame picker: MacBook display padding keeps the screenshot pixel-exact, the display "
              + "shows black or the canvas background upright, previews match the export (\(agreement)), "
              + "sidecar and preset round-trip, legacy keys, ordered undo")
    }

    // MARK: - Fixtures

    /// A smooth colour ramp, so previews compare without measuring the resampler.
    static func makeScreenshot(_ size: CGSize) -> CGImage {
        let width = Int(size.width), height = Int(size.height)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let offset = (row * width + column) * 4
                bytes[offset] = UInt8(40 + column * 180 / width)
                bytes[offset + 1] = UInt8(60 + row * 160 / height)
                bytes[offset + 2] = UInt8(200 - (column + row) * 120 / (width + height))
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

    static func settings(
        _ kind: AnnotationDeviceFrame = .macBook, padding: CGFloat = 0.1, reuse: Bool = false,
        style: AnnotationBackgroundStyle = .solid(teal)
    ) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = style
        settings.padding = 0.2
        settings.shadow = 0
        settings.deviceFrame = kind
        settings.deviceFrameDisplay = AnnotationDeviceFrameDisplay(padding: padding, reusesBackground: reuse)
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

    /// The middle of each padding band: top, bottom, left, right.
    static func bandCentres(_ geometry: AnnotationDeviceFrameGeometry) -> [(Int, Int)] {
        let screen = geometry.screenRect, half = geometry.metrics.display / 2
        return [(Int(screen.midX), Int(screen.minY - half)), (Int(screen.midX), Int(screen.maxY + half)),
                (Int(screen.minX - half), Int(screen.midY)), (Int(screen.maxX + half), Int(screen.midY))]
    }
}

// MARK: - Export

extension DeviceFramePickerIntegration {
    @MainActor static func checkDisplayExport(image: CGImage, source: URL, output: URL) throws {
        let original = Pixels(image)
        let tealPixel = Pixels.RGBA(red: Int((0.1 * 255).rounded()), green: Int((0.55 * 255).rounded()),
                                    blue: Int((0.6 * 255).rounded()), alpha: 255)
        func close(_ lhs: Pixels.RGBA, _ rhs: Pixels.RGBA, _ tolerance: Int = 2) -> Bool {
            abs(lhs.red - rhs.red) <= tolerance && abs(lhs.green - rhs.green) <= tolerance
                && abs(lhs.blue - rhs.blue) <= tolerance && abs(lhs.alpha - rhs.alpha) <= tolerance
        }

        for reuse in [false, true] {
            let settings = settings(reuse: reuse)
            let exported = try export(settings, source: source, output: output)
            let name = "macbook-padded-\(reuse ? "reuse" : "black").png"
            try write(exported.image, to: snapshots.appendingPathComponent(name))
            let geometry = placement(settings, image: image)
            let screen = geometry.screenRect
            precondition(screen.minX == screen.minX.rounded() && screen.minY == screen.minY.rounded(),
                         "the screenshot sits on whole pixels inside the padded display")
            for row in 0..<image.height {
                for column in 0..<image.width {
                    precondition(exported.rgba(Int(screen.minX) + column, Int(screen.minY) + row)
                                 == original.rgba(column, row),
                                 "the screenshot stays pixel-exact inside the display at \(column), \(row)")
                }
            }
            for (column, row) in bandCentres(geometry) {
                let pixel = exported.rgba(column, row)
                if reuse {
                    precondition(close(pixel, tealPixel), "the display shows the background, got \(pixel)")
                } else {
                    precondition(pixel.alpha == 255 && pixel.red < 12 && pixel.green < 12 && pixel.blue < 12,
                                 "without the background the display is the screen's black, got \(pixel)")
                }
            }
        }
        try checkDisplayOptions(image: image, source: source, output: output)
    }

    @MainActor static func checkDisplayOptions(image: CGImage, source: URL, output: URL) throws {
        // No background to show: the display stays black and opaque, never a hole.
        let bare = settings(reuse: true, style: .none)
        let bareExport = try export(bare, source: source, output: output)
        for (column, row) in bandCentres(placement(bare, image: image)) {
            let pixel = bareExport.rgba(column, row)
            precondition(pixel.alpha == 255 && pixel.red < 12, "no background leaves the display black, got \(pixel)")
        }

        // Padding 0 is the #7 frame, toggle or not; other frames ignore both options.
        let plain = try export(settings(padding: 0), source: source, output: output).bytes
        let plainReuse = try export(settings(padding: 0, reuse: true), source: source, output: output).bytes
        precondition(plainReuse == plain, "with no padding there is nothing to fill")
        for kind in [AnnotationDeviceFrame.iPhone, .terminal] {
            let without = try export(settings(kind, padding: 0), source: source, output: output).bytes
            let with = try export(settings(kind, padding: 0.15, reuse: true), source: source, output: output).bytes
            precondition(with == without, "\(kind) has no display options")
        }

        // The display's background is upright: light where the canvas is light.
        let ramped = settings(padding: 0.15, reuse: true, style: .gradient(ramp))
        let rampExport = try export(ramped, source: source, output: output)
        try write(rampExport.image, to: snapshots.appendingPathComponent("macbook-padded-gradient.png"))
        let bands = bandCentres(placement(ramped, image: image))
        let displayTop = rampExport.luma(bands[0].0, bands[0].1)
        let displayBottom = rampExport.luma(bands[1].0, bands[1].1)
        let canvasTop = rampExport.luma(rampExport.width / 2, 1)
        let canvasBottom = rampExport.luma(rampExport.width / 2, rampExport.height - 2)
        precondition(canvasTop > canvasBottom + 0.2, "the fixture ramps from light to dark")
        precondition(displayTop > displayBottom + 0.1,
                     "the display's background runs the canvas's way, top \(displayTop) bottom \(displayBottom)")
    }
}

// MARK: - Previews

extension DeviceFramePickerIntegration {
    /// The settled preview (export path, half size) and the live canvas views
    /// (one point per export pixel) against the export, with the gradient
    /// shown in a padded display.
    @MainActor static func checkPreviewsMatchExport(image: CGImage, source: URL, output: URL) throws -> String {
        let settings = settings(padding: 0.12, reuse: true, style: .gradient(ramp))
        let exported = try export(settings, source: source, output: output)
        let contentSize = CGSize(width: image.width, height: image.height)
        let settled = Pixels(try AnnotationScenePreviewRenderer.render(
            source: image, shapes: [], settings: settings,
            contentPixelWidth: contentSize.width / 2, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))

        let layout = AnnotationBackgroundLayout.make(contentSize: contentSize, settings: settings)
        let display = layout.scaled(to: CGRect(origin: .zero, size: layout.canvasSize))
        let geometry = AnnotationScreenshotFrameGeometry.forCanvas(
            imageRect: display.imageFrame, contentSize: contentSize, cardRect: display.cardFrame,
            settings: settings, cornerMultipliers: layout.cornerRadiusMultipliers(for: settings))
        guard let frame = geometry.deviceFrame else { preconditionFailure("the canvas gets the frame") }
        precondition(frame.metrics.display > 0, "the canvas gets the display padding")
        let imageFrame = geometry.imageRect
        let view = ZStack(alignment: .topLeading) {
            AnnotationBackgroundStageFill(style: settings.style)
            AnnotationDeviceFrameBacking(geometry: frame, settings: settings, castsShadow: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Image(nsImage: NSImage(cgImage: image, size: contentSize))
                .resizable()
                .frame(width: imageFrame.width, height: imageFrame.height)
                .position(x: imageFrame.midX, y: imageFrame.midY)
        }
        .frame(width: display.canvasFrame.width, height: display.canvasFrame.height)
        .frame(width: CGFloat(exported.width), height: CGFloat(exported.height), alignment: .topLeading)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let liveImage = renderer.cgImage else { preconditionFailure("the live frame failed to render") }
        let live = Pixels(liveImage)
        try write(liveImage, to: snapshots.appendingPathComponent("macbook-gradient-live.png"))
        try write(settled.image, to: snapshots.appendingPathComponent("macbook-gradient-settled.png"))

        // Compare the display ring only: the padding between the screenshot and the bezel.
        let exportGeometry = placement(settings, image: image)
        var report: [String] = []
        for (name, preview) in [("settled", settled), ("live", live)] {
            let (lhs, rhs) = ringSamples(preview, exported, geometry: exportGeometry)
            let difference = zip(lhs, rhs).map { abs($0 - $1) }.reduce(0, +) / Double(lhs.count)
            let correlation = correlation(lhs, rhs)
            precondition(difference < 0.03 && correlation > 0.95,
                         "the \(name) preview must paint the export's display, difference \(difference), "
                         + "correlation \(correlation)")
            report.append(String(format: "%@ r=%.3f", name, correlation))
        }
        return report.joined(separator: ", ")
    }

    /// Luma in the display's padding, two export pixels clear of each edge,
    /// from `preview` and from the export resized to the preview's size.
    static func ringSamples(
        _ preview: Pixels, _ exported: Pixels, geometry: AnnotationDeviceFrameGeometry
    ) -> (preview: [Double], export: [Double]) {
        let reference = exported.resized(width: preview.width, height: preview.height)
        let scale = CGFloat(preview.width) / CGFloat(exported.width)
        let outer = geometry.displayRect.insetBy(dx: 2, dy: 2), inner = geometry.screenRect.insetBy(dx: -2, dy: -2)
        var lhs: [Double] = [], rhs: [Double] = []
        for row in 0..<preview.height {
            for column in 0..<preview.width {
                let point = CGPoint(x: (CGFloat(column) + 0.5) / scale, y: (CGFloat(row) + 0.5) / scale)
                guard outer.contains(point), !inner.contains(point) else { continue }
                lhs.append(preview.luma(column, row))
                rhs.append(reference.luma(column, row))
            }
        }
        precondition(lhs.count > 100, "the ring has samples")
        return (lhs, rhs)
    }

    static func correlation(_ lhs: [Double], _ rhs: [Double]) -> Double {
        let meanL = lhs.reduce(0, +) / Double(lhs.count), meanR = rhs.reduce(0, +) / Double(rhs.count)
        var covariance = 0.0, varianceL = 0.0, varianceR = 0.0
        for index in lhs.indices {
            covariance += (lhs[index] - meanL) * (rhs[index] - meanR)
            varianceL += (lhs[index] - meanL) * (lhs[index] - meanL)
            varianceR += (rhs[index] - meanR) * (rhs[index] - meanR)
        }
        return covariance / max(1e-12, (varianceL * varianceR).squareRoot())
    }
}

// MARK: - Persistence and presets

extension DeviceFramePickerIntegration {
    @MainActor static func checkPersistence() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func keys(_ data: Data) throws -> Set<String> {
            Set((try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]).keys)
        }
        let frameKeys: Set<String> = ["deviceFrame", "displayPadding", "displayReusesBackground"]

        let plainData = try encoder.encode(StoredBackground(settings(.none, padding: 0)))
        let plainKeys = try keys(plainData)
        precondition(plainKeys.isDisjoint(with: frameKeys), "no frame adds no key")
        let legacy = try JSONDecoder().decode(StoredBackground.self, from: plainData)
        precondition(legacy.settings.deviceFrame == .none
                     && legacy.settings.deviceFrameDisplay == AnnotationDeviceFrameDisplay(),
                     "a legacy background decodes with no frame")
        let reencoded = try encoder.encode(legacy)
        precondition(reencoded == plainData, "a legacy background re-encodes exactly as before")

        for kind in AnnotationDeviceFrame.allCases where kind.isVisible {
            let chosen = settings(kind, padding: 0)
            let data = try encoder.encode(StoredBackground(chosen))
            let chosenKeys = try keys(data)
            precondition(chosenKeys == plainKeys.union(["deviceFrame"]), "\(kind) adds exactly one key")
            let decoded = try JSONDecoder().decode(StoredBackground.self, from: data).settings
            precondition(decoded == chosen, "\(kind) survives the sidecar")
        }

        let macBook = settings(padding: 0.125, reuse: true)
        let data = try encoder.encode(StoredBackground(macBook))
        let macBookKeys = try keys(data)
        precondition(macBookKeys == plainKeys.union(frameKeys), "the MacBook options add their keys")
        let decoded = try JSONDecoder().decode(StoredBackground.self, from: data).settings
        precondition(decoded == macBook, "the MacBook display options survive the sidecar")

        let json = String(data: data, encoding: .utf8)!
        func load(_ find: String, as replace: String) throws -> AnnotationBackgroundSettings {
            let edited = json.replacingOccurrences(of: find, with: replace)
            precondition(edited != json, "the fixture must carry \(find)")
            return try JSONDecoder().decode(StoredBackground.self, from: Data(edited.utf8)).settings
        }
        let padding = "\"displayPadding\":0.125"
        let unknown = try load("\"deviceFrame\":\"macBook\"", as: "\"deviceFrame\":\"watch\"")
        precondition(unknown.deviceFrame == .none, "an unknown frame loads as none")
        let large = try load(padding, as: "\"displayPadding\":5")
        precondition(large.deviceFrameDisplay.padding == AnnotationDeviceFrameDisplay.paddingRange.upperBound,
                     "a large padding clamps")
        let negative = try load(padding, as: "\"displayPadding\":-1")
        precondition(negative.deviceFrameDisplay.padding == 0, "a negative padding clamps")
        var damaged = StoredBackground(macBook)
        damaged.displayPadding = .nan
        precondition(damaged.settings.deviceFrameDisplay.padding == 0, "an unreadable padding is none")

        let documents = try [settings(.none, padding: 0), settings(padding: 0), macBook, settings(padding: 0.05)]
            .map { try encoder.encode(AnnotationDocument(shapes: [], background: $0)) }
        precondition(Set(documents).count == documents.count, "each frame choice changes the PNG cache key")
    }

    @MainActor static func checkPresets() {
        let macBook = settings(padding: 0.1, reuse: true)
        let preset = AnnotationBackgroundPreset(name: "Laptop", settings: macBook)
        precondition(preset.settings == macBook && preset.matches(macBook), "a preset carries the frame")
        var otherPadding = macBook
        otherPadding.deviceFrameDisplay.padding = 0.05
        precondition(!preset.matches(otherPadding), "MacBook padding is part of the look")

        let phone = AnnotationBackgroundPreset(name: "Phone", settings: settings(.iPhone, padding: 0))
        var hidden = settings(.iPhone, padding: 0.15, reuse: true)
        precondition(phone.matches(hidden), "hidden MacBook options never make another frame look edited")
        hidden.deviceFrame = .terminal
        precondition(!phone.matches(hidden), "the frame is part of the look")
    }
}

// MARK: - Undo

extension DeviceFramePickerIntegration {
    @MainActor static func checkUndo(source: URL) throws {
        let model = AnnotationEditorModel()
        defer { model.releaseEditorResources() }
        model.load(url: source)
        model.backgroundSettings = settings(.none, padding: 0)
        model.markSaved()
        precondition(!model.canUndo)

        func edit(_ change: (inout AnnotationBackgroundSettings) -> Void) {
            var settings = model.backgroundSettings
            change(&settings)
            model.updateBackgroundSettings(settings)
        }

        edit { $0.deviceFrame = .iPhone }                         // a pick: one step
        edit { $0.deviceFrame = .macBook }                        // another pick
        edit { $0.deviceFrameDisplay.reusesBackground = true }    // the toggle
        model.setDeviceFrameEditing(true)                         // one padding drag through many values
        for tick in 1...8 { edit { $0.deviceFrameDisplay.padding = CGFloat(tick) / 50 } }
        model.setDeviceFrameEditing(false)
        edit { $0.noise = 0.3 }                                   // a noise step after it
        let final = model.backgroundSettings

        model.undo()
        precondition(model.backgroundSettings.noise == 0 && model.backgroundSettings.deviceFrameDisplay.padding == 0.16,
                     "undo the noise first")
        model.undo()
        precondition(model.backgroundSettings.deviceFrameDisplay.padding == 0
                     && model.backgroundSettings.deviceFrameDisplay.reusesBackground, "a whole drag undoes in one step")
        model.undo()
        precondition(!model.backgroundSettings.deviceFrameDisplay.reusesBackground, "the toggle undoes")
        model.undo()
        precondition(model.backgroundSettings.deviceFrame == .iPhone, "the second pick undoes")
        model.undo()
        precondition(model.backgroundSettings.deviceFrame == .none && !model.canUndo, "the first pick undoes last")

        for _ in 0..<5 { model.redo() }
        precondition(model.backgroundSettings == final && !model.canRedo, "redo replays every step in order")

        edit { $0.deviceFrame = .none }                           // the section's clear button
        model.undo()
        precondition(model.backgroundSettings == final, "removing the frame is one undoable step")
        model.setDeviceFrameEditing(true)
        model.setDeviceFrameEditing(false)
        model.undo()
        precondition(model.backgroundSettings.noise == 0, "a drag that changed nothing adds no step")
    }
}

// MARK: - Snapshots

extension DeviceFramePickerIntegration {
    /// The Device Frame section in both appearances at the narrow and regular
    /// sidebar widths: no frame, the MacBook with its display options, the
    /// MacBook without a background, and a Fill canvas that hides the frame.
    @MainActor static func snapshotControls() throws {
        var fill = settings(padding: 0.1, reuse: true)
        fill.fixedCanvasSize = AnnotationCanvasSize(width: 1200, height: 800, scaling: .fill)
        let states: [(String, AnnotationBackgroundSettings)] = [
            ("none", settings(.none, padding: 0)),
            ("macbook", settings(padding: 0.1, reuse: true)),
            ("macbook-no-background", settings(padding: 0.04, style: .none)),
            ("fill", fill)
        ]
        for (name, state) in states {
            for scheme in [ColorScheme.light, .dark] {
                for width: CGFloat in [260, 340] {
                    let view = AnnotationDeviceFrameInspector(settings: .constant(state), onEditorAction: {})
                        .padding(12)
                    let url = snapshots.appendingPathComponent("inspector-\(name)-\(scheme)-\(Int(width)).png")
                    try snapshot(view, scheme: scheme, width: width, height: 220, to: url)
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
