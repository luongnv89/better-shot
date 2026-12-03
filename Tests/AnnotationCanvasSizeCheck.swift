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

/// The image editor's ratio canvas before fixed sizes existed, kept verbatim
/// as the oracle that aspect-ratio layouts must still reproduce exactly.
enum LegacyLayout {
    struct Result: Equatable {
        let canvasSize: CGSize
        let cardRect: CGRect
        let imageRect: CGRect
        let padding: CGFloat
    }

    static func make(contentSize: CGSize, settings: AnnotationBackgroundSettings) -> Result {
        guard contentSize.width > 0, contentSize.height > 0 else {
            return Result(canvasSize: .zero, cardRect: .zero, imageRect: .zero, padding: 0)
        }
        let usesCanvasLayout = settings.style != .none
            || settings.camera.hasEffect
            || (settings.progressiveBlur.isActive && settings.progressiveBlur.edgeMode == .bleed)
        guard usesCanvasLayout || settings.border.isVisible else {
            let contentRect = CGRect(origin: .zero, size: contentSize)
            return Result(canvasSize: contentSize, cardRect: contentRect, imageRect: contentRect, padding: 0)
        }
        let alignment = settings.camera.hasEffect || !usesCanvasLayout ? .center : settings.alignment
        let shortestEdge = min(contentSize.width, contentSize.height)
        let borderThickness = settings.border.pixelThickness(for: contentSize)
        let cardSize = CGSize(width: contentSize.width + borderThickness * 2,
                              height: contentSize.height + borderThickness * 2)
        let padding = max(0, shortestEdge * (usesCanvasLayout ? settings.padding : 0))
        let paddingTop: CGFloat = alignment.sticksToTop ? 0 : padding
        let paddingBottom: CGFloat = alignment.sticksToBottom ? 0 : padding
        let paddingLeading: CGFloat = alignment.sticksToLeading ? 0 : padding
        let paddingTrailing: CGFloat = alignment.sticksToTrailing ? 0 : padding
        let minimumSize = CGSize(width: cardSize.width + paddingLeading + paddingTrailing,
                                 height: cardSize.height + paddingTop + paddingBottom)
        var canvasSize = minimumSize
        if usesCanvasLayout, let aspectRatio = settings.aspectRatio.value, aspectRatio > 0 {
            if minimumSize.width / minimumSize.height < aspectRatio {
                canvasSize = CGSize(width: minimumSize.height * aspectRatio, height: minimumSize.height)
            } else {
                canvasSize = CGSize(width: minimumSize.width, height: minimumSize.width / aspectRatio)
            }
        }
        let availableRect = CGRect(x: paddingLeading, y: paddingTop,
                                   width: canvasSize.width - paddingLeading - paddingTrailing,
                                   height: canvasSize.height - paddingTop - paddingBottom)
        let origin = CGPoint(
            x: availableRect.minX + max(0, availableRect.width - cardSize.width) * alignment.xFactor,
            y: availableRect.minY + max(0, availableRect.height - cardSize.height) * alignment.yFactor
        )
        let cardRect = CGRect(origin: origin, size: cardSize)
        return Result(canvasSize: canvasSize, cardRect: cardRect,
                      imageRect: cardRect.insetBy(dx: borderThickness, dy: borderThickness), padding: padding)
    }
}

/// Fixed pixel canvases (#2): App Store presets and custom sizes are exact,
/// Fit stays inside the padded canvas, Fill covers it, and aspect-ratio
/// layouts are unchanged.
@main
enum AnnotationCanvasSizeCheck {
    /// The eight App Store sizes, in order, as the issue lists them.
    struct SpecifiedPreset {
        let width: Int
        let height: Int
        let platform: String
    }

    static let specifiedPresets = [
        SpecifiedPreset(width: 1280, height: 800, platform: "macOS"),
        SpecifiedPreset(width: 1440, height: 900, platform: "macOS"),
        SpecifiedPreset(width: 2560, height: 1600, platform: "macOS"),
        SpecifiedPreset(width: 2880, height: 1800, platform: "macOS"),
        SpecifiedPreset(width: 1242, height: 2688, platform: "iPhone"),
        SpecifiedPreset(width: 2688, height: 1242, platform: "iPhone"),
        SpecifiedPreset(width: 1284, height: 2778, platform: "iPhone"),
        SpecifiedPreset(width: 2778, height: 1284, platform: "iPhone")
    ]
    static let tolerance: CGFloat = 1e-6

    static func main() {
        checkPresetTable()
        var generator = SeededGenerator(seed: 0x0002_CA75)
        checkClamping()
        checkTypedSizes()
        checkFillDropsBorder()
        checkFixedSizes(&generator)
        checkRatioLayoutsUnchanged(&generator)
        print("canvas sizes: 8 presets, clamping, typed sizes, borderless Fill, 3000 fixed and 3000 ratio layouts")
    }

    static func checkPresetTable() {
        let table = AnnotationCanvasSizePreset.allCases
        precondition(table.count == specifiedPresets.count, "expected 8 App Store presets, got \(table.count)")
        for (preset, expected) in zip(table, specifiedPresets) {
            precondition(preset.width == expected.width && preset.height == expected.height,
                         "\(preset) must be \(expected.width) × \(expected.height)")
            precondition(preset.platform.rawValue == expected.platform, "\(preset) belongs to \(expected.platform)")
            precondition(preset.size.preset == preset, "\(preset) must be recognized from its dimensions")
            precondition(preset.title == "\(expected.width) × \(expected.height)")
        }
        precondition(AnnotationCanvasSize(width: 1000, height: 1000).preset == nil, "custom sizes are not presets")
        precondition(AnnotationCanvasSize(width: 1280, height: 800, scaling: .fill).preset == .mac1280x800,
                     "Fill keeps the preset selected")
    }

    static func checkClamping() {
        let low = AnnotationCanvasSize(width: 0, height: -40)
        precondition(low.width == 1 && low.height == 1, "sizes below 1 px clamp to 1, got \(low)")
        let high = AnnotationCanvasSize(width: 8193, height: 100_000)
        precondition(high.width == 8192 && high.height == 8192, "sizes above 8192 px clamp to 8192, got \(high)")
        let edges = AnnotationCanvasSize(width: 1, height: 8192)
        precondition(edges.width == 1 && edges.height == 8192, "1 and 8192 are valid sides")
        for scaling in AnnotationCanvasScaling.allCases {
            var settings = AnnotationBackgroundSettings()
            settings.padding = 0.5
            settings.fixedCanvasSize = AnnotationCanvasSize(width: 1, height: 1, scaling: scaling)
            let content = CGSize(width: 3000, height: 17)
            let layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
            precondition(layout.canvasSize == CGSize(width: 1, height: 1))
            precondition(layout.contentScale.isFinite && layout.contentScale > 0,
                         "a 1 × 1 \(scaling) canvas needs a usable scale, got \(layout.contentScale)")
            precondition(layout.imageRect.width > 0 && layout.imageRect.height > 0)
        }
    }

    struct TypedCase {
        let width: String
        let height: String
        let expected: Result<AnnotationCanvasSize, AnnotationCanvasSize.EntryError>
    }

    /// Typed Custom Size text is accepted only inside 1...8192 and never clamped.
    static func checkTypedSizes() {
        let outOfRange = "Each side must be 1 to 8192 pixels."
        let notWholePixels = "Enter a whole number of pixels for each side."
        let cases: [TypedCase] = [
            TypedCase(width: "1", height: "8192", expected: .success(AnnotationCanvasSize(width: 1, height: 8192))),
            TypedCase(width: "8192", height: "1", expected: .success(AnnotationCanvasSize(width: 8192, height: 1))),
            TypedCase(width: "0333", height: "777", expected: .success(AnnotationCanvasSize(width: 333, height: 777))),
            TypedCase(width: "0", height: "800", expected: .failure(.outOfRange)),
            TypedCase(width: "1280", height: "0", expected: .failure(.outOfRange)),
            TypedCase(width: "8193", height: "800", expected: .failure(.outOfRange)),
            TypedCase(width: "1280", height: "99999", expected: .failure(.outOfRange)),
            TypedCase(width: "-5", height: "800", expected: .failure(.outOfRange)),
            TypedCase(width: "", height: "800", expected: .failure(.notWholePixels)),
            TypedCase(width: "1280", height: "", expected: .failure(.notWholePixels)),
            TypedCase(width: "12.5", height: "800", expected: .failure(.notWholePixels)),
            TypedCase(width: " 1280", height: "800", expected: .failure(.notWholePixels)),
            TypedCase(width: "١٢٨٠", height: "800", expected: .failure(.notWholePixels)),
            TypedCase(width: "1280px", height: "800", expected: .failure(.notWholePixels))
        ]
        for entry in cases {
            let parsed = AnnotationCanvasSize.parse(width: entry.width, height: entry.height)
            precondition(parsed == entry.expected,
                         "typed \(entry.width) × \(entry.height) gave \(parsed), expected \(entry.expected)")
        }
        precondition(AnnotationCanvasSize.EntryError.outOfRange.message == outOfRange)
        precondition(AnnotationCanvasSize.EntryError.notWholePixels.message == notWholePixels)
    }

    /// Fill covers the canvas with the screenshot itself, so a visible border
    /// has no ring; Fit keeps the ring at the border's scaled thickness.
    static func checkFillDropsBorder() {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.graphite)
        settings.border.isEnabled = true
        settings.border.thickness = 0.05
        let content = CGSize(width: 1920, height: 1080)
        let canvas = CGRect(x: 0, y: 0, width: 1280, height: 720)
        settings.fixedCanvasSize = AnnotationCanvasSize(width: 1280, height: 720, scaling: .fill)
        let filled = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        precondition(filled.imageRect == canvas && filled.cardRect == canvas,
                     "Fill must make the screenshot the whole canvas, got image \(filled.imageRect)")
        precondition(settings.screenshotBorderThickness(for: content) == 0, "Fill draws no border")

        settings.fixedCanvasSize?.scaling = .fit
        let fitted = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        // 5% of the 1080 px short side is a 54 px ring before scaling.
        let ring = fitted.imageRect.minX - fitted.cardRect.minX
        precondition(abs(ring - 54 * fitted.contentScale) < tolerance,
                     "Fit keeps a \(54 * fitted.contentScale) px ring, got \(ring)")
    }

    static func randomSettings(_ generator: inout SeededGenerator) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        if Bool.random(using: &generator) {
            settings.style = .solid(.graphite)
        }
        settings.padding = CGFloat.random(in: 0...0.5, using: &generator)
        settings.alignment = AnnotationBackgroundAlignment.allCases.randomElement(using: &generator)!
        settings.aspectRatio = AnnotationBackgroundAspectRatio.allCases.randomElement(using: &generator)!
        if Bool.random(using: &generator) {
            settings.border.isEnabled = true
            settings.border.thickness = CGFloat.random(in: 0...0.05, using: &generator)
        }
        switch Int.random(in: 0...3, using: &generator) {
        case 0: settings.camera.rollDegrees = CGFloat.random(in: 1...30, using: &generator)
        case 1:
            settings.progressiveBlur.isEnabled = true
            settings.progressiveBlur.edgeMode = Bool.random(using: &generator) ? .bleed : .clipped
        default: break
        }
        return settings
    }

    static func randomContentSize(_ generator: inout SeededGenerator) -> CGSize {
        CGSize(width: CGFloat(Int.random(in: 1...6000, using: &generator)),
               height: CGFloat(Int.random(in: 1...6000, using: &generator)))
    }

    static func checkFixedSizes(_ generator: inout SeededGenerator) {
        for index in 0..<3000 {
            var settings = randomSettings(&generator)
            let target: AnnotationCanvasSize
            if index < 160 {
                // Every preset with both scalings, then random custom sizes.
                let preset = AnnotationCanvasSizePreset.allCases[index % 8]
                target = AnnotationCanvasSize(width: preset.width, height: preset.height,
                                              scaling: index % 16 < 8 ? .fit : .fill)
            } else {
                target = AnnotationCanvasSize(width: Int.random(in: 1...8192, using: &generator),
                                              height: Int.random(in: 1...8192, using: &generator),
                                              scaling: Bool.random(using: &generator) ? .fit : .fill)
            }
            settings.fixedCanvasSize = target
            let content = randomContentSize(&generator)
            let layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
            let canvas = CGRect(origin: .zero, size: layout.canvasSize)
            precondition(layout.canvasSize == CGSize(width: target.width, height: target.height),
                         "canvas \(layout.canvasSize) must be exactly \(target.width) × \(target.height)")
            precondition(layout.contentScale.isFinite && layout.contentScale > 0)
            precondition(abs(layout.imageRect.width - content.width * layout.contentScale) < 1e-6 * content.width
                         && abs(layout.imageRect.height - content.height * layout.contentScale) < 1e-6 * content.height,
                         "the screenshot keeps its aspect ratio at one scale")
            switch target.scaling {
            case .fit:
                let alignment = settings.camera.hasEffect ? AnnotationBackgroundAlignment.center : settings.alignment
                let padding = layout.padding
                let leading = alignment.sticksToLeading ? 0 : padding
                let trailing = alignment.sticksToTrailing ? 0 : padding
                let top = alignment.sticksToTop ? 0 : padding
                let bottom = alignment.sticksToBottom ? 0 : padding
                let padded = CGRect(x: leading, y: top, width: canvas.width - leading - trailing,
                                    height: canvas.height - top - bottom)
                precondition(padded.insetBy(dx: -tolerance, dy: -tolerance).contains(layout.cardRect),
                             "Fit card \(layout.cardRect) must stay inside the padded canvas \(padded)")
                precondition(abs(layout.cardRect.width - padded.width) < 1e-6 * padded.width + tolerance
                             || abs(layout.cardRect.height - padded.height) < 1e-6 * padded.height + tolerance,
                             "Fit must use the full padded width or height")
                let ring = settings.border.pixelThickness(for: content) * layout.contentScale
                precondition(abs(layout.imageRect.minX - layout.cardRect.minX - ring) < 1e-6 * layout.cardRect.width
                             + tolerance, "Fit keeps the border ring")
            case .fill:
                precondition(layout.padding == 0, "Fill ignores padding")
                precondition(layout.imageRect.insetBy(dx: -tolerance, dy: -tolerance).contains(canvas),
                             "Fill screenshot \(layout.imageRect) must cover the canvas \(canvas)")
                precondition(layout.imageRect == layout.cardRect, "Fill draws no border ring")
            }
        }
    }

    static func checkRatioLayoutsUnchanged(_ generator: inout SeededGenerator) {
        for _ in 0..<3000 {
            let settings = randomSettings(&generator)
            precondition(settings.fixedCanvasSize == nil)
            let content = randomContentSize(&generator)
            let layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
            let legacy = LegacyLayout.make(contentSize: content, settings: settings)
            let current = LegacyLayout.Result(canvasSize: layout.canvasSize, cardRect: layout.cardRect,
                                              imageRect: layout.imageRect, padding: layout.padding)
            precondition(current == legacy, "ratio layout changed for \(content): \(current) vs \(legacy)")
            precondition(layout.contentScale == 1, "ratio canvases keep native-size screenshots")
        }
    }
}
