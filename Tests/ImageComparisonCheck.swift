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

/// Side-by-side and stacked two-image layouts (#9): the arrangement clamps on
/// every path in, orientation and swap never touch image 2, a sidecar stores
/// only a committed companion file and never a comparison without image 2,
/// both orientations place the photos on whole pixels with the split and gap
/// asked for, swap moves the screenshot's slot (its annotations follow it),
/// device frames and Fill give way to the pair, a layout without a comparison
/// is unchanged, and comparison edits undo one step per change or drag.
///
/// Three wrong moves do not compile, which is the point of the types:
/// `StoredComparison(geometry:secondImage:)` takes only a `CommittedSecondImage`,
/// so a `StagedSecondImage` (a picked URL) cannot reach the sidecar; it has no
/// initializer without `secondImage`, so a stored comparison always has image 2;
/// and `ComparisonGeometry`'s fields are `private(set)`, so
/// `geometry.splitRatio = 0.95` cannot bypass the clamp. The runtime half of
/// each rule is checked below.
@main
enum ImageComparisonCheck {
    static func main() throws {
        checkClamping()
        try checkDecoding()
        try checkStoredComparisonNeedsCommittedImage2()
        try checkCompanionPaths()
        checkTransitionsKeepImage2()
        checkSideBySide()
        checkStacked()
        checkSplitAndGap()
        checkFixedCanvas()
        checkLargePairStaysWithinBudget()
        checkFrameAndFillGiveWay()
        var generator = SeededGenerator(seed: 0x0009_C0DE)
        let unchanged = checkNoComparisonIsUnchanged(&generator)
        let placed = checkWholePixelsInsideCanvas(&generator)
        checkHistory()
        checkImageSources()
        print("image comparison: clamping, sidecar rules, \(placed) comparison layouts on whole pixels, "
              + "\(unchanged) layouts unchanged without a comparison, undo steps, image 2 sources")
    }

    // MARK: - Geometry

    static func checkClamping() {
        let low = ComparisonGeometry(splitRatio: 0.05, gap: -1)
        precondition(low.splitRatio == 0.2 && low.gap == 0, "split clamps to 20% and gap to 0%")
        let high = ComparisonGeometry(splitRatio: 0.95, gap: 0.5)
        precondition(high.splitRatio == 0.8 && high.gap == 0.2, "split clamps to 80% and gap to 20%")
        let unreadable = ComparisonGeometry(splitRatio: .nan, gap: .infinity)
        precondition(unreadable.splitRatio == 0.5 && unreadable.gap == 0.04, "non-finite values take the defaults")
        let edited = ComparisonGeometry().with(splitRatio: 2).with(gap: -0.3)
        precondition(edited.splitRatio == 0.8 && edited.gap == 0, "transitions clamp too")
        let kept = ComparisonGeometry(splitRatio: 0.35, gap: 0.1)
        precondition(kept.splitRatio == 0.35 && kept.gap == 0.1, "values in range are kept exactly")
        precondition(ComparisonGeometry() == ComparisonGeometry(orientation: .sideBySide, splitRatio: 0.5,
                                                                gap: 0.04, swapped: false),
                     "a new layout is side by side, half and half, with a 4% gap")
    }

    static func checkDecoding() throws {
        func decode(_ json: String) throws -> ComparisonGeometry {
            try JSONDecoder().decode(ComparisonGeometry.self, from: Data(json.utf8))
        }
        let wild = try decode(#"{"orientation":"stacked","splitRatio":5,"gap":-3,"swapped":true}"#)
        precondition(wild == ComparisonGeometry(orientation: .stacked, splitRatio: 0.8, gap: 0, swapped: true),
                     "decoded values clamp")
        let damaged = try decode(#"{"orientation":"diagonal","splitRatio":"wide","gap":null}"#)
        precondition(damaged == ComparisonGeometry(), "unknown or unreadable values load as the defaults")

        let geometry = ComparisonGeometry(orientation: .stacked, splitRatio: 0.3, gap: 0.12, swapped: true)
        let data = try JSONEncoder().encode(geometry)
        let decoded = try JSONDecoder().decode(ComparisonGeometry.self, from: data)
        precondition(decoded == geometry, "geometry round-trips")
        let keys = Set((try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]).keys)
        precondition(keys == ["orientation", "splitRatio", "gap", "swapped"], "geometry stores four keys, got \(keys)")
    }

    static func checkStoredComparisonNeedsCommittedImage2() throws {
        let display = URL(fileURLWithPath: "/History/BetterShot_1.png")
        let stored = StoredComparison(geometry: ComparisonGeometry(splitRatio: 0.6),
                                      secondImage: .companion(forDisplay: display))
        let data = try JSONEncoder().encode(stored)
        let decoded = try JSONDecoder().decode(StoredComparison.self, from: data)
        precondition(decoded == stored, "a comparison round-trips")
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let image = json["secondImage"] as? [String: Any] ?? [:]
        precondition(Set(json.keys) == ["geometry", "secondImage"]
                     && image as? [String: String] == ["companionFileName": "BetterShot_1.png.second.png"],
                     "the sidecar names only the companion file, never a picked path: \(json)")

        let geometryOnly = #"{"geometry":{"orientation":"stacked","splitRatio":0.5,"gap":0.04,"swapped":false}}"#
        var rejected = false
        do {
            _ = try JSONDecoder().decode(StoredComparison.self, from: Data(geometryOnly.utf8))
        } catch DecodingError.keyNotFound(let key, _) {
            rejected = key.stringValue == "secondImage"
        }
        precondition(rejected, "a stored comparison without image 2 does not decode")
    }

    static func checkCompanionPaths() throws {
        let display = URL(fileURLWithPath: "/History/Shot ✓ \"quoted\".jpg")
        let committed = CommittedSecondImage.companion(forDisplay: display)
        precondition(committed.companionFileName == "Shot ✓ \"quoted\".jpg.second.png",
                     "the companion is <file>.second.png")
        precondition(committed.url(forDisplay: display)?.path == "/History/Shot ✓ \"quoted\".jpg.second.png",
                     "the companion sits beside the display image")
        let png = URL(fileURLWithPath: "/History/Shot ✓ \"quoted\".png")
        precondition(CommittedSecondImage.companionURL(forDisplay: png)
                     != CommittedSecondImage.companionURL(forDisplay: display)
                     && committed.url(forDisplay: png) == nil,
                     "Foo.png and Foo.jpg in History never share a companion")
        for name in ["../Shot ✓ \"quoted\".jpg.second.png", "/etc/passwd", "Other.jpg.second.png",
                     "Shot ✓ \"quoted\".second.png", "Shot ✓ \"quoted\".png.second.png", "Shot ✓ \"quoted\".base.jpg",
                     "sub/Shot ✓ \"quoted\".jpg.second.png", ""] {
            let fixture = Data(#"{"companionFileName":\#(try json(name))}"#.utf8)
            let decoded = try? JSONDecoder().decode(CommittedSecondImage.self, from: fixture)
            precondition(decoded != nil, "the fixture decodes \(name)")
            precondition(decoded?.url(forDisplay: display) == nil, "\(name) never resolves to a file")
        }
        let picked = StagedSecondImage(pickedURL: URL(fileURLWithPath: "/tmp/b.png"))
        let staged = EditorComparison(secondImage: .staged(picked))
        precondition(staged.secondImageURL(displayURL: display)?.path == "/tmp/b.png",
                     "a staged image reads its picked file")
        let stored = EditorComparison(stored: StoredComparison(geometry: ComparisonGeometry(), secondImage: committed))
        precondition(stored.secondImageURL(displayURL: display) == committed.url(forDisplay: display)
                     && stored.secondImageURL(displayURL: URL(fileURLWithPath: "/History/Other.png")) == nil,
                     "a committed image reads only its own display image's companion")
    }

    static func json(_ string: String) throws -> String {
        String(bytes: try JSONEncoder().encode(string), encoding: .utf8) ?? ""
    }

    static func checkTransitionsKeepImage2() {
        let image2 = SecondImageState.staged(StagedSecondImage(pickedURL: URL(fileURLWithPath: "/tmp/second.png")))
        var comparison = EditorComparison(geometry: ComparisonGeometry(splitRatio: 0.3, gap: 0.1), secondImage: image2)
        comparison.setOrientation(.stacked)
        precondition(comparison.secondImage == image2 && comparison.geometry.orientation == .stacked
                     && comparison.geometry.splitRatio == 0.3 && comparison.geometry.gap == 0.1,
                     "stacking keeps image 2, the split and the gap")
        comparison.setOrientation(.sideBySide)
        precondition(comparison.secondImage == image2, "back to side by side, image 2 is still there")
        comparison.swapSlots()
        precondition(comparison.secondImage == image2 && comparison.geometry.swapped, "swap keeps image 2")
        comparison.swapSlots()
        precondition(!comparison.geometry.swapped, "a second swap restores the order")
    }

}

// MARK: - Layout

extension ImageComparisonCheck {
    static let content = CGSize(width: 400, height: 300)

    static func layout(
        _ geometry: ComparisonGeometry, second: CGSize = CGSize(width: 800, height: 600),
        settings: AnnotationBackgroundSettings = AnnotationBackgroundSettings(), content: CGSize = content
    ) -> AnnotationBackgroundLayout {
        AnnotationBackgroundLayout.make(contentSize: content, settings: settings,
                                        comparison: AnnotationComparisonLayoutInput(geometry: geometry,
                                                                                    secondContentSize: second))
    }

    static func checkSideBySide() {
        // Half and half, image 2 at twice the size and the same shape, a 4% gap of the 800 px pair.
        let plain = layout(ComparisonGeometry())
        guard let slots = plain.comparison else { preconditionFailure("a comparison lays out two slots") }
        precondition(slots.primaryImage == CGRect(x: 0, y: 0, width: 400, height: 300)
                     && slots.secondaryImage == CGRect(x: 432, y: 0, width: 400, height: 300)
                     && plain.canvasSize == CGSize(width: 832, height: 300), "side by side: \(slots)")
        precondition(plain.imageRect == slots.primaryImage && plain.contentScale == 1,
                     "the screenshot keeps its native pixels and its annotation space")

        let swapped = layout(ComparisonGeometry().toggledSwap())
        precondition(swapped.comparison?.secondaryImage == CGRect(x: 0, y: 0, width: 400, height: 300)
                     && swapped.imageRect == CGRect(x: 432, y: 0, width: 400, height: 300),
                     "swap puts image 2 first and moves the screenshot, with its annotations, second")
    }

    static func checkStacked() {
        // 4% of the 600 px pair is 24 px.
        let stacked = layout(ComparisonGeometry(orientation: .stacked))
        precondition(stacked.imageRect == CGRect(x: 0, y: 0, width: 400, height: 300)
                     && stacked.comparison?.secondaryImage == CGRect(x: 0, y: 324, width: 400, height: 300)
                     && stacked.canvasSize == CGSize(width: 400, height: 624), "stacked: \(stacked)")
        let swapped = layout(ComparisonGeometry(orientation: .stacked, swapped: true))
        precondition(swapped.comparison?.secondaryImage.minY == 0 && swapped.imageRect.minY == 324,
                     "swap puts image 2 on top")
    }

    static func checkSplitAndGap() {
        // The screenshot takes a quarter of the width: image 2's slot is 1200 px wide,
        // so the 4:3 image 2 is 900 px tall and the screenshot centres beside it.
        let quarter = layout(ComparisonGeometry(splitRatio: 0.25, gap: 0))
        precondition(quarter.imageRect == CGRect(x: 0, y: 300, width: 400, height: 300)
                     && quarter.comparison?.secondaryImage == CGRect(x: 400, y: 0, width: 1200, height: 900),
                     "a 25% split: \(quarter)")
        // The split is the first slot's share: swapped, a 75% split gives image 2,
        // now first, three quarters, the same pair mirrored.
        let swapped = layout(ComparisonGeometry(splitRatio: 0.75, gap: 0, swapped: true))
        precondition(swapped.comparison?.secondaryImage == CGRect(x: 0, y: 0, width: 1200, height: 900)
                     && swapped.imageRect == CGRect(x: 1200, y: 300, width: 400, height: 300),
                     "a swapped 75% split: \(swapped)")
        let wide = layout(ComparisonGeometry(gap: 0.2))
        precondition(wide.comparison!.secondaryImage.minX - wide.imageRect.maxX == 160, "a 20% gap of 800 px is 160 px")
        let none = layout(ComparisonGeometry(gap: 0))
        precondition(none.comparison!.secondaryImage.minX == none.imageRect.maxX, "no gap: the photos touch")

        // A border rings each photo; the gap is between the rings.
        var bordered = AnnotationBackgroundSettings()
        bordered.border.isEnabled = true
        bordered.border.thickness = 0.02 // 6 px on a 300 px edge
        let ringed = layout(ComparisonGeometry(), settings: bordered)
        guard let slots = ringed.comparison else { preconditionFailure() }
        precondition(slots.primaryCard == CGRect(x: 0, y: 0, width: 412, height: 312)
                     && slots.primaryImage == CGRect(x: 6, y: 6, width: 400, height: 300)
                     && slots.secondaryCard.width == 412 && slots.secondaryImage.width == 400
                     && slots.secondaryCard.minX - slots.primaryCard.maxX == 33,
                     "each photo gets the ring: \(slots)")
    }

    static func checkFixedCanvas() {
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.blue)
        settings.padding = 0.1
        settings.fixedCanvasSize = AnnotationCanvasSize(width: 1280, height: 800, scaling: .fit)
        let fitted = layout(ComparisonGeometry(), settings: settings)
        guard let slots = fitted.comparison else { preconditionFailure() }
        let canvas = CGRect(origin: .zero, size: fitted.canvasSize)
        precondition(fitted.canvasSize == CGSize(width: 1280, height: 800) && fitted.contentScale > 1,
                     "the pair scales into the exact canvas")
        for rect in [slots.primaryCard, slots.secondaryCard] {
            precondition(canvas.contains(rect), "fixed-size slots sit inside the canvas: \(rect)")
        }
        for rect in [slots.primaryImage, slots.secondaryImage] {
            precondition(rect.standardized == rect.integral, "fixed-size images sit on whole pixels: \(rect)")
        }
        // Whole-pixel edges keep the shape to within a pixel of the exact scale.
        precondition(abs(fitted.imageRect.width - fitted.imageRect.height * 4 / 3) <= 1
                     && abs(fitted.imageRect.width - 400 * fitted.contentScale) <= 1,
                     "the screenshot keeps its shape: \(fitted.imageRect)")
    }

    /// A Retina screenshot beside an image of its size: ordinary splits keep the
    /// screenshot's native pixels; a 20% split, which makes image 2 four times
    /// its length, scales the canvas down to the budget with its shape kept.
    static func checkLargePairStaysWithinBudget() {
        let retina = CGSize(width: 3456, height: 2234)
        var settings = AnnotationBackgroundSettings()
        settings.style = .solid(.blue)
        settings.padding = 0.1
        let budget = AnnotationBackgroundLayout.comparisonPixelBudget
        let maxLength = AnnotationBackgroundLayout.comparisonMaxCanvasLength
        for orientation in [ComparisonOrientation.sideBySide, .stacked] {
            for split in [0.5, 0.8] as [CGFloat] {
                let native = layout(ComparisonGeometry(orientation: orientation, splitRatio: split),
                                    second: retina, settings: settings, content: retina)
                precondition(native.contentScale == 1 && native.imageRect.size == retina,
                             "a \(split) split keeps the screenshot's native pixels: \(native.imageRect)")
            }
            let geometry = ComparisonGeometry(orientation: orientation, splitRatio: 0.2)
            let capped = layout(geometry, second: retina, settings: settings, content: retina)
            guard let slots = capped.comparison else { preconditionFailure("a capped pair still lays out") }
            let canvas = capped.canvasSize
            precondition(capped.contentScale < 1 && canvas.width * canvas.height <= budget * 1.001
                         && max(canvas.width, canvas.height) <= maxLength,
                         "a 20% split stays within the pixel budget: \(canvas)")
            for rect in [slots.primaryImage, slots.secondaryImage] {
                precondition(rect.standardized == rect.integral
                             && CGRect(origin: .zero, size: canvas).contains(rect),
                             "capped images sit on whole pixels on the canvas: \(rect)")
            }
            precondition(abs(capped.imageRect.width - retina.width * capped.contentScale) <= 1
                         && abs(capped.imageRect.height - retina.height * capped.contentScale) <= 1,
                         "the screenshot scales with the canvas: \(capped.imageRect)")
            // At half size nothing is capped: the capped canvas is that one scaled,
            // so a preview drawn from a smaller image has the export's shape.
            let half = layout(geometry, second: retina, settings: settings,
                              content: CGSize(width: retina.width / 2, height: retina.height / 2))
            precondition(half.contentScale == 1
                         && abs(canvas.width / canvas.height - half.canvasSize.width / half.canvasSize.height) < 0.005,
                         "capping keeps the canvas's shape: \(canvas) vs \(half.canvasSize)")
        }
    }

    static func checkFrameAndFillGiveWay() {
        var framed = AnnotationBackgroundSettings()
        framed.style = .solid(.blue)
        framed.deviceFrame = .macBook
        var unframed = framed
        unframed.deviceFrame = .none
        precondition(sameLayout(layout(ComparisonGeometry(), settings: framed),
                                layout(ComparisonGeometry(), settings: unframed)),
                     "a device frame is not drawn around a pair")
        precondition(framed.resolved(forComparison: true).deviceFrame == .none && framed.deviceFrame == .macBook
                     && framed.resolved(forComparison: false) == framed,
                     "the stored frame stays for when image 2 is removed")

        var fill = framed
        fill.fixedCanvasSize = AnnotationCanvasSize(width: 1000, height: 1000, scaling: .fill)
        var fit = fill
        fit.fixedCanvasSize?.scaling = .fit
        precondition(sameLayout(layout(ComparisonGeometry(), settings: fill),
                                layout(ComparisonGeometry(), settings: fit)),
                     "Fill fits the pair, so neither image is cropped")
    }

    static func sameLayout(_ lhs: AnnotationBackgroundLayout, _ rhs: AnnotationBackgroundLayout) -> Bool {
        lhs.canvasSize == rhs.canvasSize && lhs.cardRect == rhs.cardRect && lhs.imageRect == rhs.imageRect
            && lhs.padding == rhs.padding && lhs.contentScale == rhs.contentScale && lhs.comparison == rhs.comparison
    }

    static func randomSettings(_ generator: inout SeededGenerator) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = Bool.random(using: &generator) ? .solid(.blue) : .none
        settings.padding = CGFloat.random(in: 0...0.45, using: &generator)
        settings.alignment = AnnotationBackgroundAlignment.allCases.randomElement(using: &generator)!
        settings.aspectRatio = AnnotationBackgroundAspectRatio.allCases.randomElement(using: &generator)!
        settings.border.isEnabled = Bool.random(using: &generator)
        settings.border.thickness = CGFloat.random(in: 0...0.05, using: &generator)
        settings.deviceFrame = AnnotationDeviceFrame.allCases.randomElement(using: &generator)!
        if Bool.random(using: &generator) {
            settings.imageOffset = CGPoint(x: CGFloat.random(in: -1...1, using: &generator),
                                           y: CGFloat.random(in: -1...1, using: &generator))
        }
        if Int.random(in: 0...2, using: &generator) == 0 {
            settings.fixedCanvasSize = AnnotationCanvasSize(
                width: Int.random(in: 64...4000, using: &generator),
                height: Int.random(in: 64...4000, using: &generator),
                scaling: Bool.random(using: &generator) ? .fit : .fill
            )
        }
        return settings
    }

    static func randomSize(_ generator: inout SeededGenerator) -> CGSize {
        CGSize(width: CGFloat(Int.random(in: 1...3000, using: &generator)),
               height: CGFloat(Int.random(in: 1...3000, using: &generator)))
    }

    /// Without a comparison the new entry point is the old one, value for value.
    static func checkNoComparisonIsUnchanged(_ generator: inout SeededGenerator) -> Int {
        for _ in 0..<500 {
            let settings = randomSettings(&generator)
            let size = randomSize(&generator)
            let plain = AnnotationBackgroundLayout.make(contentSize: size, settings: settings)
            let none = AnnotationBackgroundLayout.make(contentSize: size, settings: settings, comparison: nil)
            precondition(sameLayout(plain, none) && none.comparison == nil, "no comparison changes nothing")
        }
        return 500
    }

    static func checkWholePixelsInsideCanvas(_ generator: inout SeededGenerator) -> Int {
        var count = 0
        for _ in 0..<600 {
            let settings = randomSettings(&generator)
            let size = randomSize(&generator)
            let second = randomSize(&generator)
            let geometry = ComparisonGeometry(
                orientation: Bool.random(using: &generator) ? .sideBySide : .stacked,
                splitRatio: CGFloat.random(in: 0...1, using: &generator),
                gap: CGFloat.random(in: 0...0.3, using: &generator),
                swapped: Bool.random(using: &generator)
            )
            let placed = layout(geometry, second: second, settings: settings, content: size)
            guard let slots = placed.comparison else { preconditionFailure("every comparison lays out") }
            // An image snaps to a whole pixel, so its ring can reach past a
            // canvas edge by under half a pixel, as a single screenshot's can.
            let tolerance: CGFloat = settings.fixedCanvasSize == nil ? 0.5 : 1
            let canvas = CGRect(origin: .zero, size: placed.canvasSize).insetBy(dx: -tolerance, dy: -tolerance)
            for rect in [slots.primaryImage, slots.secondaryImage] {
                precondition(rect.minX == rect.minX.rounded() && rect.minY == rect.minY.rounded()
                             && rect.width == rect.width.rounded() && rect.height == rect.height.rounded(),
                             "images are whole pixels on every canvas: \(rect)")
            }
            let photos = [(slots.primaryCard, slots.primaryImage), (slots.secondaryCard, slots.secondaryImage)]
            for (card, image) in photos {
                precondition(canvas.contains(card), "cards stay on the canvas: \(card) in \(placed.canvasSize)")
                let ring = image.minX - card.minX
                precondition(abs(image.minY - card.minY - ring) < 1e-6 && abs(card.maxX - image.maxX - ring) < 1e-6
                             && abs(card.maxY - image.maxY - ring) < 1e-6, "each card rings its image evenly")
            }
            precondition(!slots.primaryCard.insetBy(dx: 0.5, dy: 0.5).intersects(slots.secondaryCard),
                         "the photos never overlap")
            precondition(placed.imageRect == slots.primaryImage, "annotations follow the screenshot's slot")
            if settings.fixedCanvasSize == nil {
                // Past the pixel budget the whole canvas scales down; below it the
                // screenshot keeps its native size.
                let canvasPixels = placed.canvasSize.width * placed.canvasSize.height
                let atBudget = canvasPixels >= AnnotationBackgroundLayout.comparisonPixelBudget * 0.99
                    || max(placed.canvasSize.width, placed.canvasSize.height)
                        >= AnnotationBackgroundLayout.comparisonMaxCanvasLength - 1
                precondition(placed.contentScale == 1 ? slots.primaryImage.size == size : atBudget,
                             "the screenshot keeps its native size unless the canvas is at the budget")
                precondition(canvasPixels <= AnnotationBackgroundLayout.comparisonPixelBudget * 1.001
                             && max(placed.canvasSize.width, placed.canvasSize.height)
                                <= AnnotationBackgroundLayout.comparisonMaxCanvasLength,
                             "ratio canvases stay within the budget: \(placed.canvasSize)")
            }
            let first = geometry.swapped ? slots.secondaryCard : slots.primaryCard
            let other = geometry.swapped ? slots.primaryCard : slots.secondaryCard
            precondition(geometry.orientation == .sideBySide ? first.maxX <= other.minX + 0.5
                                                             : first.maxY <= other.minY + 0.5,
                         "the first slot is left of, or above, the second")
            count += 1
        }
        return count
    }

    // MARK: - Undo

    static func checkHistory() {
        let image2 = SecondImageState.staged(StagedSecondImage(pickedURL: URL(fileURLWithPath: "/tmp/second.png")))
        let start = EditorComparison(secondImage: image2)
        var history = AnnotationEditorHistory()

        precondition(history.valueChanged(from: .comparison(nil), to: .comparison(start)), "choosing image 2 is a step")
        var dragged = start
        history.beginDrag(from: .comparison(start))
        for tick in 1...6 {
            dragged.geometry = dragged.geometry.with(splitRatio: 0.5 + CGFloat(tick) / 40)
            precondition(!history.valueChanged(from: .comparison(start), to: .comparison(dragged)),
                         "a drag records nothing until it ends")
        }
        precondition(history.endDrag(at: .comparison(dragged)), "a split drag is one step")
        history.beginDrag(from: .comparison(dragged))
        precondition(!history.endDrag(at: .comparison(dragged)), "a drag back to its start records nothing")
        precondition(history.undoSteps == [.comparison(nil), .comparison(start)], "steps restore earlier layouts")

        let copy = SecondImageState.staged(StagedSecondImage(pickedURL: URL(fileURLWithPath: "/tmp/copy.png")))
        history.replaceSteps { step in
            guard case .comparison(var value?) = step else { return step }
            value.secondImage = copy
            return .comparison(value)
        }
        precondition(history.undoSteps == [.comparison(nil), .comparison(EditorComparison(secondImage: copy))],
                     "a commit can repoint older steps at a private copy")
    }

    // MARK: - Image 2 sources (#10)

    /// Drops keep only image files; the newest-first choices skip the open
    /// capture and its companion, recordings, missing files and repeats.
    static func checkImageSources() {
        let folder = URL(fileURLWithPath: "/tmp/shots", isDirectory: true)
        let png = folder.appendingPathComponent("a.png")
        let upper = folder.appendingPathComponent("B.JPG")
        let heic = folder.appendingPathComponent("photo ✓ \"one\".heic")
        let dropped = [png, folder.appendingPathComponent("notes.txt"), folder, upper,
                       URL(string: "https://example.com/c.png")!, heic]
        precondition(ComparisonImageSources.imageFileURLs(dropped) == [png, upper, heic],
                     "a drop keeps image files in order and drops text, folders and web links")
        precondition(ComparisonImageSources.imageFileURLs([folder.appendingPathComponent("notes.txt")]).isEmpty,
                     "a drop without an image offers nothing")

        let excluded = ComparisonImageSources.excludedPaths(for: [URL(fileURLWithPath: "/tmp/shots/../shots/open.png")])
        precondition(excluded == ["/tmp/shots/open.png", "/tmp/shots/open.png.second.png"],
                     "the open capture and its companion are excluded, paths standardized")

        func shot(_ name: String, screenshot: Bool = true) -> ComparisonImageSources.Candidate {
            ComparisonImageSources.Candidate(title: name, url: folder.appendingPathComponent(name),
                                             isScreenshot: screenshot)
        }
        let missing = folder.appendingPathComponent("gone.png")
        let newestFirst = [shot("open.png"), shot("open.png.second.png"), shot("clip.mov", screenshot: false),
                           shot("gone.png"), shot("newer.png"), shot("notes.txt"), shot("newer.png"), shot("older.png")]
        let choices = ComparisonImageSources.choices(newestFirst, excluding: excluded) { $0 != missing }
        precondition(choices.map(\.title) == ["newer.png", "older.png"],
                     "choices are the other screenshots that exist, newest first, each once")
        precondition(ComparisonImageSources.choices([shot("open.png")], excluding: excluded) { _ in true }.isEmpty,
                     "with only the open capture there is nothing to pre-fill")
    }
}
