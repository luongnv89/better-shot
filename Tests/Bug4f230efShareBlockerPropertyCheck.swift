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

/// Property for 4f230ef ("Share uploaded with the toggle off"): shareBlocker is
/// nil exactly when every credential field is filled in and uploads are enabled.
@main
enum Bug4f230efShareBlockerPropertyCheck {
    static func credentials(_ fields: [String], enabled: Bool) -> R2Credentials {
        R2Credentials(accountID: fields[0], bucket: fields[1], publicBaseURL: fields[2],
                      useDirectLinks: false, accessKeyID: fields[3], secretAccessKey: fields[4],
                      enabled: enabled, jurisdiction: .standard)
    }

    static func main() {
        let configured = ["acct", "bucket", "https://share.example.com", "key", "secret"]
        precondition(credentials(configured, enabled: false).shareBlocker != nil,
                     "4f230ef: configured credentials with uploads off must block Share")
        precondition(credentials(configured, enabled: true).shareBlocker == nil)
        var generator = SeededGenerator(seed: 0x4F23_0EF0)
        for _ in 0..<500 {
            let fields = configured.map { Bool.random(using: &generator) ? $0 : "" }
            let enabled = Bool.random(using: &generator)
            let allFilled = fields.allSatisfy { !$0.isEmpty }
            let blocker = credentials(fields, enabled: enabled).shareBlocker
            precondition((blocker == nil) == (allFilled && enabled),
                         "fields \(fields) enabled \(enabled) gave blocker \(String(describing: blocker))")
        }
        print("share blocker: 500 random credential sets")
    }
}
