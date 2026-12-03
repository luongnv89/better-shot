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

/// The device-frame picker's model (#8): MacBook display padding opens equal
/// room on every side of the screenshot without moving or resizing it, only
/// the MacBook takes it, padding 0 is exactly the #7 frame, the lid's opening
/// holds the screenshot with concentric corners, the layout grows by the
/// padding in whole pixels, the display shows the background only when there
/// is one, and frame choices and padding drags are undo steps of their own.
@main
enum DeviceFramePickerCheck {
    static let frames = AnnotationDeviceFrame.allCases.filter(\.isVisible)

    static func main() {
        var generator = SeededGenerator(seed: 0x0008_F7A3)
        checkPaddingMetrics(&generator)
        checkDisplayGeometry(&generator)
        checkLayout(&generator)
        checkSettings()
        checkHistory()
        print("device frame picker: 2000 sizes x 3 frames keep the #7 frame at padding 0, only the MacBook takes "
              + "padding, the display holds the screenshot 1:1 with concentric corners, layouts grow in whole "
              + "pixels, the display background follows the fill, frame edits are ordered undo steps")
    }

    static func randomSize(_ generator: inout SeededGenerator) -> CGSize {
        CGSize(width: CGFloat(Int.random(in: 1...4000, using: &generator)),
               height: CGFloat(Int.random(in: 1...4000, using: &generator)))
    }

    static func contains(_ outer: CGRect, _ inner: CGRect, tolerance: CGFloat = 1e-6) -> Bool {
        outer.insetBy(dx: -tolerance, dy: -tolerance).contains(inner)
    }

    // MARK: - Metrics

    static func checkPaddingMetrics(_ generator: inout SeededGenerator) {
        let range = AnnotationDeviceFrameDisplay.paddingRange
        precondition(AnnotationDeviceFrameDisplay.clampedPadding(.nan) == 0, "unreadable padding is none")
        precondition(AnnotationDeviceFrameDisplay.clampedPadding(.infinity) == 0, "infinite padding is none")
        precondition(AnnotationDeviceFrameDisplay.clampedPadding(-1) == range.lowerBound)
        precondition(AnnotationDeviceFrameDisplay.clampedPadding(9) == range.upperBound)
        for _ in 0..<2000 {
            let size = randomSize(&generator)
            let padding = CGFloat.random(in: 0.001...range.upperBound, using: &generator)
            for kind in frames {
                let plain = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size)!
                let zero = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size, displayPadding: 0)!
                precondition(zero == plain && zero.display == 0, "\(kind): padding 0 is the #7 frame")
                let padded = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size, displayPadding: padding)!
                guard kind == .macBook else {
                    precondition(padded == plain, "\(kind) has no display padding")
                    continue
                }
                let room = plain.unit * padding
                precondition(padded.display == room, "padding is a share of the unit")
                let grown = padded.insets, base = plain.insets
                for (with, without) in [(grown.top, base.top), (grown.left, base.left),
                                        (grown.bottom, base.bottom), (grown.right, base.right)] {
                    precondition(abs(with - without - room) <= 1e-9 * max(1, with),
                                 "every MacBook inset grows by the padding at \(size)")
                }
                // Proportional, so a downscaled preview gets the same padded frame.
                let scaled = padded.scaled(by: 0.5)
                precondition(abs(scaled.display - room / 2) <= 1e-9 * max(1, room), "padding scales with the frame")
                let huge = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size, displayPadding: 5)!
                precondition(huge.display == plain.unit * range.upperBound, "padding clamps to its range")
            }
        }
    }

    // MARK: - Geometry

    static func checkDisplayGeometry(_ generator: inout SeededGenerator) {
        for _ in 0..<2000 {
            let size = randomSize(&generator)
            let padding = CGFloat.random(in: 0...AnnotationDeviceFrameDisplay.paddingRange.upperBound,
                                         using: &generator)
            let metrics = AnnotationDeviceFrameMetrics(kind: .macBook, contentSize: size, displayPadding: padding)!
            let screen = CGRect(origin: CGPoint(x: 37, y: 11), size: size)
            let geometry = AnnotationDeviceFrameGeometry(metrics: metrics, screenRect: screen)
            precondition(geometry.screenRect == screen, "the screenshot keeps its place and size")
            let display = geometry.displayRect
            let room = metrics.display
            precondition(abs(display.minX - (screen.minX - room)) < 1e-6
                         && abs(display.maxY - (screen.maxY + room)) < 1e-6,
                         "the display is the screenshot grown by the padding")
            precondition(contains(geometry.lidRect, display), "the lid holds the display")
            precondition(abs(geometry.lidRect.minX - (display.minX - metrics.bezel)) < 1e-6, "an even bezel")
            precondition(contains(geometry.frameRect, geometry.lidRect)
                         && contains(geometry.frameRect, geometry.baseRect), "the parts stay inside the frame")
            precondition(abs(geometry.frameRect.height - (screen.height + metrics.insets.vertical)) < 1e-6,
                         "the frame is the insets around the screenshot")
            let displayRadii = geometry.displayRadii, screenRadii = geometry.screenRadii
            precondition(screenRadii.top <= displayRadii.top && screenRadii.top >= 0, "screen corners stay inside")
            if padding == 0 {
                precondition(display == screen && screenRadii == displayRadii, "no padding, no room")
            } else {
                precondition(screenRadii.top == max(0, displayRadii.top - room), "concentric corners")
            }
            let box = geometry.displayPath.boundingBox
            precondition(abs(box.width - display.width) < 1e-6 && abs(box.height - display.height) < 1e-6,
                         "the display path covers the opening")
        }
        // Other frames have no opening of their own.
        for kind in [AnnotationDeviceFrame.iPhone, .terminal] {
            let size = CGSize(width: 400, height: 300)
            let metrics = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size, displayPadding: 0.1)!
            let geometry = AnnotationDeviceFrameGeometry(metrics: metrics,
                                                         screenRect: CGRect(origin: .zero, size: size))
            precondition(geometry.displayRect == geometry.screenRect, "\(kind) shows the screenshot edge to edge")
        }
    }

    // MARK: - Layout

    static func settings(_ kind: AnnotationDeviceFrame, padding: CGFloat = 0) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.deviceFrame = kind
        settings.deviceFrameDisplay.padding = padding
        return settings
    }

    static func checkLayout(_ generator: inout SeededGenerator) {
        for _ in 0..<600 {
            let size = CGSize(width: CGFloat(Int.random(in: 40...3000, using: &generator)),
                              height: CGFloat(Int.random(in: 40...3000, using: &generator)))
            let padding = CGFloat.random(in: 0.01...0.2, using: &generator)
            for kind in frames {
                let plain = AnnotationBackgroundLayout.make(contentSize: size, settings: settings(kind))
                let padded = AnnotationBackgroundLayout.make(contentSize: size,
                                                             settings: settings(kind, padding: padding))
                guard kind == .macBook else {
                    precondition(padded.canvasSize == plain.canvasSize, "\(kind) ignores display padding")
                    continue
                }
                let metrics = AnnotationDeviceFrameMetrics(kind: kind, contentSize: size, displayPadding: padding)!
                let room = metrics.insets.wholePixels
                precondition(padded.canvasSize.width == size.width + room.horizontal
                             && padded.canvasSize.height == size.height + room.vertical,
                             "the canvas holds the padded frame in whole pixels at \(size)")
                precondition(padded.imageRect.size == size, "padding never resizes the screenshot")
                precondition(padded.canvasSize.width >= plain.canvasSize.width + 2 * metrics.display - 2,
                             "the padding adds room on both sides")
            }
        }
        // A Fill canvas draws no frame, padding included.
        var fill = settings(.macBook, padding: 0.15)
        fill.fixedCanvasSize = AnnotationCanvasSize(width: 1200, height: 800, scaling: .fill)
        precondition(fill.deviceFrameMetrics(for: CGSize(width: 600, height: 400)) == nil, "Fill shows no frame")
    }

    // MARK: - Settings

    static func checkSettings() {
        var settings = settings(.macBook, padding: 0.1)
        settings.deviceFrameDisplay.reusesBackground = true
        precondition(!settings.showsBackgroundInDisplay, "no background, nothing to show in the display")
        settings.style = .solid(AnnotationBackgroundColor("grey", title: "Grey", red: 0.5, green: 0.5, blue: 0.5))
        precondition(settings.showsBackgroundInDisplay, "a background shows in the MacBook display")
        for kind in [AnnotationDeviceFrame.none, .iPhone, .terminal] {
            var other = settings
            other.deviceFrame = kind
            precondition(!other.showsBackgroundInDisplay, "\(kind) has no display to fill")
        }
        var off = settings
        off.deviceFrameDisplay.reusesBackground = false
        precondition(!off.showsBackgroundInDisplay, "the toggle turns it off")
        var fill = settings
        fill.fixedCanvasSize = AnnotationCanvasSize(width: 900, height: 600, scaling: .fill)
        precondition(!fill.showsBackgroundInDisplay, "a Fill canvas draws no frame")

        let selection = AnnotationDeviceFrameSelection(
            kind: .terminal, display: AnnotationDeviceFrameDisplay(padding: 0.05, reusesBackground: true))
        var target = AnnotationBackgroundSettings()
        target.deviceFrameSelection = selection
        precondition(target.deviceFrame == .terminal && target.deviceFrameDisplay == selection.display
                     && target.deviceFrameSelection == selection, "the selection round-trips")
    }

    // MARK: - History

    static func checkHistory() {
        typealias Step = AnnotationEditorHistory.Step
        let none = AnnotationDeviceFrameSelection()
        let phone = AnnotationDeviceFrameSelection(kind: .iPhone)
        let laptop = AnnotationDeviceFrameSelection(kind: .macBook)
        var padded = laptop
        padded.display.padding = 0.12

        var history = AnnotationEditorHistory()
        precondition(history.valueChanged(from: .deviceFrame(none), to: .deviceFrame(phone)), "a pick is a step")
        precondition(!history.valueChanged(from: .deviceFrame(phone), to: .deviceFrame(phone)), "no change, no step")
        history.record(.shapes)
        precondition(history.valueChanged(from: .deviceFrame(phone), to: .deviceFrame(laptop)))

        // A padding drag is one step, however many values it passes through.
        history.beginDrag(from: .deviceFrame(laptop))
        for tick in 1...10 {
            var value = laptop
            value.display.padding = CGFloat(tick) / 100
            precondition(!history.valueChanged(from: .deviceFrame(laptop), to: .deviceFrame(value)),
                         "values during a drag wait for its end")
        }
        precondition(!history.endDrag(at: .backgroundNoise(0.3)), "a noise end must not close a frame drag")
        precondition(history.endDrag(at: .deviceFrame(padded)), "the drag records one step")
        history.beginDrag(from: .deviceFrame(padded))
        precondition(!history.endDrag(at: .deviceFrame(padded)), "a drag back to its start records nothing")

        let expected: [Step] = [.deviceFrame(none), .shapes, .deviceFrame(phone), .deviceFrame(laptop)]
        precondition(history.undoSteps == expected, "frame steps keep their order with other edits")
        precondition(Step.deviceFrame(none).isSameValue(as: .deviceFrame(padded)))
        precondition(!Step.deviceFrame(none).isSameValue(as: .backgroundNoise(0)))
        precondition(!Step.deviceFrame(none).isSameValue(as: .imageOffset(.zero)))
    }
}
