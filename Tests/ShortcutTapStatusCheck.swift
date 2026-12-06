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
        print("ShortcutTapStatusCheck: tap status and self-repair verified")
    }
}
