import CoreGraphics
import Foundation

/// SplitMix64 with a fixed seed so every run checks the same cases.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Property for 1aa2a50 (header and scrollbar detection assumed packed rows and a
/// fixed channel order): the same pixels give the same scrollbarWidth and
/// frozenTopRows whatever the row padding and RGBA/BGRA/ARGB/ABGR layout.
@main
enum Bug1aa2a50ScrollFrameLayoutPropertyCheck {
    struct Layout { let alpha: CGImageAlphaInfo; let order: CGBitmapInfo; let padding: Int }

    /// Byte positions of R, G, B, A for a layout, as CoreGraphics documents them.
    static func channelOffsets(_ layout: Layout) -> (Int, Int, Int, Int) {
        let first = [.first, .premultipliedFirst, .noneSkipFirst].contains(layout.alpha)
        let little = layout.order == .byteOrder32Little
        switch (first, little) {
        case (true, true): return (2, 1, 0, 3)
        case (true, false): return (1, 2, 3, 0)
        case (false, true): return (3, 2, 1, 0)
        case (false, false): return (0, 1, 2, 3)
        }
    }

    static func image(_ pixels: [[(UInt8, UInt8, UInt8)]], layout: Layout) -> CGImage {
        let height = pixels.count, width = pixels[0].count
        let bytesPerRow = width * 4 + layout.padding
        var bytes = [UInt8](repeating: 0x5A, count: bytesPerRow * height)
        let (r, g, b, a) = channelOffsets(layout)
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * 4
                bytes[offset + r] = pixels[y][x].0
                bytes[offset + g] = pixels[y][x].1
                bytes[offset + b] = pixels[y][x].2
                bytes[offset + a] = 255
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: layout.alpha.rawValue).union(layout.order),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    static func randomPixel(_ generator: inout SeededGenerator) -> (UInt8, UInt8, UInt8) {
        (UInt8.random(in: 0...255, using: &generator), UInt8.random(in: 0...255, using: &generator), UInt8.random(in: 0...255, using: &generator))
    }

    static func main() {
        var generator = SeededGenerator(seed: 0x1AA2_A500)
        let layouts: [(CGImageAlphaInfo, CGBitmapInfo)] = [
            (.premultipliedLast, .byteOrder32Big), (.premultipliedFirst, .byteOrder32Little),
            (.noneSkipFirst, .byteOrder32Big), (.noneSkipLast, .byteOrder32Little), (.premultipliedLast, [])
        ]
        var detectedHeaders = 0, detectedScrollbars = 0
        for _ in 0..<60 {
            let width = Int.random(in: 64...160, using: &generator)
            let height = Int.random(in: 40...120, using: &generator)
            // Either only a right-edge scrollbar strip changes, or everything below a pinned header does.
            let scrollbarCase = Bool.random(using: &generator)
            let header = scrollbarCase ? height : Int.random(in: 0..<height, using: &generator)
            let strip = scrollbarCase ? Int.random(in: 1...min(50, width / 8), using: &generator) : 0
            let previous = (0..<height).map { _ in (0..<width).map { _ in randomPixel(&generator) } }
            var current = previous
            for y in 0..<height {
                for x in 0..<width where y >= header || x >= width - strip {
                    current[y][x] = randomPixel(&generator)
                }
            }
            var results: [(Int?, Int?)] = []
            for (alpha, order) in layouts {
                for padding in [0, 4 * Int.random(in: 1...16, using: &generator), Int.random(in: 1...3, using: &generator)] {
                    let layout = Layout(alpha: alpha, order: order, padding: padding)
                    let a = image(current, layout: layout), b = image(previous, layout: layout)
                    let scrollbar = ScrollFrameAnalyzer.scrollbarWidth(current: a, previous: b)
                    let frozen = ScrollFrameAnalyzer.frozenTopRows(current: a, previous: b, rightMarginPx: scrollbar ?? 0)
                    results.append((scrollbar, frozen))
                }
            }
            let reference = results[0]
            precondition(reference.0 != nil && reference.1 != nil, "supported layouts must be comparable")
            for result in results {
                precondition(result.0 == reference.0 && result.1 == reference.1,
                             "1aa2a50: layout changed the result: \(result) vs \(reference) (header \(header), strip \(strip))")
            }
            if scrollbarCase { if reference.0 == strip && reference.1 == height { detectedScrollbars += 1 } }
            else if reference.1 == header { detectedHeaders += 1 }
        }
        precondition(detectedHeaders + detectedScrollbars >= 54, "the generator must exercise real detections (\(detectedHeaders) headers, \(detectedScrollbars) scrollbars)")
        print("scroll frame analyzer: 60 random frame pairs x 15 layouts; \(detectedHeaders) headers, \(detectedScrollbars) scrollbars exact")
    }
}
