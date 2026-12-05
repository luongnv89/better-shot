import AppKit

/// Capture overlays must join a native full-screen app's Space (#43).
@main @MainActor
enum CaptureOverlayWindowBehaviorCheck {
    static func main() {
        _ = NSApplication.shared
        let behaviors: [(String, NSWindow.CollectionBehavior)] = [
            ("overlay", CaptureOverlayWindowBehavior.overlay),
            ("countdown", CaptureOverlayWindowBehavior.countdown)
        ]
        for (name, behavior) in behaviors {
            precondition(behavior.contains(.canJoinAllSpaces), "\(name) shows on every Space")
            precondition(behavior.contains(.fullScreenAuxiliary), "\(name) joins a full-screen app's Space")
            precondition(!behavior.contains(.fullScreenPrimary), "\(name) is never a full-screen window itself")
            precondition(!behavior.contains(.fullScreenNone), "\(name) never opts out of full-screen Spaces")
            precondition(!behavior.contains(.moveToActiveSpace), "\(name) never conflicts with canJoinAllSpaces")
        }
        precondition(CaptureOverlayWindowBehavior.countdown.isSuperset(of: [.stationary, .ignoresCycle]),
                     "The countdown stays put during Expose and out of the window cycle")

        let frame = NSRect(x: -10_000, y: -10_000, width: 120, height: 80)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        for target in [window, panel] {
            target.isReleasedWhenClosed = false
            defer { target.close() }
            for (name, behavior) in behaviors {
                target.collectionBehavior = behavior
                precondition(target.collectionBehavior == behavior, "AppKit keeps the \(name) behaviour as set")
            }
        }
        let overlay = CaptureOverlayPanel(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        overlay.isReleasedWhenClosed = false
        defer { overlay.close() }
        precondition(overlay.styleMask.contains(.nonactivatingPanel),
                     "The selector takes focus without activating BetterShot, which would leave a full-screen Space")
        precondition(overlay.canBecomeKey && !overlay.hidesOnDeactivate && !overlay.becomesKeyOnlyIfNeeded,
                     "The region selector still receives Esc, Return and Space while another app is active")

        print("PASS capture overlay and countdown windows join full-screen Spaces on every display")
    }
}
