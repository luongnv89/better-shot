import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@testable import BetterShot

/// Manual shadow controls (#4) through the production renderer, the settled
/// scene preview, and the live canvas backdrop: X/Y move the shadow right and
/// down by their share of the card's shorter edge, blur widens the spill,
/// opacity scales its darkness, previews put it where the export does, and
/// saved backgrounds keep the exact keys they had unless a control is set.
@main
struct ShadowIntegration {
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
        let renders = Renders(image: image, source: source, output: directory.appendingPathComponent("shadow.png"))

        try checkHardShadowGeometry(renders)
        try checkControlsChangeTheSpill(renders)
        let compared = try checkPreviewsMatchExport(renders)
        let edge = try checkLiveCanvasClipsAtCanvasEdge(renders)
        try checkPersistence()
        try checkClampingAndCacheKey()
        try snapshotControls()
        print("PASS shadow controls: hard offsets land on the expected side in export and previews, "
              + "blur and opacity change the spill, \(compared) adjusted shadows agree across export and "
              + "previews, the live canvas cuts the shadow at the canvas edge (\(edge)), "
              + "legacy backgrounds keep their keys")
    }

    /// A 400 × 250 opaque grey screenshot.
    static func makeScreenshot() -> CGImage {
        let context = CGContext(
            data: nil, width: 400, height: 250, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 250))
        return context.makeImage()!
    }

    /// White canvas with room for the shadow; Glow has no drop of its own, so
    /// any shift comes from the manual offsets.
    static func baseSettings(_ style: AnnotationShadowStyle = .glow) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.white)
        settings.padding = 0.4
        settings.cornerRadius = 0
        settings.shadow = 0.3
        settings.shadowStyle = style
        return settings
    }

}

// MARK: - Rendering

extension ShadowIntegration {

    struct Renders {
        let image: CGImage
        let source: URL
        let output: URL

        var contentSize: CGSize { CGSize(width: image.width, height: image.height) }

        func export(_ settings: AnnotationBackgroundSettings) throws -> Pixels {
            try AnnotationRenderer.render(sourceURL: source, shapes: [], backgroundSettings: settings,
                                          destinationURL: output, contentType: .png)
            let exported = CGImageSourceCreateWithURL(output as CFURL, nil)!
            return Pixels(CGImageSourceCreateImageAtIndex(exported, 0, nil)!)
        }

        /// The settled scene preview at half size, through the export path.
        func settledPreview(_ settings: AnnotationBackgroundSettings) throws -> Pixels {
            Pixels(try AnnotationScenePreviewRenderer.render(
                source: image, shapes: [], settings: settings,
                contentPixelWidth: 200, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))
        }

        /// The live canvas's SwiftUI backdrop on the same white canvas, laid
        /// out from the shared layout at 0.75 pt per export pixel.
        @MainActor func livePreview(_ settings: AnnotationBackgroundSettings) -> Pixels {
            let layout = AnnotationBackgroundLayout.make(contentSize: contentSize, settings: settings)
            let display = layout.scaled(to: CGRect(origin: .zero, size: CGSize(
                width: layout.canvasSize.width * 0.75, height: layout.canvasSize.height * 0.75)))
            let card = display.imageFrame
            let view = ZStack(alignment: .topLeading) {
                Color(nsColor: AnnotationBackgroundColor.white.nsColor)
                AnnotationCardShadowBackdrop(
                    cornerRadii: RectangleCornerRadii(), size: card.size,
                    strength: settings.shadow, style: settings.shadowStyle,
                    adjustments: settings.shadowAdjustments)
                    .position(x: card.midX, y: card.midY)
            }
            .frame(width: display.canvasFrame.width, height: display.canvasFrame.height)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            guard let image = renderer.cgImage else { preconditionFailure("the live backdrop failed to render") }
            return Pixels(image)
        }
    }

    /// Luma per pixel, rows counted from the top.
    struct Pixels {
        let width: Int
        let height: Int
        let luma: [Double]

        /// The image's luma, scaled to `size` when one is given.
        init(_ image: CGImage, size: (width: Int, height: Int)? = nil) {
            width = size?.width ?? image.width
            height = size?.height ?? image.height
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            luma = (0..<(width * height)).map { index in
                let offset = index * 4
                return (0.2126 * Double(bytes[offset]) + 0.7152 * Double(bytes[offset + 1])
                        + 0.0722 * Double(bytes[offset + 2])) / 255
            }
        }

        func value(_ column: Int, _ row: Int) -> Double { luma[row * width + column] }
    }

    /// The share of the canvas behind the card, normalized so renders of any
    /// size compare.
    static func normalizedCard(_ settings: AnnotationBackgroundSettings, contentSize: CGSize) -> CGRect {
        let layout = AnnotationBackgroundLayout.make(contentSize: contentSize, settings: settings)
        let card = layout.imageRect
        return CGRect(x: card.minX / layout.canvasSize.width, y: card.minY / layout.canvasSize.height,
                      width: card.width / layout.canvasSize.width, height: card.height / layout.canvasSize.height)
    }

    /// How much the shadow darkens the canvas outside the card, against the
    /// same render with no shadow.
    struct Spill {
        /// Summed darkening as a share of the canvas.
        var mass: Double
        /// Where the darkening sits relative to the card center, in card widths and heights.
        var center: CGPoint
        /// Mean distance of the darkening from the card, in card shorter edges.
        var spread: Double
    }

    static func spill(_ pixels: Pixels, reference: Pixels, card unit: CGRect) -> Spill {
        precondition(pixels.width == reference.width && pixels.height == reference.height)
        let card = CGRect(x: unit.minX * CGFloat(pixels.width), y: unit.minY * CGFloat(pixels.height),
                          width: unit.width * CGFloat(pixels.width), height: unit.height * CGFloat(pixels.height))
        let inside = card.insetBy(dx: -1, dy: -1)
        let edge = Double(min(card.width, card.height))
        var mass = 0.0, sumX = 0.0, sumY = 0.0, sumDistance = 0.0
        for row in 0..<pixels.height {
            for column in 0..<pixels.width {
                let point = CGPoint(x: CGFloat(column) + 0.5, y: CGFloat(row) + 0.5)
                guard !inside.contains(point) else { continue }
                let darkening = max(0, reference.value(column, row) - pixels.value(column, row))
                guard darkening > 0.004 else { continue }
                let gapX = max(card.minX - point.x, 0, point.x - card.maxX)
                let gapY = max(card.minY - point.y, 0, point.y - card.maxY)
                mass += darkening
                sumX += darkening * Double(point.x)
                sumY += darkening * Double(point.y)
                sumDistance += darkening * Double(hypot(gapX, gapY))
            }
        }
        guard mass > 0 else { return Spill(mass: 0, center: .zero, spread: 0) }
        return Spill(
            mass: mass / Double(pixels.width * pixels.height),
            center: CGPoint(x: (sumX / mass - Double(card.midX)) / Double(card.width),
                            y: (sumY / mass - Double(card.midY)) / Double(card.height)),
            spread: sumDistance / mass / edge)
    }

    enum Side: CaseIterable { case left, right, top, bottom }

    /// How far the hard shadow reaches past one side of the card, measured
    /// along the card's middle row or column, plus its darkness as an alpha.
    /// The knockout may clear a pixel at the card edge, so the reach counts
    /// from the edge to the strip's far end.
    struct Strip {
        var width: Int
        var alpha: Double
    }

    static func hardStrip(_ pixels: Pixels, reference: Pixels, card unit: CGRect, side: Side) -> Strip {
        let card = CGRect(x: unit.minX * CGFloat(pixels.width), y: unit.minY * CGFloat(pixels.height),
                          width: unit.width * CGFloat(pixels.width), height: unit.height * CGFloat(pixels.height))
        let middleColumn = Int(card.midX), middleRow = Int(card.midY)
        func alpha(_ column: Int, _ row: Int) -> Double {
            let background = reference.value(column, row)
            return background > 0 ? max(0, background - pixels.value(column, row)) / background : 0
        }
        var width = 0
        var peak = 0.0
        for step in 1...max(pixels.width, pixels.height) {
            let started = width > 0
            let column: Int, row: Int
            switch side {
            case .left: column = Int(card.minX.rounded()) - step; row = middleRow
            case .right: column = Int(card.maxX.rounded()) + step - 1; row = middleRow
            case .top: column = middleColumn; row = Int(card.minY.rounded()) - step
            case .bottom: column = middleColumn; row = Int(card.maxY.rounded()) + step - 1
            }
            guard column >= 0, row >= 0, column < pixels.width, row < pixels.height else { break }
            let value = alpha(column, row)
            guard value > 0.05 else {
                if started || step > 2 { break }
                continue
            }
            width = step
            if step == 5 { peak = value }
        }
        return Strip(width: width, alpha: peak)
    }

}

// MARK: - Checks

extension ShadowIntegration {

    /// With Blur at 0% the shadow is a hard copy of the card, so an offset
    /// shows as a strip exactly offset × shorter edge wide on the side it
    /// points to (+X right, +Y down), as dark as the style's alpha times
    /// Opacity. Export, settled preview, and live backdrop must all agree.
    @MainActor static func checkHardShadowGeometry(_ renders: Renders) throws {
        var off = baseSettings()
        off.shadow = 0
        let unit = normalizedCard(off, contentSize: renders.contentSize)
        let referenceEdge = min(renders.contentSize.width, renders.contentSize.height)
        let styleAlpha = AnnotationShadowStyle.glow.layer(strength: 0.3, referenceEdge: referenceEdge)!.alpha
        let cases: [(AnnotationShadowAdjustments, Side)] = [
            (AnnotationShadowAdjustments(blur: 0, offsetX: 0.1), .right),
            (AnnotationShadowAdjustments(blur: 0, offsetX: -0.1), .left),
            (AnnotationShadowAdjustments(blur: 0, offsetY: 0.1, opacity: 2), .bottom),
            (AnnotationShadowAdjustments(blur: 0, offsetY: -0.1, opacity: 0.5), .top)
        ]
        let kinds: [(name: String, render: (AnnotationBackgroundSettings) throws -> Pixels)] = [
            ("export", renders.export),
            ("settled preview", renders.settledPreview),
            ("live preview", renders.livePreview)
        ]
        let scales = ["export": CGFloat(1), "settled preview": 0.5, "live preview": 0.75]
        for (name, render) in kinds {
            let scale = scales[name]!
            let reference = try render(off)
            for (adjustments, side) in cases {
                var settings = baseSettings()
                settings.shadowAdjustments = adjustments
                let pixels = try render(settings)
                let expectedWidth = Double(0.1 * referenceEdge * scale)
                let expectedAlpha = Double(styleAlpha * adjustments.opacity)
                for other in Side.allCases {
                    let strip = hardStrip(pixels, reference: reference, card: unit, side: other)
                    if other == side {
                        precondition(abs(Double(strip.width) - expectedWidth) <= 1.5,
                                     "\(name): \(adjustments) must cast a \(expectedWidth) px strip on the "
                                     + "\(side), got \(strip.width)")
                        precondition(abs(strip.alpha - expectedAlpha) <= 0.03,
                                     "\(name): \(adjustments) strip alpha \(strip.alpha), expected \(expectedAlpha)")
                    } else {
                        precondition(strip.width == 0,
                                     "\(name): \(adjustments) must leave the \(other) clear, got \(strip.width) px")
                    }
                }
            }
            // A hard, centered Glow hides entirely behind the card.
            var hidden = baseSettings()
            hidden.shadowAdjustments.blur = 0
            let hiddenSpill = spill(try render(hidden), reference: reference, card: unit)
            precondition(hiddenSpill.mass == 0,
                         "\(name): a hard shadow with no offset must not spill")
        }
    }

    /// Soft shadows: every style moves with X and Y, Blur widens the spill,
    /// Opacity scales its darkness, and 0% Opacity removes it.
    @MainActor static func checkControlsChangeTheSpill(_ renders: Renders) throws {
        var off = baseSettings()
        off.shadow = 0
        let reference = try renders.export(off)
        let unit = normalizedCard(off, contentSize: renders.contentSize)
        func measure(_ style: AnnotationShadowStyle, _ adjustments: AnnotationShadowAdjustments) throws -> Spill {
            var settings = baseSettings(style)
            settings.shadowAdjustments = adjustments
            return spill(try renders.export(settings), reference: reference, card: unit)
        }
        for style in AnnotationShadowStyle.allCases {
            let plain = try measure(style, AnnotationShadowAdjustments())
            let right = try measure(style, AnnotationShadowAdjustments(offsetX: 0.1))
            let left = try measure(style, AnnotationShadowAdjustments(offsetX: -0.1))
            let down = try measure(style, AnnotationShadowAdjustments(offsetY: 0.1))
            let raised = try measure(style, AnnotationShadowAdjustments(offsetY: -0.1))
            // Moving the shadow also changes how much of it the card hides, so
            // the other axis may drift, but far less than the moved one.
            func shift(_ moved: Spill) -> CGPoint {
                CGPoint(x: moved.center.x - plain.center.x, y: moved.center.y - plain.center.y)
            }
            precondition(shift(right).x > 0.02 && shift(left).x < -0.02
                         && abs(shift(right).y) < shift(right).x / 2 && abs(shift(left).y) < -shift(left).x / 2,
                         "\(style): X must move the shadow sideways, \(left.center) \(plain.center) \(right.center)")
            precondition(shift(down).y > 0.02 && shift(raised).y < -0.02
                         && abs(shift(down).x) < shift(down).y / 2 && abs(shift(raised).x) < -shift(raised).y / 2,
                         "\(style): +Y must move the shadow down, \(raised.center) \(plain.center) \(down.center)")

            let tight = try measure(style, AnnotationShadowAdjustments(blur: 0.5))
            let wide = try measure(style, AnnotationShadowAdjustments(blur: 1.5))
            precondition(tight.spread < plain.spread - 0.01 && wide.spread > plain.spread + 0.01,
                         "\(style): blur must widen the spill, \(tight.spread) \(plain.spread) \(wide.spread)")

            let light = try measure(style, AnnotationShadowAdjustments(opacity: 0.5))
            let dark = try measure(style, AnnotationShadowAdjustments(opacity: 2))
            precondition(abs(light.mass / plain.mass - 0.5) < 0.06 && abs(dark.mass / plain.mass - 2) < 0.15,
                         "\(style): opacity must scale the darkness, \(light.mass) \(plain.mass) \(dark.mass)")
            let clear = try measure(style, AnnotationShadowAdjustments(opacity: 0))
            precondition(clear.mass == 0,
                         "\(style): 0% opacity removes the shadow")
        }
    }

    /// Each style with every control set: the settled and live previews put
    /// the spill where the export does, and differently from the style alone.
    @MainActor static func checkPreviewsMatchExport(_ renders: Renders) throws -> Int {
        let adjustments = AnnotationShadowAdjustments(blur: 1.4, offsetX: 0.08, offsetY: -0.06, opacity: 1.5)
        var off = baseSettings()
        off.shadow = 0
        let unit = normalizedCard(off, contentSize: renders.contentSize)
        let exportReference = try renders.export(off)
        let settledReference = try renders.settledPreview(off)
        let liveReference = renders.livePreview(off)
        var compared = 0
        for style in AnnotationShadowStyle.allCases {
            let plain = baseSettings(style)
            var adjusted = plain
            adjusted.shadowAdjustments = adjustments
            let plainExport = spill(try renders.export(plain), reference: exportReference, card: unit)
            let export = spill(try renders.export(adjusted), reference: exportReference, card: unit)
            let settled = spill(try renders.settledPreview(adjusted), reference: settledReference, card: unit)
            let live = spill(renders.livePreview(adjusted), reference: liveReference, card: unit)
            precondition(export.center.x > plainExport.center.x + 0.02 && export.center.y < plainExport.center.y - 0.01,
                         "\(style): the adjusted export must move right and up, \(plainExport.center) \(export.center)")
            // The half-size settled preview loses a little of the spill to the
            // knockout's pixel edge, hence its wider tolerance.
            for (name, preview, tolerance) in [("settled", settled, 0.03), ("live", live, 0.02)] {
                precondition(abs(preview.center.x - export.center.x) <= tolerance
                             && abs(preview.center.y - export.center.y) <= tolerance,
                             "\(style): \(name) preview spill at \(preview.center), export at \(export.center)")
                precondition(abs(preview.spread - export.spread) <= export.spread * 0.15,
                             "\(style): \(name) preview spread \(preview.spread), export \(export.spread)")
            }
            compared += 1
        }
        return compared
    }

}

// MARK: - Live canvas edge

extension ShadowIntegration {

    /// The editor's real canvas at the default 8% padding, with the shadow
    /// pushed past the padding by an offset or a wide blur (#24): nothing
    /// reaches the editor surround, and what is left inside the canvas
    /// matches the export, which cuts the shadow at the canvas edge.
    @MainActor static func checkLiveCanvasClipsAtCanvasEdge(_ renders: Renders) throws -> String {
        var off = edgeSettings()
        off.shadow = 0
        let reference = liveCanvas(off, renders)
        let cases: [(String, AnnotationShadowAdjustments)] = [
            ("offset", AnnotationShadowAdjustments(offsetX: 0.25)),
            ("negative offset", AnnotationShadowAdjustments(offsetX: -0.25)),
            ("blur", AnnotationShadowAdjustments(blur: 3, opacity: 2))
        ]
        var report: [String] = []
        for (name, adjustments) in cases {
            var settings = edgeSettings()
            settings.shadowAdjustments = adjustments
            let live = liveCanvas(settings, renders)
            let canvas = live.canvas.insetBy(dx: -2 * live.scale, dy: -2 * live.scale)
            var surround = 0.0
            for row in 0..<live.pixels.height {
                for column in 0..<live.pixels.width
                where !canvas.contains(CGPoint(x: Double(column) + 0.5, y: Double(row) + 0.5)) {
                    surround = max(surround, abs(live.pixels.value(column, row) - reference.pixels.value(column, row)))
                }
            }
            precondition(surround < 0.01, "\(name): the live shadow must stop at the canvas edge like the export, "
                         + "the surround darkened by \(surround)")
            let inner = live.canvas.insetBy(dx: 2 * live.scale, dy: 2 * live.scale).integral
            let cropped = Pixels(live.image.cropping(to: inner)!)
            let export = Pixels(try exportImage(settings, renders), size: (cropped.width, cropped.height))
            let liveSpill = spillDarkness(cropped), exportSpill = spillDarkness(export)
            precondition(exportSpill > 0.02, "\(name): the export must keep a spill inside the canvas, \(exportSpill)")
            precondition(abs(liveSpill - exportSpill) <= exportSpill * 0.3,
                         "\(name): live spill inside the canvas \(liveSpill), export \(exportSpill)")
            report.append(String(format: "%@ surround %.3f, spill %.3f/%.3f", name, surround, liveSpill, exportSpill))
        }
        return report.joined(separator: "; ")
    }

    /// Default padding and strength on a white canvas. Glow has no drop of its
    /// own: offscreen, `cacheDisplay` draws a SwiftUI shadow's vertical offset
    /// flipped, so the check keeps every shadow symmetric top to bottom.
    static func edgeSettings() -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.white)
        settings.shadowStyle = .glow
        return settings
    }

    static func exportImage(_ settings: AnnotationBackgroundSettings, _ renders: Renders) throws -> CGImage {
        try AnnotationRenderer.render(sourceURL: renders.source, shapes: [], backgroundSettings: settings,
                                      destinationURL: renders.output, contentType: .png)
        return CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(renders.output as CFURL, nil)!, 0, nil)!
    }

    /// Mean darkness of the canvas's padding bands left and right of the
    /// card, where the offset or blurred spill lands before the edge.
    static func spillDarkness(_ pixels: Pixels) -> Double {
        let band = max(2, Int(Double(min(pixels.width, pixels.height)) * 0.05))
        var total = 0.0, count = 0
        for row in 0..<pixels.height {
            for column in 0..<pixels.width where column < band || column >= pixels.width - band {
                total += 1 - pixels.value(column, row)
                count += 1
            }
        }
        return total / Double(count)
    }

    /// A live canvas render, with the canvas frame in its pixels.
    struct LiveCanvas {
        let pixels: Pixels
        let image: CGImage
        let canvas: CGRect
        let scale: CGFloat
    }

    /// The editor's `AnnotationCanvas`, hosted in a wide window on white, so
    /// the surround left and right of the canvas shows any stray shadow.
    @MainActor static func liveCanvas(
        _ settings: AnnotationBackgroundSettings, _ renders: Renders
    ) -> LiveCanvas {
        let model = AnnotationEditorModel()
        defer { model.releaseEditorResources() }
        model.load(url: renders.source)
        model.backgroundSettings = settings
        let viewport = CGSize(width: 900, height: 360)
        let image = NSImage(cgImage: renders.image, size: renders.contentSize)
        let canvasView = AnnotationCanvas(model: model, image: image, onEditorInteraction: {})
        let hosting = NSHostingView(rootView: canvasView
            .frame(width: viewport.width, height: viewport.height)
            .background(Color.white))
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
        let rendered = bitmap.cgImage!
        let scale = CGFloat(rendered.width) / viewport.width
        let frame = model.displayCanvasFrame(in: viewport)
        precondition(frame.minX > 40, "the canvas needs a surround to check, got \(frame)")
        let canvas = CGRect(x: frame.minX * scale, y: frame.minY * scale,
                            width: frame.width * scale, height: frame.height * scale)
        return LiveCanvas(pixels: Pixels(rendered), image: rendered, canvas: canvas, scale: scale)
    }

}

// MARK: - Persistence

extension ShadowIntegration {

    /// A background saved before manual shadow controls existed.
    static let legacyJSON = """
    {"alignment":"bottomTrailing","aspectRatio":"fourThree","cornerRadius":0.02,"padding":0.1,"shadow":0.4,
     "shadowStyle":"long","style":{"none":{}}}
    """

    static let legacyKeys: Set<String> = ["alignment", "aspectRatio", "border", "camera", "cornerRadius", "padding",
                                          "progressiveBlur", "shadow", "shadowStyle", "style", "watermark"]
    static let adjustmentKeys: Set<String> = ["shadowBlur", "shadowOffsetX", "shadowOffsetY", "shadowOpacity"]
    static let savedAdjustments = AnnotationShadowAdjustments(blur: 2.25, offsetX: -0.125, offsetY: 0.2, opacity: 0.5)

    static func object(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            preconditionFailure("expected a JSON object")
        }
        return object
    }

    @MainActor static func checkPersistence() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let legacy = try JSONDecoder().decode(StoredBackground.self, from: Data(legacyJSON.utf8)).settings
        precondition(legacy.shadowAdjustments.isIdentity && legacy.shadowStyle == .long && legacy.shadow == 0.4,
                     "a legacy background opens with its style's shadow and no adjustments")
        let reencoded = try encoder.encode(StoredBackground(legacy))
        let reencodedKeys = Set(try object(reencoded).keys)
        precondition(reencodedKeys == legacyKeys,
                     "a background without adjustments must encode only the old keys, got \(reencodedKeys.sorted())")
        let redecoded = try JSONDecoder().decode(StoredBackground.self, from: reencoded).settings
        precondition(redecoded == legacy, "legacy backgrounds round-trip unchanged")

        var adjusted = legacy
        adjusted.shadowAdjustments = savedAdjustments
        let document = AnnotationDocument(shapes: [], background: adjusted, baseImageFileName: "base.png")
        let reopened = try JSONDecoder().decode(AnnotationDocument.self, from: encoder.encode(document))
        precondition(reopened.backgroundSettings == adjusted, "the adjustments must be saved with the project")
        let adjustedKeys = Set(try object(encoder.encode(StoredBackground(adjusted))).keys)
        precondition(adjustedKeys == legacyKeys.union(adjustmentKeys),
                     "adjustments add exactly their own keys, got \(adjustedKeys.sorted())")
        let single: [(String, (inout AnnotationShadowAdjustments) -> Void)] = [
            ("shadowBlur", { $0.blur = 0 }), ("shadowOffsetX", { $0.offsetX = 0.25 }),
            ("shadowOffsetY", { $0.offsetY = -0.01 }), ("shadowOpacity", { $0.opacity = 2 })
        ]
        for (key, change) in single {
            var settings = legacy
            change(&settings.shadowAdjustments)
            let data = try encoder.encode(StoredBackground(settings))
            let singleKeys = Set(try object(data).keys)
            precondition(singleKeys == legacyKeys.union([key]),
                         "\(key) alone adds only \(key), got \(singleKeys.sorted())")
            let decoded = try JSONDecoder().decode(StoredBackground.self, from: data).settings
            precondition(decoded == settings, "\(key) round-trips")
        }

    }

    /// Stored values outside the sliders clamp, unreadable ones fall back to
    /// the style, and the PNG cache key changes only with adjustments.
    @MainActor static func checkClampingAndCacheKey() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let legacy = try JSONDecoder().decode(StoredBackground.self, from: Data(legacyJSON.utf8)).settings
        var adjusted = legacy
        adjusted.shadowAdjustments = savedAdjustments
        let document = AnnotationDocument(shapes: [], background: adjusted, baseImageFileName: "base.png")
        let outOfRange = legacyJSON.replacingOccurrences(
            of: "\"padding\"",
            with: "\"shadowBlur\":7,\"shadowOffsetX\":-3,\"shadowOffsetY\":0.5,\"shadowOpacity\":-1,\"padding\"")
        let clamped = try JSONDecoder().decode(StoredBackground.self, from: Data(outOfRange.utf8)).settings
        precondition(clamped.shadowAdjustments == AnnotationShadowAdjustments(blur: 3, offsetX: -0.25,
                                                                              offsetY: 0.25, opacity: 0),
                     "stored adjustments clamp to the slider ranges, got \(clamped.shadowAdjustments)")
        var damaged = StoredBackground(adjusted)
        damaged.shadowBlur = .nan
        damaged.shadowOffsetX = .infinity
        damaged.shadowOffsetY = -.infinity
        damaged.shadowOpacity = .nan
        precondition(damaged.settings.shadowAdjustments.isIdentity, "unreadable adjustments fall back to the style")

        // The PNG cache keys on the encoded document: unchanged without
        // adjustments, different with them.
        let legacyDocument = try encoder.encode(AnnotationDocument(shapes: [], background: legacy,
                                                                   baseImageFileName: "base.png"))
        let documentBackground = try object(legacyDocument)["background"] as? [String: Any]
        precondition(documentBackground.map { Set($0.keys) } == legacyKeys,
                     "a legacy document's background encodes as before")
        let adjustedDocument = try encoder.encode(document)
        precondition(adjustedDocument != legacyDocument, "adjustments must change the PNG cache key")
    }
}

extension ShadowIntegration {
    /// The background inspector with the shadow controls under Shadow style,
    /// in both appearances at the narrow and regular sidebar widths, plus the
    /// disabled states. Written to .build/shadow-snapshots for review.
    @MainActor static func snapshotControls() throws {
        let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/shadow-snapshots")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var adjusted = baseSettings(.soft)
        adjusted.shadowAdjustments = AnnotationShadowAdjustments(blur: 1.5, offsetX: -0.12, offsetY: 0.08,
                                                                 opacity: 1.25)
        var shadowOff = adjusted
        shadowOff.shadow = 0
        var noCanvas = adjusted
        noCanvas.style = .none
        for (name, state) in [("adjusted", adjusted), ("shadow-off", shadowOff), ("no-canvas", noCanvas)] {
            for scheme in [ColorScheme.light, .dark] {
                for width: CGFloat in [260, 340] {
                    let view = AnnotationBackgroundInspector(settings: .constant(state), wallpaperStore: .shared,
                                                             onEditorAction: {}, onPickWallpaper: {})
                        .padding(12)
                    let url = output.appendingPathComponent("\(name)-\(scheme)-\(Int(width)).png")
                    try ShadowSnapshot.snapshot(view, scheme: scheme, width: width, height: 820, to: url)
                }
            }
        }
    }
}

/// Same offscreen window snapshot as ImageOffsetIntegration's.
enum ShadowSnapshot {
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
