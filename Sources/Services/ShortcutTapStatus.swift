import Foundation

/// Whether BetterShot's global shortcut event tap is listening, and why not.
/// Pure, so `ShortcutTapStatusCheck` can cover every state (#44).
enum ShortcutTapStatus: Equatable, Sendable {
    case active
    /// Accessibility access is not granted, so no tap can be created.
    case needsAccessibility
    /// Access is granted but macOS refused the tap.
    case tapUnavailable
    /// A shortcut recorder in Settings is listening for keys.
    case paused
    /// `BETTERSHOT_TESTING=1`: never listen.
    case testing

    enum Repair: Equatable, Sendable {
        case none, register, reenable
    }

    /// What Settings > Shortcuts > Access explains under the Accessibility row.
    enum AccessNotice: Equatable, Sendable {
        /// Access is allowed but macOS refused the tap: offer Try Again.
        case tapUnavailable
        /// The user asked for access and BetterShot is still untrusted after
        /// `staleGrantAfterChecks` health checks. macOS ties a grant to the
        /// app's signature, so a grant made for another copy (another team's
        /// build with the same bundle ID) shows the switch as on in System
        /// Settings while this copy stays untrusted.
        case staleGrant
    }

    /// Health checks (5 s apart, so about 30 s) BetterShot waits after an
    /// access request before suggesting a stale grant. A first-time user is
    /// usually still answering the macOS prompt or finding the switch.
    nonisolated static let staleGrantAfterChecks = 6

    /// The count after one health check: nil before a request and once access
    /// is granted, else one more, capped so Settings stops re-rendering.
    nonisolated static func untrustedChecks(after count: Int?, trusted: Bool) -> Int? {
        guard let count, !trusted else { return nil }
        return min(count + 1, staleGrantAfterChecks)
    }

    /// `untrustedChecksSinceRequest` is nil until the user asks for access.
    nonisolated static func accessNotice(status: Self, untrustedChecksSinceRequest: Int?) -> AccessNotice? {
        switch status {
        case .tapUnavailable: .tapUnavailable
        case .needsAccessibility:
            (untrustedChecksSinceRequest ?? 0) >= staleGrantAfterChecks ? .staleGrant : nil
        case .active, .paused, .testing: nil
        }
    }

    nonisolated static func resolve(testing: Bool, recording: Bool, trusted: Bool, tapCreated: Bool) -> Self {
        if testing { return .testing }
        if recording { return .paused }
        if !trusted { return .needsAccessibility }
        return tapCreated ? .active : .tapUnavailable
    }

    /// What the periodic health check does. Shortcuts come back once access is
    /// granted, or after macOS drops the tap, without the user having to bring
    /// BetterShot to the front or relaunch it.
    nonisolated static func repair(status: Self, trusted: Bool, tapValid: Bool, tapEnabled: Bool) -> Repair {
        switch status {
        case .testing, .paused: .none
        case .needsAccessibility: trusted ? .register : .none
        case .tapUnavailable: .register
        case .active:
            if !trusted || !tapValid { .register } else if !tapEnabled { .reenable } else { .none }
        }
    }
}
