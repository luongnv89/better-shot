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

/// Free X/Y image offset (#3): a zero offset reproduces the alignment-only
/// layout exactly on ratio and fixed-size canvases, an offset moves the card
/// inside the canvas without resizing anything, it is gated like alignment,
/// corners follow the moved card, and the editor history undoes offset steps
/// in order with shape and image steps, one step per slider drag.
@main
enum ImageOffsetCheck {
    static func main() {
        var generator = SeededGenerator(seed: 0x1A6E_0FF5)
        let zeroCases = checkZeroOffsetMatchesAlignmentLayout(&generator)
        let offsetCases = checkOffsetStaysInsideCanvas(&generator)
        checkDefaultCanvasMoves()
        checkGating()
        checkCorners()
        let historyCases = checkHistory(&generator)
        print("image offset: \(zeroCases) zero-offset layouts, \(offsetCases) offset layouts, "
              + "\(historyCases) history runs")
    }

    // MARK: - Layout

    static func randomSettings(_ generator: inout SeededGenerator) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = Bool.random(using: &generator) ? .solid(.blue) : .none
        settings.padding = CGFloat.random(in: 0...0.45, using: &generator)
        settings.alignment = AnnotationBackgroundAlignment.allCases.randomElement(using: &generator)!
        settings.aspectRatio = AnnotationBackgroundAspectRatio.allCases.randomElement(using: &generator)!
        settings.border.isEnabled = Bool.random(using: &generator)
        settings.border.thickness = CGFloat.random(in: 0...0.05, using: &generator)
        if Int.random(in: 0...2, using: &generator) == 0 {
            settings.fixedCanvasSize = AnnotationCanvasSize(
                width: Int.random(in: 1...4000, using: &generator),
                height: Int.random(in: 1...4000, using: &generator),
                scaling: Bool.random(using: &generator) ? .fit : .fill
            )
        }
        return settings
    }

    static func randomContent(_ generator: inout SeededGenerator) -> CGSize {
        CGSize(width: CGFloat(Int.random(in: 1...4000, using: &generator)),
               height: CGFloat(Int.random(in: 1...4000, using: &generator)))
    }

    static func checkZeroOffsetMatchesAlignmentLayout(_ generator: inout SeededGenerator) -> Int {
        var cases = 0
        for _ in 0..<400 {
            var settings = randomSettings(&generator)
            let content = randomContent(&generator)
            for alignment in AnnotationBackgroundAlignment.allCases {
                settings.alignment = alignment
                let layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
                let reference = Reference.cardRect(contentSize: content, settings: settings)
                precondition(layout.cardRect == reference,
                             "zero offset moved the \(alignment) card: \(layout.cardRect) vs \(reference)")
                let multipliers = layout.cornerRadiusMultipliers(for: settings)
                let expected = settings.effectiveCanvasAlignment.cornerMultipliers
                precondition(multipliers == expected, "zero offset changed the \(alignment) corners")
                cases += 1
            }
        }
        return cases
    }

    static func checkOffsetStaysInsideCanvas(_ generator: inout SeededGenerator) -> Int {
        var cases = 0
        for _ in 0..<3000 {
            var settings = randomSettings(&generator)
            settings.style = .solid(.blue)
            let content = randomContent(&generator)
            let aligned = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
            settings.imageOffset.x = CGFloat.random(in: -1.5...1.5, using: &generator)
            settings.imageOffset.y = CGFloat.random(in: -1.5...1.5, using: &generator)
            let layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
            precondition(layout.canvasSize == aligned.canvasSize && layout.cardRect.size == aligned.cardRect.size
                         && layout.contentScale == aligned.contentScale,
                         "an offset must only move the card")
            let card = layout.cardRect
            let canvas = layout.canvasSize
            if settings.fixedCanvasSize?.scaling == .fill {
                precondition(card.minX <= 0.001 && card.minY <= 0.001
                             && card.maxX >= canvas.width - 0.001 && card.maxY >= canvas.height - 0.001,
                             "a Fill card must keep covering the canvas, got \(card) on \(canvas)")
            } else {
                precondition(card.minX >= -0.001 && card.minY >= -0.001
                             && card.maxX <= canvas.width + 0.001 && card.maxY <= canvas.height + 0.001,
                             "the card must stay inside the canvas, got \(card) on \(canvas)")
            }
            // ±100% reaches the canvas edges from every alignment, and a Fill card's far side.
            var extreme = settings
            extreme.imageOffset = CGPoint(x: -1, y: 1)
            let extremeCard = AnnotationBackgroundLayout.make(contentSize: content, settings: extreme).cardRect
            precondition(abs(extremeCard.minX - min(0, canvas.width - card.width)) <= 0.5
                         && abs(extremeCard.minY - max(0, canvas.height - card.height)) <= 0.5,
                         "±100% must reach the edges, got \(extremeCard) on \(canvas)")
            // A larger offset never moves the card the other way.
            var further = settings
            further.imageOffset.x = min(1, settings.imageOffset.x + 0.25)
            further.imageOffset.y = min(1, settings.imageOffset.y + 0.25)
            let furtherCard = AnnotationBackgroundLayout.make(contentSize: content, settings: further).cardRect
            precondition(furtherCard.minX >= card.minX && furtherCard.minY >= card.minY,
                         "offset must move the card monotonically")
            cases += 1
        }
        return cases
    }

    /// The default editor setup: a fill, Auto ratio, centered, 8% padding.
    static func checkDefaultCanvasMoves() {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.blue)
        let content = CGSize(width: 1600, height: 1000)
        let centered = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        settings.imageOffset.x = -1
        settings.imageOffset.y = 1
        let moved = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        precondition(moved.cardRect.minX == 0, "-100% X must reach the left edge, got \(moved.cardRect)")
        precondition(moved.cardRect.maxY == moved.canvasSize.height, "+100% Y must reach the bottom edge")
        precondition(moved.cardRect.minX < centered.cardRect.minX && moved.cardRect.minY > centered.cardRect.minY)
        settings.imageOffset.x = 0.25
        settings.imageOffset.y = 0
        let quarter = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        // 8% of 1000 px padding on each side leaves 80 px to the right edge; a quarter of it is 20 px.
        precondition(quarter.cardRect.minX == centered.cardRect.minX + 20
                     && quarter.cardRect.minY == centered.cardRect.minY,
                     "+25% X must move the card a quarter of the free space, got \(quarter.cardRect)")

        // A fixed Fill canvas pans the part of the screenshot that shows.
        settings.fixedCanvasSize = AnnotationCanvasSize(width: 1000, height: 1000, scaling: .fill)
        settings.imageOffset.x = 0
        let filled = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        settings.imageOffset.x = -1
        let panned = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        precondition(filled.cardRect.minX == -300 && panned.cardRect.minX == -600
                     && panned.cardRect.maxX == 1000,
                     "Fill offset must pan within the screenshot, got \(filled.cardRect) and \(panned.cardRect)")
    }

    static func checkGating() {
        let content = CGSize(width: 800, height: 600)
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.blue)
        settings.imageOffset.x = 0.6
        settings.imageOffset.y = -0.4
        settings.camera.rollDegrees = 12
        precondition(settings.effectiveImageOffset == .zero, "camera effects replace the offset, as they do alignment")
        var reset = settings
        reset.imageOffset = .zero
        precondition(AnnotationBackgroundLayout.make(contentSize: content, settings: settings).cardRect
                     == AnnotationBackgroundLayout.make(contentSize: content, settings: reset).cardRect)
        settings.camera = AnnotationCameraSettings()
        settings.style = .none
        settings.border.isEnabled = true
        precondition(settings.effectiveImageOffset == .zero, "a border-only canvas has no space to offset into")
        settings.style = .solid(.blue)
        precondition(settings.effectiveImageOffset == CGPoint(x: 0.6, y: -0.4))
    }

    static func checkCorners() {
        let content = CGSize(width: 800, height: 600)
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.blue)
        settings.aspectRatio = .square
        settings.alignment = .topLeading
        settings.imageOffset.x = 0.5
        var layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        precondition(layout.cornerRadiusMultipliers(for: settings) == corners((0, 0), (1, 1)),
                     "moved off the left edge, only the top corners stay square")
        settings.imageOffset.y = 0.5
        layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        precondition(layout.cornerRadiusMultipliers(for: settings) == corners((1, 1), (1, 1)),
                     "a floating card rounds every corner")
        settings.alignment = .center
        settings.imageOffset.x = -1
        settings.imageOffset.y = -1
        layout = AnnotationBackgroundLayout.make(contentSize: content, settings: settings)
        precondition(layout.cardRect.minX == 0 && layout.cardRect.minY == 0)
        precondition(layout.cornerRadiusMultipliers(for: settings) == corners((1, 1), (1, 1)),
                     "offset alone never squares corners; only alignment does")
    }

    static func corners(_ top: (CGFloat, CGFloat), _ bottom: (CGFloat, CGFloat)) -> AnnotationCornerMultipliers {
        AnnotationCornerMultipliers(topLeft: top.0, topRight: top.1, bottomLeft: bottom.0, bottomRight: bottom.1)
    }

    // MARK: - History

    /// One drag is one step; a drag back to its start, or an end without a
    /// begin, records nothing.
    static func checkDragSteps() {
        var history = AnnotationEditorHistory()
        precondition(!history.canUndo && !history.canRedo)
        history.beginOffsetDrag(at: .zero)
        for tick in 1...12 {
            precondition(!history.offsetChanged(from: CGPoint(x: CGFloat(tick - 1) / 20, y: 0),
                                                to: CGPoint(x: CGFloat(tick) / 20, y: 0)),
                         "a drag tick must not be its own step")
        }
        precondition(history.endOffsetDrag(at: CGPoint(x: 0.6, y: 0)))
        precondition(history.undoSteps == [.imageOffset(.zero)], "one drag, one step")
        history.beginOffsetDrag(at: CGPoint(x: 0.6, y: 0))
        precondition(!history.endOffsetDrag(at: CGPoint(x: 0.6, y: 0)), "a drag back to the start records nothing")
        precondition(!history.endOffsetDrag(at: CGPoint(x: 0.9, y: 0)), "an end without a begin records nothing")
    }

    /// Random interleavings: every edit is exactly one step, and undo and redo
    /// meet them in reverse order.
    static func checkHistory(_ generator: inout SeededGenerator) -> Int {
        checkDragSteps()
        for _ in 0..<500 {
            var editor = HistorySimulation()
            for _ in 0..<Int.random(in: 1...30, using: &generator) {
                let value = { (generator: inout SeededGenerator) in
                    CGFloat(Int.random(in: -10...10, using: &generator)) / 10
                }
                switch Int.random(in: 0...4, using: &generator) {
                case 0: editor.addShape()
                case 1: editor.setOffset(CGPoint(x: value(&generator), y: editor.offset.y))
                case 2:
                    let ticks = (0..<Int.random(in: 1...8, using: &generator)).map { _ in
                        CGPoint(x: editor.offset.x, y: value(&generator))
                    }
                    editor.drag(through: ticks)
                case 3: editor.undo()
                default: editor.redo()
                }
                precondition(editor.history.undoSteps.count == editor.made.count
                             && editor.history.redoSteps.count == editor.undone.count,
                             "the journal must hold exactly one step per edit")
            }
        }
        return 500
    }
}

/// A simple editor: shape steps and offset steps through the journal,
/// with the expected edit list kept alongside.
struct HistorySimulation {
    var history = AnnotationEditorHistory()
    var offset = CGPoint.zero
    var shapes = 0
    var made: [String] = []
    var undone: [String] = []

    mutating func addShape() {
        shapes += 1
        history.record(.shapes)
        made.append("s\(shapes)")
        undone.removeAll()
    }

    mutating func setOffset(_ next: CGPoint) {
        if history.offsetChanged(from: offset, to: next) {
            made.append("o\(offset)->\(next)")
            undone.removeAll()
        }
        offset = next
    }

    mutating func drag(through values: [CGPoint]) {
        let start = offset
        history.beginOffsetDrag(at: offset)
        for next in values {
            precondition(!history.offsetChanged(from: offset, to: next), "a drag tick must be held")
            offset = next
        }
        if history.endOffsetDrag(at: offset) {
            made.append("o\(start)->\(offset)")
            undone.removeAll()
        }
    }

    mutating func undo() {
        guard let step = history.popUndo() else { return }
        let last = made.removeLast()
        precondition(last.hasPrefix(step == .shapes ? "s" : "o"), "undo order broke: \(step) for \(last)")
        if case .imageOffset(let previous) = step {
            history.pushRedo(.imageOffset(offset))
            offset = previous
        } else {
            history.pushRedo(step)
        }
        undone.append(last)
    }

    mutating func redo() {
        guard let step = history.popRedo() else { return }
        let next = undone.removeLast()
        precondition(next.hasPrefix(step == .shapes ? "s" : "o"), "redo order broke: \(step) for \(next)")
        if case .imageOffset(let target) = step {
            history.pushUndo(.imageOffset(offset))
            offset = target
        } else {
            history.pushUndo(step)
        }
        made.append(next)
    }
}

/// The alignment-only placement as it was before offsets, kept verbatim
/// (minus the result type) so a zero offset is checked against it.
enum Reference {
    static func cardRect(contentSize: CGSize, settings: AnnotationBackgroundSettings) -> CGRect {
        if let target = settings.fixedCanvasSize {
            return fixedCardRect(contentSize: contentSize, target: target, settings: settings)
        }
        guard settings.requiresCanvasLayout else { return CGRect(origin: .zero, size: contentSize) }
        let alignment = settings.effectiveCanvasAlignment
        let shortestEdge = min(contentSize.width, contentSize.height)
        let borderThickness = settings.border.pixelThickness(for: contentSize)
        let cardSize = CGSize(width: contentSize.width + borderThickness * 2,
                              height: contentSize.height + borderThickness * 2)
        let normalizedPadding: CGFloat = settings.usesCanvasLayout ? settings.padding : 0
        let padding = max(0, shortestEdge * normalizedPadding)
        let paddingTop: CGFloat = alignment.sticksToTop ? 0 : padding
        let paddingBottom: CGFloat = alignment.sticksToBottom ? 0 : padding
        let paddingLeading: CGFloat = alignment.sticksToLeading ? 0 : padding
        let paddingTrailing: CGFloat = alignment.sticksToTrailing ? 0 : padding
        let minimumSize = CGSize(width: cardSize.width + paddingLeading + paddingTrailing,
                                 height: cardSize.height + paddingTop + paddingBottom)
        let canvasSize = expandedSize(minimumSize,
                                      aspectRatio: settings.usesCanvasLayout ? settings.aspectRatio.value : nil)
        let availableRect = CGRect(x: paddingLeading, y: paddingTop,
                                   width: canvasSize.width - paddingLeading - paddingTrailing,
                                   height: canvasSize.height - paddingTop - paddingBottom)
        let origin = CGPoint(
            x: availableRect.minX + max(0, availableRect.width - cardSize.width) * alignment.xFactor,
            y: availableRect.minY + max(0, availableRect.height - cardSize.height) * alignment.yFactor
        )
        return CGRect(origin: origin, size: cardSize)
    }

    static func fixedCardRect(contentSize: CGSize, target: AnnotationCanvasSize,
                              settings: AnnotationBackgroundSettings) -> CGRect {
        let canvasSize = target.cgSize
        let alignment = settings.effectiveCanvasAlignment
        let borderThickness = settings.screenshotBorderThickness(for: contentSize)
        let cardSize = CGSize(width: contentSize.width + borderThickness * 2,
                              height: contentSize.height + borderThickness * 2)
        let availableRect: CGRect
        switch target.scaling {
        case .fit:
            let shortestEdge = min(canvasSize.width, canvasSize.height)
            let padding = min(max(0, shortestEdge * settings.padding), (shortestEdge - 1) / 2)
            let paddingTop: CGFloat = alignment.sticksToTop ? 0 : padding
            let paddingBottom: CGFloat = alignment.sticksToBottom ? 0 : padding
            let paddingLeading: CGFloat = alignment.sticksToLeading ? 0 : padding
            let paddingTrailing: CGFloat = alignment.sticksToTrailing ? 0 : padding
            availableRect = CGRect(x: paddingLeading, y: paddingTop,
                                   width: canvasSize.width - paddingLeading - paddingTrailing,
                                   height: canvasSize.height - paddingTop - paddingBottom)
        case .fill:
            availableRect = CGRect(origin: .zero, size: canvasSize)
        }
        let widthScale = availableRect.width / cardSize.width
        let heightScale = availableRect.height / cardSize.height
        let scale = target.scaling == .fit ? min(widthScale, heightScale) : max(widthScale, heightScale)
        let scaled = CGSize(width: cardSize.width * scale, height: cardSize.height * scale)
        return CGRect(
            origin: CGPoint(
                x: alignedOrigin(availableRect.minX, slack: availableRect.width - scaled.width,
                                 factor: alignment.xFactor),
                y: alignedOrigin(availableRect.minY, slack: availableRect.height - scaled.height,
                                 factor: alignment.yFactor)
            ),
            size: scaled
        )
    }

    static func alignedOrigin(_ minimum: CGFloat, slack: CGFloat, factor: CGFloat) -> CGFloat {
        let lower = minimum + min(0, slack)
        let upper = minimum + max(0, slack)
        return min(max((minimum + slack * factor).rounded(), lower), upper)
    }

    static func expandedSize(_ size: CGSize, aspectRatio: CGFloat?) -> CGSize {
        guard let aspectRatio, aspectRatio > 0, size.width > 0, size.height > 0 else { return size }
        let currentRatio = size.width / size.height
        if currentRatio < aspectRatio {
            return CGSize(width: size.height * aspectRatio, height: size.height)
        }
        return CGSize(width: size.width, height: size.width / aspectRatio)
    }
}
