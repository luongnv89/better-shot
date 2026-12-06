import SwiftUI

/// Shown under Settings > Shortcuts > Access while shortcuts can't start, with
/// the way out beside the message (#44).
struct ShortcutsInactiveNotice: View {
    let permissions: OnboardingPermissions

    /// Nil while shortcuts work, or before the user has asked for access.
    static func notice(for permissions: OnboardingPermissions) -> ShortcutTapStatus.AccessNotice? {
        ShortcutTapStatus.accessNotice(status: ShortcutService.shared.tapStatus,
                                       requestedAccess: permissions.attempted.contains(.accessibility))
    }

    var body: some View {
        switch Self.notice(for: permissions) {
        case .tapUnavailable:
            VStack(alignment: .leading, spacing: 6) {
                Text("Access is allowed, but shortcuts aren’t active. "
                     + "Try again, or save your work, then quit and reopen BetterShot.")
                Button("Try Again") {
                    ShortcutService.shared.registerAll()
                    permissions.refresh()
                }
                .controlSize(.small)
            }
        case .staleGrant:
            Text("Shortcuts are still off. If BetterShot is already turned on in "
                 + "Privacy & Security \u{203A} Accessibility, macOS saved that access for a different copy "
                 + "of BetterShot. Select BetterShot in that list, remove it with the minus button, "
                 + "then add this copy with the plus button and turn it on.")
        case nil:
            EmptyView()
        }
    }
}
