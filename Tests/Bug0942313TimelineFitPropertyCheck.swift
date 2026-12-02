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

/// Property for 0942313 (zoom-out was capped at 600 s and short clips were forced
/// to 3 s): zooming out as far as possible shows exactly the whole recording, for
/// any length, and no zoom request ever shows more than the whole recording.
@main
enum Bug0942313TimelineFitPropertyCheck {
    static func zoomedAllTheWayOut(duration: Double) -> RecordingTimelineViewport {
        var viewport = RecordingTimelineViewport()
        viewport.updateZoom(1e12, origin: 0, duration: duration)
        return viewport
    }

    static func main() {
        for duration in [1200.0, 1.0] {
            let shown = zoomedAllTheWayOut(duration: duration).visibleSeconds
            precondition(shown == duration, "0942313: zooming out must show all \(duration) s, got \(shown)")
        }
        var generator = SeededGenerator(seed: 0x0942_3130)
        for _ in 0..<1000 {
            let duration = exp(Double.random(in: log(0.05)...log(20_000), using: &generator))
            let whole = max(1.0 / 60, duration)
            var viewport = zoomedAllTheWayOut(duration: duration)
            precondition(viewport.visibleSeconds == whole, "zooming out shows the entire \(duration) s recording, got \(viewport.visibleSeconds)")
            let request = exp(Double.random(in: log(1e-4)...log(1e5), using: &generator))
            viewport.updateZoom(request, origin: Double.random(in: 0...duration, using: &generator), duration: duration)
            precondition(viewport.visibleSeconds > 0 && viewport.visibleSeconds <= whole + 1e-12,
                         "zoom \(viewport.visibleSeconds) must stay within the \(duration) s recording")
            precondition(viewport.position >= 0 && viewport.position <= max(0, duration - viewport.visibleSeconds) + 1e-9)
        }
        print("timeline zoom-out: 1000 random durations")
    }
}
