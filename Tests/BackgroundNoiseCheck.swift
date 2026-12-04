import CoreGraphics
import Foundation

/// Background noise (#5): the grain grid depends only on the canvas's
/// proportions, every cell comes from a fixed hash, the tile holds exactly
/// those cells, zero draws nothing, a canvas rendered at two scales carries the
/// same grain, and Noise slider edits are ordered undo steps, one per drag.
@main
enum BackgroundNoiseCheck {
    static func main() {
        checkGrid()
        let cells = checkCellValues()
        checkTile()
        checkDrawing()
        let scale = checkScaleAgreement()
        let runs = checkHistory()
        print("background noise: \(cells) cells uniform and stable, tile matches the hash, "
              + "2x render agrees with 1x (mean diff \(String(format: "%.4f", scale))), \(runs) history runs")
    }

    // MARK: - Grid and cells

    static func checkGrid() {
        guard let wide = AnnotationBackgroundNoise.grid(for: CGSize(width: 1000, height: 600)) else {
            preconditionFailure("a real canvas has a grid")
        }
        precondition(wide.rows == AnnotationBackgroundNoise.cellsPerShortEdge && wide.columns == 1200,
                     "720 cells across the shorter edge, square cells: got \(wide)")
        for scale in [0.1, 0.5, 2, 3.7] as [CGFloat] {
            precondition(AnnotationBackgroundNoise.grid(for: CGSize(width: 1000 * scale, height: 600 * scale)) == wide,
                         "every scale of one canvas gets the same grid (scale \(scale))")
        }
        let tall = AnnotationBackgroundNoise.grid(for: CGSize(width: 100, height: 10000))
        precondition(tall?.rows == AnnotationBackgroundNoise.maxCellsPerLongEdge && tall?.columns == 41,
                     "a very long canvas caps its long edge: got \(String(describing: tall))")
        for bad in [CGSize.zero, CGSize(width: -4, height: 10), CGSize(width: CGFloat.nan, height: 10),
                    CGSize(width: CGFloat.infinity, height: 10)] {
            precondition(AnnotationBackgroundNoise.grid(for: bad) == nil, "no grid for \(bad)")
        }
    }

    static func checkCellValues() -> Int {
        var sum = 0.0, sumSquares = 0.0, neighbor = 0.0
        var buckets = [Int](repeating: 0, count: 10)
        let side = 300
        for row in 0..<side {
            for column in 0..<side {
                let value = Double(AnnotationBackgroundNoise.cellValue(column: column, row: row))
                precondition(value >= -1 && value <= 1, "cell value out of range: \(value)")
                precondition(Double(AnnotationBackgroundNoise.cellValue(column: column, row: row)) == value,
                             "a cell's value never changes")
                sum += value
                sumSquares += value * value
                neighbor += value * Double(AnnotationBackgroundNoise.cellValue(column: column + 1, row: row))
                buckets[min(9, Int((value + 1) * 5))] += 1
            }
        }
        let count = Double(side * side)
        precondition(abs(sum / count) < 0.01, "grain must average to no shift, got \(sum / count)")
        precondition(abs(sumSquares / count - 1.0 / 3) < 0.01,
                     "uniform grain has variance 1/3, got \(sumSquares / count)")
        precondition(abs(neighbor / count) < 0.01, "neighboring cells must be independent, got \(neighbor / count)")
        for bucket in buckets {
            precondition(abs(Double(bucket) / count - 0.1) < 0.005, "grain must be uniform, buckets \(buckets)")
        }
        precondition(AnnotationBackgroundNoise.cellValue(column: 3, row: 7)
                     != AnnotationBackgroundNoise.cellValue(column: 7, row: 3), "rows and columns must not mirror")
        return side * side
    }

    static func checkTile() {
        let size = CGSize(width: 50, height: 30)
        guard let grid = AnnotationBackgroundNoise.grid(for: size),
              let tile = AnnotationBackgroundNoise.tile(for: size) else { preconditionFailure("tile failed") }
        precondition(tile.width == grid.columns && tile.height == grid.rows, "one tile pixel per cell")
        precondition(AnnotationBackgroundNoise.tile(for: CGSize(width: 500, height: 300)) === tile,
                     "every scale of one canvas reuses the cached tile")
        let bytes = rgba(tile)
        for row in stride(from: 0, to: grid.rows, by: 7) {
            for column in stride(from: 0, to: grid.columns, by: 5) {
                let value = AnnotationBackgroundNoise.cellValue(column: column, row: row)
                let alpha = UInt8((abs(value) * AnnotationBackgroundNoise.maxCellAlpha * 255).rounded())
                let offset = (row * grid.columns + column) * 4
                precondition(bytes[offset + 3] == alpha, "cell \(column),\(row) alpha")
                let expected: UInt8 = value > 0 ? alpha : 0
                let channels = [bytes[offset], bytes[offset + 1], bytes[offset + 2]]
                precondition(channels.allSatisfy { $0 == expected },
                             "cell \(column),\(row) must be premultiplied \(value > 0 ? "white" : "black")")
            }
        }
    }

    // MARK: - Drawing

    /// At one tile pixel per canvas pixel the grain shows at full strength.
    static func checkDrawing() {
        let size = CGSize(width: 1080, height: 720)
        let plain = grey(size)
        for amount in [0, -0.5, CGFloat.nan, 0.00001] as [CGFloat] {
            let context = greyContext(size)
            context.interpolationQuality = .low
            AnnotationBackgroundNoise.draw(amount: amount, canvasSize: size, in: CGRect(origin: .zero, size: size),
                                           context: context)
            precondition(rgba(context.makeImage()!) == plain, "amount \(amount) must draw nothing")
        }
        let context = greyContext(size)
        context.interpolationQuality = .low
        AnnotationBackgroundNoise.draw(amount: 0.6, canvasSize: size, in: CGRect(origin: .zero, size: size),
                                       context: context)
        precondition(context.interpolationQuality == .low, "drawing restores the context state")
        let grained = luma(context.makeImage()!)
        let deviation = standardDeviation(grained)
        precondition(deviation > 0.03, "60% noise must show grain, got deviation \(deviation)")
        let stronger = greyContext(size)
        AnnotationBackgroundNoise.draw(amount: 1, canvasSize: size, in: CGRect(origin: .zero, size: size),
                                       context: stronger)
        precondition(standardDeviation(luma(stronger.makeImage()!)) > deviation * 1.3, "more noise, more grain")
    }

    /// The same canvas rendered at 1x and 2x, the 2x one box-filtered down:
    /// both draw the same grain, so the pixels agree.
    static func checkScaleAgreement() -> Double {
        let canvas = CGSize(width: 900, height: 540)
        let small = greyContext(canvas)
        AnnotationBackgroundNoise.draw(amount: 0.8, canvasSize: canvas, in: CGRect(origin: .zero, size: canvas),
                                       context: small)
        let doubled = CGSize(width: canvas.width * 2, height: canvas.height * 2)
        let large = greyContext(doubled)
        AnnotationBackgroundNoise.draw(amount: 0.8, canvasSize: doubled, in: CGRect(origin: .zero, size: doubled),
                                       context: large)
        let smallLuma = luma(small.makeImage()!)
        let largeLuma = luma(large.makeImage()!)
        let width = Int(canvas.width), height = Int(canvas.height)
        var difference = 0.0
        var reduced = [Double](repeating: 0, count: width * height)
        for row in 0..<height {
            for column in 0..<width {
                let top = (row * 2) * width * 2 + column * 2
                let bottom = top + width * 2
                reduced[row * width + column] = (largeLuma[top] + largeLuma[top + 1]
                                                 + largeLuma[bottom] + largeLuma[bottom + 1]) / 4
                difference += abs(reduced[row * width + column] - smallLuma[row * width + column])
            }
        }
        let meanDifference = difference / Double(width * height)
        let correlation = self.correlation(reduced, smallLuma)
        precondition(meanDifference < 0.02 && correlation > 0.9,
                     "2x and 1x renders must carry the same grain: diff \(meanDifference), correlation \(correlation)")
        return meanDifference
    }

    // MARK: - History

    static func checkHistory() -> Int {
        var history = AnnotationEditorHistory()
        history.beginDrag(from: .backgroundNoise(0))
        for tick in 1...10 {
            precondition(!history.valueChanged(from: .backgroundNoise(CGFloat(tick - 1) / 20),
                                               to: .backgroundNoise(CGFloat(tick) / 20)),
                         "a drag tick must not be its own step")
        }
        precondition(!history.endOffsetDrag(at: .zero), "an offset end must not close a noise drag")
        precondition(history.endDrag(at: .backgroundNoise(0.5)))
        precondition(history.undoSteps == [.backgroundNoise(0)], "one drag, one step")
        history.beginDrag(from: .backgroundNoise(0.5))
        precondition(!history.endDrag(at: .backgroundNoise(0.5)), "a drag back to its start records nothing")
        precondition(!history.endDrag(at: .backgroundNoise(0.7)), "an end without a begin records nothing")
        precondition(history.valueChanged(from: .backgroundNoise(0.5), to: .backgroundNoise(0)),
                     "a typed value is one step")
        precondition(!history.valueChanged(from: .backgroundNoise(0), to: .backgroundNoise(0)),
                     "an unchanged value is no step")

        var generator = NoiseSeededGenerator(state: 0x0B5E_ED05)
        let runs = 400
        for _ in 0..<runs {
            var editor = NoiseHistorySimulation()
            for _ in 0..<Int.random(in: 1...30, using: &generator) {
                let value = CGFloat(Int.random(in: 0...10, using: &generator)) / 10
                switch Int.random(in: 0...5, using: &generator) {
                case 0: editor.addShape()
                case 1: editor.setNoise(value)
                case 2: editor.dragNoise(through: (0..<Int.random(in: 1...6, using: &generator)).map { _ in
                    CGFloat(Int.random(in: 0...10, using: &generator)) / 10
                })
                case 3: editor.setOffset(CGPoint(x: value, y: 0))
                case 4: editor.undo()
                default: editor.redo()
                }
                precondition(editor.history.undoSteps.count == editor.made.count
                             && editor.history.redoSteps.count == editor.undone.count,
                             "the journal must hold exactly one step per edit")
            }
            while editor.history.canUndo { editor.undo() }
            precondition(editor.noise == 0 && editor.offset == .zero && editor.shapes == 0,
                         "undoing everything restores the start")
        }
        return runs
    }

    // MARK: - Pixels

    static func greyContext(_ size: CGSize) -> CGContext {
        let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: Int(size.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        return context
    }

    static func grey(_ size: CGSize) -> [UInt8] { rgba(greyContext(size).makeImage()!) }

    static func rgba(_ image: CGImage) -> [UInt8] {
        let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: image.width * image.height * 4))
    }

    static func luma(_ image: CGImage) -> [Double] {
        let bytes = rgba(image)
        return (0..<(image.width * image.height)).map { (index: Int) -> Double in
            let base: Int = index * 4
            let red: Double = Double(bytes[base])
            let green: Double = Double(bytes[base + 1])
            let blue: Double = Double(bytes[base + 2])
            let weighted: Double = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            return weighted / 255.0
        }
    }

    static func standardDeviation(_ values: [Double]) -> Double {
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
    }

    static func correlation(_ lhs: [Double], _ rhs: [Double]) -> Double {
        let count = Double(lhs.count)
        let meanL = lhs.reduce(0, +) / count, meanR = rhs.reduce(0, +) / count
        var covariance = 0.0, varianceL = 0.0, varianceR = 0.0
        for index in lhs.indices {
            covariance += (lhs[index] - meanL) * (rhs[index] - meanR)
            varianceL += (lhs[index] - meanL) * (lhs[index] - meanL)
            varianceR += (rhs[index] - meanR) * (rhs[index] - meanR)
        }
        return covariance / (varianceL * varianceR).squareRoot()
    }
}

/// SplitMix64 with a fixed seed so every run checks the same cases.
struct NoiseSeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// A simple editor: shape, offset, and noise steps through the journal, with
/// the expected edit list kept alongside.
struct NoiseHistorySimulation {
    var history = AnnotationEditorHistory()
    var noise: CGFloat = 0
    var offset = CGPoint.zero
    var shapes = 0
    var made: [String] = []
    var undone: [String] = []

    mutating func addShape() {
        shapes += 1
        history.record(.shapes)
        made.append("s")
        undone.removeAll()
    }

    mutating func setNoise(_ next: CGFloat) {
        if history.valueChanged(from: .backgroundNoise(noise), to: .backgroundNoise(next)) {
            made.append("n")
            undone.removeAll()
        }
        noise = next
    }

    mutating func dragNoise(through values: [CGFloat]) {
        history.beginDrag(from: .backgroundNoise(noise))
        for next in values {
            precondition(!history.valueChanged(from: .backgroundNoise(noise), to: .backgroundNoise(next)),
                         "a drag tick must be held")
            noise = next
        }
        if history.endDrag(at: .backgroundNoise(noise)) {
            made.append("n")
            undone.removeAll()
        }
    }

    mutating func setOffset(_ next: CGPoint) {
        if history.offsetChanged(from: offset, to: next) {
            made.append("o")
            undone.removeAll()
        }
        offset = next
    }

    mutating func undo() {
        guard let step = history.popUndo() else { return }
        let last = made.removeLast()
        switch step {
        case .shapes:
            precondition(last == "s", "undo order broke: shapes for \(last)")
            shapes -= 1
            history.pushRedo(step)
        case .image:
            preconditionFailure("no image steps here")
        case .imageOffset(let previous):
            precondition(last == "o", "undo order broke: offset for \(last)")
            history.pushRedo(.imageOffset(offset))
            offset = previous
        case .backgroundNoise(let previous):
            precondition(last == "n", "undo order broke: noise for \(last)")
            history.pushRedo(.backgroundNoise(noise))
            noise = previous
        case .deviceFrame:
            preconditionFailure("no frame steps here")
        case .comparison:
            preconditionFailure("no comparison steps here")
        }
        undone.append(last)
    }

    mutating func redo() {
        guard let step = history.popRedo() else { return }
        let next = undone.removeLast()
        switch step {
        case .shapes:
            shapes += 1
            history.pushUndo(step)
        case .image:
            preconditionFailure("no image steps here")
        case .imageOffset(let value):
            history.pushUndo(.imageOffset(offset))
            offset = value
        case .backgroundNoise(let value):
            history.pushUndo(.backgroundNoise(noise))
            noise = value
        case .deviceFrame:
            preconditionFailure("no frame steps here")
        case .comparison:
            preconditionFailure("no comparison steps here")
        }
        made.append(next)
    }
}
