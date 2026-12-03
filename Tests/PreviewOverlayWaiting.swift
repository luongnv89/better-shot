import Foundation

@testable import BetterShot

/// Waits for Hide After to remove a preview card, and returns whether it left the deck.
///
/// The dismissal task starts its countdown when it first runs on the main actor, so a
/// window-server stall while a new panel draws can push removal past any fixed sleep.
/// When dismissal is expected, poll until a bound kept below the shortest delay Settings
/// offers: a card that Keep holds, or one that ignores the short test delay and waits for a
/// real setting, still fails the check. When the card must stay, wait the fixed `hold`.
@MainActor
func waitForHideAfter(_ url: URL, expectDismissal: Bool = true,
                      hold: Duration = .milliseconds(250)) async throws -> Bool {
    guard expectDismissal else {
        try await Task.sleep(for: hold)
        return !PreviewOverlay.shared.items.contains(url)
    }
    let bound = Duration.seconds(AppPreferences.overlayDismissRange.lowerBound) - .milliseconds(500)
    let deadline = ContinuousClock.now.advanced(by: bound)
    while PreviewOverlay.shared.items.contains(url), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    return !PreviewOverlay.shared.items.contains(url)
}
