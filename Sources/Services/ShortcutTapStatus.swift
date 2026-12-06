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
