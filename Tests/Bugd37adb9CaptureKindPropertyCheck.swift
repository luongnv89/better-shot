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

/// Property for d37adb9 (videos stored or decoded as screenshots): any movie
/// extension in any letter case resolves to .recording, and every other file
/// keeps the caller's fallback.
@main
enum Bugd37adb9CaptureKindPropertyCheck {
    static func randomCase(_ text: String, _ generator: inout SeededGenerator) -> String {
        String(text.map { Bool.random(using: &generator) ? Character($0.uppercased()) : $0 })
    }

    static func main() {
        precondition(CaptureKind.resolved(for: URL(fileURLWithPath: "/tmp/clip.mov")) == .recording,
                     "d37adb9: a .mov is a recording")
        var generator = SeededGenerator(seed: 0xD37A_DB90)
        let movies = ["mov", "mp4", "m4v"]
        let others = ["png", "jpg", "jpeg", "tiff", "gif", "heic", "pdf", "txt", "json"]
        for _ in 0..<400 {
            let name = "capture-\(Int.random(in: 0...9999, using: &generator))"
            let fallback: CaptureKind = Bool.random(using: &generator) ? .screenshot : .recording
            let movie = URL(fileURLWithPath: "/tmp/\(name).\(randomCase(movies.randomElement(using: &generator)!, &generator))")
            precondition(CaptureKind.resolved(for: movie, fallback: fallback) == .recording, "\(movie.lastPathComponent) is a recording")
            let other = URL(fileURLWithPath: "/tmp/\(name).\(randomCase(others.randomElement(using: &generator)!, &generator))")
            precondition(CaptureKind.resolved(for: other, fallback: fallback) == fallback, "\(other.lastPathComponent) keeps the fallback")
        }
        print("capture kind: 400 random movie and non-movie names")
    }
}
