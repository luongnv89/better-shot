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

/// Property for a55853a (a held speed drag could commit to a different clip):
/// once a drag starts on a clip, proposals for any other clip are refused and
/// the release commits the last speed proposed for the first clip.
@main
enum BugA55853aSpeedDragSameClipPropertyCheck {
    static func main() {
        let a = UUID(), b = UUID()
        var pinned = RecordingClipSpeedDraft()
        pinned.begin()
        _ = pinned.propose(1.5, forClipID: a)
        _ = pinned.propose(2.0, forClipID: b)
        precondition(pinned.speed(forClipID: b) == nil, "a55853a: another clip never shows the dragged speed")
        let pinnedChange = pinned.end()
        precondition(pinnedChange?.clipID == a && pinnedChange?.speed == 1.5, "a55853a: the drag stays on its first clip")

        var generator = SeededGenerator(seed: 0xA558_53A0)
        let clips = (0..<4).map { _ in UUID() }
        for _ in 0..<300 {
            var draft = RecordingClipSpeedDraft()
            draft.begin()
            var first: UUID?
            var lastForFirst: Double?
            for _ in 0..<Int.random(in: 1...20, using: &generator) {
                let clip = clips.randomElement(using: &generator)!
                let speed = Double.random(in: 0.25...4, using: &generator)
                precondition(!draft.propose(speed, forClipID: clip), "proposals are held during a drag")
                if first == nil { first = clip }
                if clip == first { lastForFirst = speed }
                for other in clips where other != first {
                    precondition(draft.speed(forClipID: other) == nil, "only the drag's clip shows a held speed")
                }
            }
            let change = draft.end()
            precondition(change?.clipID == first && change?.speed == lastForFirst,
                         "the release commits the first clip's last speed")
        }
        print("speed drag clip lock: 300 random multi-clip drags")
    }
}
