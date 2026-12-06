import SwiftUI

/// Shown under Settings > Shortcuts > Access when access is allowed but macOS
/// refused the shortcut listener, with a retry beside the message (#44).
struct ShortcutsInactiveNotice: View {
    let permissions: OnboardingPermissions

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Access is allowed, but shortcuts aren’t active. "
                 + "Try again, or save your work, then quit and reopen BetterShot.")
            Button("Try Again") {
                ShortcutService.shared.registerAll()
                permissions.refresh()
            }
            .controlSize(.small)
        }
    }
}
