import SwiftUI

/// Shown under Settings > Shortcuts > Access while shortcuts can't start, with
/// the way out beside the message (#44).
struct ShortcutsInactiveNotice: View {
    let permissions: OnboardingPermissions

    /// Nil while shortcuts work, or until access has stayed off for a while
    /// after the user asked for it.
    static func notice(for permissions: OnboardingPermissions) -> ShortcutTapStatus.AccessNotice? {
        let service = ShortcutService.shared
        return ShortcutTapStatus.accessNotice(status: service.tapStatus,
                                              untrustedChecksSinceRequest: service.untrustedChecksSinceRequest)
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
            Text("Shortcuts are still off. Turn BetterShot on in Privacy & Security \u{203A} Accessibility. "
                 + "If it’s already on, macOS saved that access for a different copy "
                 + "of BetterShot. Select BetterShot in that list, remove it with the minus button, "
                 + "then add this copy with the plus button and turn it on.")
        case nil:
            EmptyView()
        }
    }
}
