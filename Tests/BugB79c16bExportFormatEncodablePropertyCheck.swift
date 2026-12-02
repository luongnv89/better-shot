import CoreGraphics
import Foundation
import ImageIO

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

/// Property for b79c16b (WebP was offered but ImageIO cannot encode it, so every
/// save failed): every format offered in ExportFormat.allCases is one ImageIO
/// can write, and writing a random image in it succeeds and decodes back.
@main
enum BugB79c16bExportFormatEncodablePropertyCheck {
    static func main() {
        let writable = Set(CGImageDestinationCopyTypeIdentifiers() as! [String])
        precondition(ExportFormat(rawValue: "webp") == nil, "b79c16b: WebP must not be offered")
        var generator = SeededGenerator(seed: 0xB79C_16B0)
        for format in ExportFormat.allCases {
            precondition(writable.contains(format.utType), "b79c16b: \(format) (\(format.utType)) is not writable by ImageIO")
            for _ in 0..<5 {
                let width = Int.random(in: 1...64, using: &generator), height = Int.random(in: 1...64, using: &generator)
                let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.setFillColor(CGColor(red: .random(in: 0...1, using: &generator), green: .random(in: 0...1, using: &generator),
                                             blue: .random(in: 0...1, using: &generator), alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                let data = NSMutableData()
                let destination = CGImageDestinationCreateWithData(data, format.utType as CFString, 1, nil)!
                CGImageDestinationAddImage(destination, context.makeImage()!, nil)
                precondition(CGImageDestinationFinalize(destination), "\(format) failed to encode")
                let decoded = CGImageSourceCreateWithData(data, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
                precondition(decoded?.width == width && decoded?.height == height, "\(format) must decode back")
            }
        }
        print("export formats: \(ExportFormat.allCases.count) formats, each encoded 5 times")
    }
}
