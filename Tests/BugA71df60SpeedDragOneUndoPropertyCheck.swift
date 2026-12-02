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

/// Property for a71df60 (every Speed slider tick made its own undo step): during
/// a drag every proposal is held (propose returns false) and end() returns only
/// the last proposed speed, exactly once; outside a drag a change applies at once.
@main
enum BugA71df60SpeedDragOneUndoPropertyCheck {
    static func main() {
        var generator = SeededGenerator(seed: 0xA71D_F600)
        let clip = UUID()
        for _ in 0..<300 {
            var draft = RecordingClipSpeedDraft()
            precondition(draft.propose(Double.random(in: 0.25...4, using: &generator), forClipID: clip),
                         "outside a drag a change applies immediately")
            draft.begin()
            let ticks = (0..<Int.random(in: 1...20, using: &generator)).map { _ in Double.random(in: 0.25...4, using: &generator) }
            for speed in ticks {
                precondition(!draft.propose(speed, forClipID: clip), "a71df60: a drag tick must be held, not applied")
                precondition(draft.speed(forClipID: clip) == speed, "the slider shows the dragged value")
            }
            guard let change = draft.end() else { preconditionFailure("the release applies the held change") }
            precondition(change.clipID == clip && change.speed == ticks.last!, "only the final speed is applied")
            precondition(draft.end() == nil, "the held change is applied exactly once")
        }
        print("speed drag: 300 random drags, one applied change each")
    }
}
