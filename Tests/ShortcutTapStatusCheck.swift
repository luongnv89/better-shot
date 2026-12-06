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
        // Settings explains a stale grant only once the user has asked for access
        // and BetterShot still isn't trusted; a first-time user sees no warning.
        for requested in bools {
            let notice = { Status.accessNotice(status: $0, requestedAccess: requested) }
            precondition(notice(.tapUnavailable) == .tapUnavailable)
            precondition(notice(.needsAccessibility) == (requested ? .staleGrant : nil))
            precondition(notice(.active) == nil)
            precondition(notice(.paused) == nil)
            precondition(notice(.testing) == nil)
        }
        print("ShortcutTapStatusCheck: tap status, self-repair and access notice verified")
    }
}
