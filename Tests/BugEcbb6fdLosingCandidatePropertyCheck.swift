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

/// Property for ecbb6fd (a losing compressed copy was left behind and blocked the
/// capture's name): smaller() returns the strictly smaller file; when the
/// candidate does not win, it is deleted and the original is kept untouched.
@main
enum BugEcbb6fdLosingCandidatePropertyCheck {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BugEcbb6fd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var generator = SeededGenerator(seed: 0xECBB_6FD0)
        for index in 0..<300 {
            let originalSize = Int.random(in: 0...4096, using: &generator)
            let candidateSize = Bool.random(using: &generator) ? originalSize : Int.random(in: 0...4096, using: &generator)
            let original = directory.appendingPathComponent("capture-\(index).png")
            let candidate = directory.appendingPathComponent("capture-\(index).jpg")
            let originalBytes = Data((0..<originalSize).map { _ in UInt8.random(in: 0...255, using: &generator) })
            try originalBytes.write(to: original)
            try Data(count: candidateSize).write(to: candidate)
            let winner = ShareImageCompressor.smaller(candidate, orOriginal: original)
            let kept = try Data(contentsOf: original)
            precondition(kept == originalBytes, "the original is never modified")
            if candidateSize < originalSize {
                precondition(winner == candidate && FileManager.default.fileExists(atPath: candidate.path), "a smaller candidate wins")
            } else {
                precondition(winner == original, "a candidate of \(candidateSize) bytes must not beat \(originalSize)")
                precondition(!FileManager.default.fileExists(atPath: candidate.path), "ecbb6fd: the losing candidate must be deleted")
            }
        }
        print("losing candidate cleanup: 300 random size pairs")
    }
}
