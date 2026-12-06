import Foundation

@main
struct ShortcutTapStatusCheck {
    static func main() {
        typealias Status = ShortcutTapStatus
        let bools = [false, true]
        for recording in bools { for trusted in bools { for created in bools {
            let resolve = { (testing: Bool, recording: Bool, trusted: Bool) in
                Status.resolve(testing: testing, recording: recording, trusted: trusted, tapCreated: created)
            }
            precondition(resolve(true, recording, trusted) == .testing)
            precondition(resolve(false, true, trusted) == .paused)
            precondition(resolve(false, false, false) == .needsAccessibility)
        } } }
        let granted = { Status.resolve(testing: false, recording: false, trusted: true, tapCreated: $0) }
        precondition(granted(false) == .tapUnavailable)
        precondition(granted(true) == .active)

        for trusted in bools { for valid in bools { for enabled in bools {
            let repair = { Status.repair(status: $0, trusted: trusted, tapValid: valid, tapEnabled: enabled) }
            // Never listen while testing or while a recorder field owns the keyboard.
            precondition(repair(.testing) == .none)
            precondition(repair(.paused) == .none)
            // #44: granting access later turns shortcuts on without a relaunch.
            precondition(repair(.needsAccessibility) == (trusted ? .register : .none))
            precondition(repair(.tapUnavailable) == .register)
            let expected: Status.Repair = !trusted || !valid ? .register : (enabled ? .none : .reenable)
            precondition(repair(.active) == expected)
        } } }
        // Settings suggests a stale grant only after the user asked for access and
        // BetterShot stayed untrusted for staleGrantAfterChecks health checks, so a
        // first-time user still answering the macOS prompt sees no warning.
        let threshold = Status.staleGrantAfterChecks
        precondition(threshold > 1)
        let checks: [Int?] = [nil, 0, 1, threshold - 1, threshold, threshold + 1]
        for count in checks {
            let notice = { Status.accessNotice(status: $0, untrustedChecksSinceRequest: count) }
            precondition(notice(.tapUnavailable) == .tapUnavailable)
            precondition(notice(.needsAccessibility) == ((count ?? 0) >= threshold ? .staleGrant : nil))
            precondition(notice(.active) == nil)
            precondition(notice(.paused) == nil)
            precondition(notice(.testing) == nil)
        }
        // The count starts at the request, stops at the threshold, and clears once trusted.
        precondition(Status.untrustedChecks(after: nil, trusted: false) == nil)
        precondition(Status.untrustedChecks(after: 0, trusted: false) == 1)
        precondition(Status.untrustedChecks(after: threshold, trusted: false) == threshold)
        precondition(Status.untrustedChecks(after: threshold - 1, trusted: true) == nil)
        var count: Int? = 0
        for _ in 1..<threshold { count = Status.untrustedChecks(after: count, trusted: false) }
        precondition(Status.accessNotice(status: .needsAccessibility, untrustedChecksSinceRequest: count) == nil)
        count = Status.untrustedChecks(after: count, trusted: false)
        let late = Status.accessNotice(status: .needsAccessibility, untrustedChecksSinceRequest: count)
        precondition(late == .staleGrant)
        print("ShortcutTapStatusCheck: tap status, self-repair and access notice verified")
    }
}
