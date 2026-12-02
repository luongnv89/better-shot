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

/// Property for 170d423 (a screenshot waited for screencapture's Spotlight-blocked
/// exit): a file counts as a finished PNG exactly when its last 12 bytes are the
/// IEND chunk, so a truncated or still-growing file never reports saved.
@main
enum Bug170d423CompletePNGPropertyCheck {
    static let trailer: [UInt8] = [0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]

    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Bug170d423-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        precondition(!ScreencaptureRunner.isCompletePNG(atPath: directory.appendingPathComponent("missing.png").path))
        var generator = SeededGenerator(seed: 0x170D_4230)
        for index in 0..<500 {
            var bytes = (0..<Int.random(in: 0...64, using: &generator)).map { _ in UInt8.random(in: 0...255, using: &generator) }
            switch Int.random(in: 0...2, using: &generator) {
            case 0: bytes += trailer
            case 1: bytes += trailer.prefix(Int.random(in: 0..<12, using: &generator))
            default: break
            }
            let url = directory.appendingPathComponent("\(index).png")
            try Data(bytes).write(to: url)
            let expected = bytes.count >= 12 && Array(bytes.suffix(12)) == trailer
            precondition(ScreencaptureRunner.isCompletePNG(atPath: url.path) == expected, "file \(index) with \(bytes.count) bytes")
        }
        print("complete PNG detection: 500 random files")
    }
}
