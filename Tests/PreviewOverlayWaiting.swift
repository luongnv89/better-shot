import AppKit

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

/// Shows `url` and keeps its preview panel centered under the live pointer for `duration`, then returns the
/// panel so the caller can check that the card is still in the deck.
///
/// `PreviewOverlay` pauses Hide After while `NSEvent.mouseLocation` is inside the panel. Only the user moves
/// that pointer, and the dismissal timer shares the main actor with this loop. After a main-thread stall the
/// timer can run first, see a pointer the user moved off the panel, and correctly dismiss the card. A trial
/// counts only when every sample found the pointer inside the visible panel and no gap between samples reached
/// the timer's 100 ms tick. Other trials are discarded and retried, never passed. During a counted trial a gate
/// that ignores the pointer still removes the card, so the caller's check still fails.
@MainActor
func holdPreviewUnderLivePointer(_ url: URL, attempts: Int = 5,
                                 for duration: Duration = .milliseconds(350)) async throws -> NSPanel {
    let overlay = PreviewOverlay.shared
    for _ in 0..<attempts {
        try await waitForPreviewPanelsToOrderOut()
        overlay.show(url: url)
        let panels = visiblePreviewPanels()
        guard panels.count == 1, let panel = panels[0] as? NSPanel else {
            preconditionFailure("Showing a preview must present exactly one visible preview panel")
        }
        if try await keepUnderLivePointer(panel, while: url, for: duration) { return panel }
        overlay.remove(url)
    }
    preconditionFailure("No hover trial of \(attempts) counted: the pointer left the panel or the main thread stalled")
}

/// Re-centers `panel` under the pointer every 10 ms. Returns whether the trial counts: the pointer stayed over
/// the visible panel at every sample after the first move, with no stall long enough to skip a dismissal tick.
@MainActor
private func keepUnderLivePointer(_ panel: NSWindow, while url: URL, for duration: Duration) async throws -> Bool {
    let clock = ContinuousClock()
    let end = clock.now.advanced(by: duration)
    var previous: ContinuousClock.Instant?
    var counted = true
    while true {
        let now = clock.now, mouse = NSEvent.mouseLocation
        let present = PreviewOverlay.shared.items.contains(url)
        if let previous {
            if !panel.frame.contains(mouse) || now - previous >= .milliseconds(100) { counted = false }
            if present && !panel.isVisible { counted = false }
        }
        guard present, now < end else { return counted }
        panel.setFrameOrigin(NSPoint(x: mouse.x - panel.frame.width / 2, y: mouse.y - panel.frame.height / 2))
        previous = now
        try await Task.sleep(for: .milliseconds(10))
    }
}

/// Waits for panels from a dismissed preview to finish ordering out; `dismiss()` defers that to a task.
@MainActor
private func waitForPreviewPanelsToOrderOut() async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(1))
    while !visiblePreviewPanels().isEmpty, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
private func visiblePreviewPanels() -> [NSWindow] {
    NSApp.windows.filter { $0.identifier?.rawValue == "BetterShot.CaptureOverlay" && $0.isVisible }
}
