import AppKit

/// Collection behaviour for the windows BetterShot shows while a capture or
/// recording is being set up: the region selector and the capture countdown.
enum CaptureOverlayWindowBehavior {
    // `.fullScreenAuxiliary` lets these windows join the Space of an app in
    // native full screen, so the user can capture that app without leaving
    // full screen. `.fullScreenPrimary` would instead make the overlay itself
    // a full-screen candidate and keep it off the full-screen app's Space.
    static let overlay: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

    /// The countdown also stays put during Exposé and out of the window cycle.
    static let countdown: NSWindow.CollectionBehavior = overlay.union([.stationary, .ignoresCycle])
}
