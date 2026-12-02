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

/// Property for 04f608c (public bucket URLs with userinfo were accepted and could
/// leak credentials into share links): adding a user or user:password to an
/// otherwise valid https origin always yields .invalidHost.
@main
enum Bug04f608cPublicURLUserinfoPropertyCheck {
    static func label(_ generator: inout SeededGenerator) -> String {
        let letters = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        let count = Int.random(in: 1...10, using: &generator)
        return String((0..<count).map { _ in letters.randomElement(using: &generator)! })
    }

    static func isInvalidHost(_ problem: ShareBundle.PublicBaseURLProblem?) -> Bool {
        if case .invalidHost? = problem { return true }
        return false
    }

    static func main() {
        precondition(isInvalidHost(ShareBundle.validatePublicBaseURL("https://user:pass@cdn.example.com")),
                     "04f608c: userinfo must be rejected")
        var generator = SeededGenerator(seed: 0x04F6_08C0)
        for _ in 0..<300 {
            let host = (0..<Int.random(in: 2...4, using: &generator)).map { _ in label(&generator) }.joined(separator: ".")
            let path = Bool.random(using: &generator) ? "" : "/" + label(&generator)
            let clean = "https://\(host)\(path)"
            precondition(ShareBundle.validatePublicBaseURL(clean) == nil, "a plain origin must validate: \(clean)")
            let userinfo = Bool.random(using: &generator) ? label(&generator) : "\(label(&generator)):\(label(&generator))"
            let leaky = "https://\(userinfo)@\(host)\(path)"
            precondition(isInvalidHost(ShareBundle.validatePublicBaseURL(leaky)), "userinfo must be rejected: \(leaky)")
        }
        print("public base URL userinfo: 300 random origins")
    }
}
