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

/// Property for f74ad02 (a zero-length drag on a zoom edge could grow the segment
/// when zoomed out): a zero or NaN delta leaves the range unchanged; any delta
/// keeps the opposite edge fixed, stays within bounds, and keeps at least
/// min(minimumDuration, room) of length.
@main
enum BugF74ad02ZoomResizeBoundsPropertyCheck {
    static func main() {
        precondition(RecordingTimelineViewport.resizing(4...6, leading: false, by: 0, within: 2...10, minimumDuration: 0.5) == 4...6,
                     "f74ad02: grabbing an edge must not change its length")
        var generator = SeededGenerator(seed: 0xF74A_D020)
        for _ in 0..<1000 {
            let lower = Double.random(in: 0...50, using: &generator)
            let upper = lower + Double.random(in: 2.5...100, using: &generator)
            let minimum = Double.random(in: 0.05...2, using: &generator)
            let start = Double.random(in: lower...(upper - minimum), using: &generator)
            let end = Double.random(in: (start + minimum)...upper, using: &generator)
            let range = start...end
            let leading = Bool.random(using: &generator)
            for still in [0.0, -0.0, .nan] {
                precondition(RecordingTimelineViewport.resizing(range, leading: leading, by: still, within: lower...upper, minimumDuration: minimum) == range,
                             "a \(still) drag changed \(range)")
            }
            let delta = Double.random(in: -150...150, using: &generator)
            let result = RecordingTimelineViewport.resizing(range, leading: leading, by: delta, within: lower...upper, minimumDuration: minimum)
            precondition(result.lowerBound >= lower - 1e-9 && result.upperBound <= upper + 1e-9, "\(result) left \(lower)...\(upper)")
            precondition(leading ? result.upperBound == range.upperBound : result.lowerBound == range.lowerBound,
                         "the opposite edge must stay put")
            let room = leading ? range.upperBound - lower : upper - range.lowerBound
            precondition(result.upperBound - result.lowerBound >= min(minimum, room) - 1e-9, "\(result) is shorter than the minimum")
        }
        print("zoom edge resize: 1000 random ranges and drags")
    }
}
