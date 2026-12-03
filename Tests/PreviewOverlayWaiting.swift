import Foundation

@testable import BetterShot

/// Waits for Hide After to remove a preview card, and returns whether it left the deck.
///
/// The dismissal task starts its countdown when it first runs on the main actor, so a
/// window-server stall while a new panel draws can push removal past any fixed sleep.
/// When dismissal is expected, poll up to `timeout`, far above the short delays the checks
/// set; a card that Keep holds never leaves, so the check still fails. When the card must
/// stay, wait the fixed `hold` interval instead.
@MainActor
func waitForHideAfter(_ url: URL, expectDismissal: Bool = true,
                      timeout: Duration = .seconds(5), hold: Duration = .milliseconds(250)) async throws -> Bool {
    guard expectDismissal else {
        try await Task.sleep(for: hold)
        return !PreviewOverlay.shared.items.contains(url)
    }
    let deadline = ContinuousClock.now.advanced(by: timeout)
    while PreviewOverlay.shared.items.contains(url), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    return !PreviewOverlay.shared.items.contains(url)
}
