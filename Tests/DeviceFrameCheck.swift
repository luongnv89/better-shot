import CoreGraphics
import Foundation

/// SplitMix64 with a fixed seed so every run checks the same cases.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// Device frames (#7): the iPhone, MacBook and Terminal chrome wraps a
/// screenshot of any size in insets that leave its pixels 1:1,
/// every part stays finite and inside the frame, the geometry scales exactly
/// (what lets the live canvas match the export), the vector chrome renders
/// the same at 1x and 3x, the layout grows the card by the insets on ratio
/// and fixed canvases, and no frame leaves every gate as it was.
@main
enum DeviceFrameCheck {
    static let frames = AnnotationDeviceFrame.allCases.filter(\.isVisible)

    static func main() {
        var generator = SeededGenerator(seed: 0xDE71_CE07)
        checkMetricsAndGeometry(&generator)
        checkScaling(&generator)
        checkOrientation()
        checkRasterScaling()
        checkLayout(&generator)
        checkNoFrame(&generator)
        print("device frames: 3 kinds x 2000 sizes keep proportional insets and 1:1 screens, parts stay inside, "
              + "geometry scales exactly, chrome matches at 1x and 3x, layouts grow by the insets, no frame unchanged")
    }

    static func randomSize(_ generator: inout SeededGenerator) -> CGSize {
        CGSize(width: CGFloat(Int.random(in: 1...4000, using: &generator)),
               height: CGFloat(Int.random(in: 1...4000, using: &generator)))
    }

    static func isLength(_ value: CGFloat) -> Bool { value.isFinite && value >= 0 }

    static func contains(_ outer: CGRect, _ inner: CGRect, tolerance: CGFloat = 1e-6) -> Bool {
        outer.insetBy(dx: -tolerance, dy: -tolerance).contains(inner)
    }

    static func isFinite(_ rect: CGRect) -> Bool {
        [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite) && rect.width >= 0 && rect.height >= 0
    }

    // MARK: - Metrics and geometry

    static func checkMetricsAndGeometry(_ generator: inout SeededGenerator) {
        precondition(AnnotationDeviceFrameMetrics(kind: .none, contentSize: CGSize(width: 100, height: 100)) == nil)
        precondition(AnnotationDeviceFrameMetrics(kind: .iPhone, contentSize: .zero) == nil, "no area, no frame")
        for _ in 0..<2000 {
            let size = randomSize(&generator)
            for kind in frames {
                guard let metrics = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size) else {
                    preconditionFailure("\(kind) must frame \(size)")
                }
                let insets = metrics.insets
                for value in [insets.top, insets.left, insets.bottom, insets.right, metrics.bezel, metrics.top,
                              metrics.chin, metrics.overhang, metrics.base] {
                    precondition(isLength(value), "\(kind) at \(size): every inset is a finite length, got \(value)")
                }
                switch kind {
                case .iPhone:
                    precondition(insets.top == insets.left && insets.left == insets.bottom
                                 && insets.bottom == insets.right && insets.top > 0, "an even iPhone bezel")
                case .macBook:
                    precondition(insets.left == insets.right && metrics.base > 0 && metrics.top > 0,
                                 "a centred lid on a base")
                case .terminal:
                    precondition(insets.left == 0 && insets.right == 0 && insets.bottom == 0 && insets.top > 0,
                                 "only a title bar")
                case .none:
                    break
                }

                // Proportional, so a downscaled preview of the same screenshot gets the same frame.
                let half = AnnotationDeviceFrameMetrics(kind: kind, contentSize: CGSize(
                    width: size.width / 2, height: size.height / 2))!.insets
                precondition(abs(half.top * 2 - insets.top) < 1e-9 && abs(half.left * 2 - insets.left) < 1e-9
                             && abs(half.bottom * 2 - insets.bottom) < 1e-9,
                             "\(kind) at \(size): insets scale with the shot")
                let origin = CGPoint(x: CGFloat(Int.random(in: 0...500, using: &generator)) + insets.left,
                                     y: CGFloat(Int.random(in: 0...500, using: &generator)) + insets.top)
                let screen = CGRect(origin: origin, size: size)
                let geometry = AnnotationDeviceFrameGeometry(metrics: metrics, screenRect: screen)
                checkParts(geometry, label: "\(kind) at \(size)")
            }
        }
    }

    static func checkParts(_ geometry: AnnotationDeviceFrameGeometry, label: String) {
        let frame = geometry.frameRect
        let screen = geometry.screenRect
        precondition(isFinite(frame) && contains(frame, screen), "\(label): the screen sits inside the frame")
        let roundTrip = geometry.metrics.insets.screenRect(in: frame)
        precondition(abs(roundTrip.minX - screen.minX) < 1e-6 && abs(roundTrip.minY - screen.minY) < 1e-6
                     && abs(roundTrip.width - screen.width) < 1e-6 && abs(roundTrip.height - screen.height) < 1e-6,
                     "\(label): insets round-trip")
        let bounds = geometry.outline.boundingBoxOfPath
        // The MacBook silhouette is a path union, which lands within a hair of the rects.
        precondition(abs(bounds.minX - frame.minX) < 1e-3 && abs(bounds.maxX - frame.maxX) < 1e-3
                     && abs(bounds.minY - frame.minY) < 1e-3 && abs(bounds.maxY - frame.maxY) < 1e-3,
                     "\(label): the silhouette spans the frame, got \(bounds) for \(frame)")
        let knockout = geometry.outline(outset: 1).boundingBoxOfPath
        precondition(contains(knockout, frame.insetBy(dx: -1, dy: -1), tolerance: 1e-3)
                     && contains(frame.insetBy(dx: -1, dy: -1), knockout, tolerance: 1e-3),
                     "\(label): the knockout is the silhouette grown by one pixel")
        let radii = geometry.screenRadii
        let limit = min(screen.width, screen.height) / 2 + 1e-9
        precondition(radii.top >= 0 && radii.top <= limit && radii.bottom >= 0 && radii.bottom <= limit,
                     "\(label): screen corners fit the screen")
        precondition(contains(screen, geometry.screenPath.boundingBoxOfPath), "\(label): the clip is the screen")
        precondition(geometry.hairline.isFinite && geometry.hairline > 0, "\(label): a visible rim")
        checkKindParts(geometry, label: label)
    }

    static func checkKindParts(_ geometry: AnnotationDeviceFrameGeometry, label: String) {
        let frame = geometry.frameRect
        let screen = geometry.screenRect
        switch geometry.kind {
        case .iPhone:
            precondition(isFinite(geometry.islandRect) && contains(screen, geometry.islandRect),
                         "\(label): the island sits on the screen")
            let landscape = screen.width > screen.height
            precondition(landscape ? abs(geometry.islandRect.midY - screen.midY) < 1e-6
                                   : abs(geometry.islandRect.midX - screen.midX) < 1e-6,
                         "\(label): the island is centred on the top edge, or the left edge in landscape")
        case .macBook:
            precondition(contains(frame, geometry.lidRect) && contains(frame, geometry.baseRect),
                         "\(label): lid and base inside the frame")
            precondition(geometry.lidRect.maxY == geometry.baseRect.minY
                         && abs(geometry.baseRect.maxY - frame.maxY) < 1e-6,
                         "\(label): the base sits under the lid at the bottom")
            precondition(geometry.baseRect.width >= geometry.lidRect.width, "\(label): the base is the wider part")
            let camera = geometry.cameraCenter
            let radius = geometry.cameraRadius
            precondition(camera.y - radius >= frame.minY - 1e-9 && camera.y + radius <= screen.minY + 1e-9,
                         "\(label): the camera sits in the bezel above the screen")
            precondition(contains(CGRect(x: frame.minX, y: geometry.baseRect.minY - geometry.notchRect.height,
                                         width: frame.width, height: geometry.notchRect.height * 2),
                                  geometry.notchRect), "\(label): the notch is on the base's front edge")
        case .terminal:
            precondition(abs(geometry.titleBarRect.maxY - screen.minY) < 1e-6
                         && geometry.titleBarRect.minY == frame.minY,
                         "\(label): the title bar sits on top of the screenshot")
            let radius = geometry.trafficLightRadius
            for center in geometry.trafficLightCenters {
                let light = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                precondition(contains(geometry.titleBarRect, light), "\(label): traffic lights inside the title bar")
            }
            precondition(geometry.screenRadii.top == 0, "\(label): the screenshot meets the title bar square")
        case .none:
            break
        }
    }

}

extension DeviceFrameCheck {
    // MARK: - Scaling

    /// The live canvas builds the frame from the same metrics scaled to view
    /// points; every part must land exactly where the scaled export puts it.
    static func checkScaling(_ generator: inout SeededGenerator) {
        for _ in 0..<500 {
            let size = randomSize(&generator)
            let scale = CGFloat.random(in: 0.05...4, using: &generator)
            for kind in frames {
                let metrics = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size)!
                let native = AnnotationDeviceFrameGeometry(metrics: metrics, screenRect: CGRect(origin: CGPoint(
                    x: metrics.insets.left, y: metrics.insets.top), size: size))
                let scaled = AnnotationDeviceFrameGeometry(metrics: metrics.scaled(by: scale), screenRect: CGRect(
                    x: metrics.insets.left * scale, y: metrics.insets.top * scale,
                    width: size.width * scale, height: size.height * scale))
                func close(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
                    let tolerance = 1e-9 * max(1, scale) * 4000
                    return abs(lhs.minX * scale - rhs.minX) < tolerance && abs(lhs.minY * scale - rhs.minY) < tolerance
                        && abs(lhs.width * scale - rhs.width) < tolerance
                        && abs(lhs.height * scale - rhs.height) < tolerance
                }
                var parts = [(native.frameRect, scaled.frameRect), (native.outline.boundingBoxOfPath,
                             scaled.outline.boundingBoxOfPath)]
                switch kind {
                case .iPhone: parts.append((native.islandRect, scaled.islandRect))
                case .macBook: parts += [(native.lidRect, scaled.lidRect), (native.baseRect, scaled.baseRect),
                                         (native.notchRect, scaled.notchRect)]
                case .terminal: parts.append((native.titleBarRect, scaled.titleBarRect))
                case .none: break
                }
                for (index, part) in parts.enumerated() {
                    precondition(close(part.0, part.1),
                                 "\(kind) at \(size) x\(scale): part \(index) must scale exactly")
                }
                precondition(abs(native.screenRadii.top * scale - scaled.screenRadii.top) < 1e-6 * max(1, scale) * 4000
                             && abs(native.hairline * scale - scaled.hairline) < 1e-9 * max(1, scale) * 4000,
                             "\(kind): radii and rims scale with the frame")
            }
        }
    }

    // MARK: - Rendering

    /// RGBA bytes of a frame drawn with a top-left origin, as the exporter and
    /// the canvas call it, rows counted from the top.
    static func render(_ geometry: AnnotationDeviceFrameGeometry, width: Int, height: Int,
                       layers: [AnnotationDeviceFrameRenderer.Layer] = [.back, .front]) -> [UInt8] {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        for layer in layers {
            AnnotationDeviceFrameRenderer.draw(geometry, layer: layer, in: context)
        }
        let image = context.makeImage()!
        let reader = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        reader.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Array(UnsafeBufferPointer(start: reader.data!.assumingMemoryBound(to: UInt8.self),
                                         count: width * height * 4))
    }

    struct Framed {
        let geometry: AnnotationDeviceFrameGeometry
        let width: Int
        let height: Int
    }

    static func framed(_ kind: AnnotationDeviceFrame, size: CGSize, scale: CGFloat = 1) -> Framed {
        let metrics = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size)!.scaled(by: scale)
        let screen = CGRect(x: metrics.insets.left, y: metrics.insets.top,
                            width: size.width * scale, height: size.height * scale)
        let geometry = AnnotationDeviceFrameGeometry(metrics: metrics, screenRect: screen)
        return Framed(geometry: geometry, width: Int(geometry.frameRect.width.rounded(.up)),
                      height: Int(geometry.frameRect.height.rounded(.up)))
    }

    struct RGBA {
        let red: Int, green: Int, blue: Int, alpha: Int
    }

    static func pixel(_ bytes: [UInt8], width: Int, _ point: CGPoint) -> RGBA {
        let offset = (Int(point.y) * width + Int(point.x)) * 4
        return RGBA(red: Int(bytes[offset]), green: Int(bytes[offset + 1]), blue: Int(bytes[offset + 2]),
                    alpha: Int(bytes[offset + 3]))
    }

    /// Title bar and camera above the screen, base below, island over its top:
    /// the y-flip lands every part where it belongs.
    static func checkOrientation() {
        let size = CGSize(width: 600, height: 400)
        let terminal = framed(.terminal, size: size)
        let terminalPixels = render(terminal.geometry, width: terminal.width, height: terminal.height)
        let close = pixel(terminalPixels, width: terminal.width, terminal.geometry.trafficLightCenters[0])
        precondition(close.red > 200 && close.green < 140 && close.alpha == 255,
                     "the red light is top left, got \(close)")
        let bar = pixel(terminalPixels, width: terminal.width,
                        CGPoint(x: terminal.geometry.titleBarRect.maxX - 20, y: terminal.geometry.titleBarRect.midY))
        precondition(bar.alpha == 255 && bar.red > 30 && bar.red < 80, "a grey title bar on top, got \(bar)")

        let laptop = framed(.macBook, size: size)
        let laptopPixels = render(laptop.geometry, width: laptop.width, height: laptop.height)
        let base = pixel(laptopPixels, width: laptop.width,
                         CGPoint(x: laptop.geometry.baseRect.minX + 60, y: laptop.geometry.baseRect.midY))
        precondition(base.alpha == 255 && base.red > 140, "a silver base at the bottom, got \(base)")
        let lid = pixel(laptopPixels, width: laptop.width,
                        CGPoint(x: laptop.geometry.lidRect.minX + 30, y: laptop.geometry.frameRect.minY + 4))
        precondition(lid.alpha == 255 && lid.red < 90, "a dark lid on top, got \(lid)")

        let phone = framed(.iPhone, size: CGSize(width: 400, height: 860))
        let island = phone.geometry.islandRect
        let front = render(phone.geometry, width: phone.width, height: phone.height, layers: [.front])
        let islandPixel = pixel(front, width: phone.width, CGPoint(x: island.midX, y: island.midY))
        precondition(islandPixel.alpha == 255 && islandPixel.red == 0, "the island is drawn over the screen")
        let screenPixel = pixel(front, width: phone.width,
                                CGPoint(x: phone.geometry.screenRect.midX, y: phone.geometry.screenRect.midY))
        precondition(screenPixel.alpha == 0, "the front layer leaves the rest of the screen alone")
        for kind in [AnnotationDeviceFrame.macBook, .terminal] {
            let frame = framed(kind, size: size)
            precondition(render(frame.geometry, width: frame.width, height: frame.height, layers: [.front])
                .allSatisfy { $0 == 0 }, "\(kind) draws nothing over the screenshot")
        }
    }

    /// Vector chrome has no resolution of its own: drawn at 3x and averaged
    /// back down, it matches the 1x drawing apart from antialiasing. A raster
    /// frame would soften every edge instead.
    static func checkRasterScaling() {
        for kind in frames {
            let sizes = [CGSize(width: 320, height: 200), CGSize(width: 180, height: 390),
                         CGSize(width: 90, height: 60)]
            for size in sizes {
                let small = framed(kind, size: size)
                let large = framed(kind, size: size, scale: 3)
                let low = render(small.geometry, width: small.width, height: small.height)
                let high = render(large.geometry, width: small.width * 3, height: small.height * 3)
                let (mean, outliers) = downsampledDifference(low: low, high: high, width: small.width,
                                                             height: small.height)
                precondition(mean < 0.01 && outliers < 0.01,
                             "\(kind) at \(size): 3x must match 1x, mean \(mean), outlier share \(outliers)")
            }
        }
    }

    /// Mean channel difference (0...1) between `low` and `high` box-averaged
    /// to its size, and the share of pixels off by more than a quarter.
    static func downsampledDifference(low: [UInt8], high: [UInt8], width: Int, height: Int)
        -> (mean: Double, outliers: Double) {
        var total = 0.0
        var outliers = 0
        for row in 0..<height {
            for column in 0..<width {
                var worst = 0.0
                for channel in 0..<4 {
                    var sum = 0
                    for subRow in 0..<3 {
                        for subColumn in 0..<3 {
                            sum += Int(high[((row * 3 + subRow) * width * 3 + column * 3 + subColumn) * 4 + channel])
                        }
                    }
                    let difference = abs(Double(sum) / 9 - Double(low[(row * width + column) * 4 + channel]))
                    total += difference
                    worst = max(worst, difference)
                }
                if worst > 64 { outliers += 1 }
            }
        }
        let pixels = Double(width * height)
        return (total / (pixels * 4) / 255, Double(outliers) / pixels)
    }
}

extension DeviceFrameCheck {
    // MARK: - Layout

    static func checkLayout(_ generator: inout SeededGenerator) {
        for _ in 0..<1000 {
            let size = randomSize(&generator)
            let kind = frames[Int.random(in: 0..<frames.count, using: &generator)]
            var settings = AnnotationBackgroundSettings()
            settings.deviceFrame = kind
            settings.cornerRadius = CGFloat.random(in: 0...0.1, using: &generator)
            settings.border.isEnabled = Bool.random(using: &generator)
            settings.padding = CGFloat.random(in: 0...0.4, using: &generator)
            let withBackground = Bool.random(using: &generator)
            settings.style = withBackground ? .solid(.blue) : .none
            let exact = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size)!.insets
            let insets = exact.wholePixels
            precondition(settings.requiresCanvasLayout && settings.hasRenderableContent, "a frame needs a canvas")

            let layout = AnnotationBackgroundLayout.make(contentSize: size, settings: settings)
            precondition(layout.imageRect.size == size && layout.contentScale == 1,
                         "\(kind) at \(size): the screenshot keeps its native size")
            precondition(abs(layout.cardRect.width - size.width - insets.horizontal) < 1e-9 * size.width
                         && abs(layout.cardRect.height - size.height - insets.vertical) < 1e-9 * size.height,
                         "\(kind) at \(size): the card is the screenshot plus whole-pixel room for the frame "
                         + "(a frame replaces the border)")
            precondition(abs(layout.imageRect.minX - layout.cardRect.minX - insets.left) < 1e-9
                         && abs(layout.imageRect.minY - layout.cardRect.minY - insets.top) < 1e-9,
                         "\(kind) at \(size): the screen sits at the frame's insets")
            if withBackground {
                let padding = min(size.width, size.height) * settings.padding
                precondition(abs(layout.canvasSize.width - layout.cardRect.width - padding * 2) < 1e-6,
                             "\(kind): padding surrounds the frame")
            } else {
                precondition(layout.padding == 0 && abs(layout.canvasSize.width - layout.cardRect.width) < 1e-9
                             && abs(layout.canvasSize.height - layout.cardRect.height) < 1e-9,
                             "\(kind): a frame alone grows the canvas by exactly the chrome")
            }

            precondition(insets.left >= exact.left && insets.left - exact.left < 1 && insets.top >= exact.top
                         && insets.top - exact.top < 1, "\(kind): the room is the frame rounded up to whole pixels")
            checkFixedCanvas(settings, kind: kind, size: size, insets: exact, generator: &generator)
        }
    }

    static func checkFixedCanvas(_ settings: AnnotationBackgroundSettings, kind: AnnotationDeviceFrame, size: CGSize,
                                 insets: AnnotationDeviceFrameInsets, generator: inout SeededGenerator) {
        var fixed = settings
        fixed.fixedCanvasSize = AnnotationCanvasSize(width: Int.random(in: 100...3000, using: &generator),
                                                     height: Int.random(in: 100...3000, using: &generator))
        let fitted = AnnotationBackgroundLayout.make(contentSize: size, settings: fixed)
        let scale = fitted.contentScale
        let scaledInsets = insets.scaled(by: scale)
        precondition(abs(fitted.imageRect.width - size.width * scale) < 1e-6 * size.width
                     && abs(fitted.imageRect.minX - fitted.cardRect.minX - scaledInsets.left) < 1e-6 * size.width
                     && abs(fitted.cardRect.maxY - fitted.imageRect.maxY - scaledInsets.bottom) < 1e-6 * size.width,
                     "\(kind): a fixed canvas scales the frame with the screenshot")
        precondition(fitted.cardRect.width <= fitted.canvasSize.width + 1e-6
                     && fitted.cardRect.height <= fitted.canvasSize.height + 1e-6,
                     "\(kind): Fit keeps the whole frame on the canvas")

        fixed.fixedCanvasSize?.scaling = .fill
        var unframed = fixed
        unframed.deviceFrame = .none
        precondition(fixed.effectiveDeviceFrame == .none, "Fill draws no frame, as it draws no border")
        let filled = AnnotationBackgroundLayout.make(contentSize: size, settings: fixed)
        let reference = AnnotationBackgroundLayout.make(contentSize: size, settings: unframed)
        precondition(filled.cardRect == reference.cardRect && filled.imageRect == reference.imageRect,
                     "Fill ignores the frame")
    }

    // MARK: - No frame

    /// Without a frame every gate reads exactly as before: the canvas, the
    /// render and the PNG fast path are decided by the same formulas, and the
    /// export cache key is unsalted.
    static func checkNoFrame(_ generator: inout SeededGenerator) {
        precondition(AnnotationBackgroundSettings().deviceFrame == .none, "new edits start without a frame")
        precondition(AnnotationDeviceFrame.none.cacheSalt.isEmpty, "no frame leaves the cache key alone")
        precondition(Set(frames.map(\.cacheSalt)).count == frames.count, "each frame salts the key differently")
        for _ in 0..<2000 {
            var settings = AnnotationBackgroundSettings()
            if Bool.random(using: &generator) { settings.style = .solid(.blue) }
            settings.border.isEnabled = Bool.random(using: &generator)
            settings.border.opacity = Bool.random(using: &generator) ? 0 : 1
            if Bool.random(using: &generator) { settings.camera.rollDegrees = 5 }
            if Int.random(in: 0...3, using: &generator) == 0 {
                settings.fixedCanvasSize = AnnotationCanvasSize(width: 800, height: 600)
            }
            settings.watermark.text = Bool.random(using: &generator) ? "Draft" : ""
            settings.progressiveBlur.isEnabled = Bool.random(using: &generator)
            precondition(settings.requiresCanvasLayout == (settings.usesCanvasLayout || settings.border.isVisible),
                         "no frame: requiresCanvasLayout is the original formula")
            precondition(settings.hasRenderableContent == (settings.isEnabled || settings.fixedCanvasSize != nil
                         || settings.camera.hasEffect || settings.progressiveBlur.isActive
                         || settings.border.isVisible || settings.watermark.isVisible),
                         "no frame: hasRenderableContent is the original formula")
            precondition(settings.deviceFrameMetrics(for: randomSize(&generator)) == nil, "no frame, no metrics")
        }
    }
}
