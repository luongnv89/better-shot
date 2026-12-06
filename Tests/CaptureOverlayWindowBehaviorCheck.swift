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
        let overlay = CaptureOverlayPanel.makeSelectorWindow(frame: frame)
        overlay.isReleasedWhenClosed = false
        defer { overlay.close() }
        precondition(overlay.collectionBehavior == CaptureOverlayWindowBehavior.overlay,
                     "The selector window uses the shared overlay behaviour")
        precondition(overlay.styleMask.contains(.nonactivatingPanel),
                     "The selector takes focus without activating BetterShot, which would leave a full-screen Space")
        precondition(overlay.canBecomeKey && !overlay.hidesOnDeactivate && !overlay.becomesKeyOnlyIfNeeded,
                     "The region selector still receives Esc, Return and Space while another app is active")

        checkCallSites()

        print("PASS capture overlay and countdown windows join full-screen Spaces on every display")
    }

    /// The call sites must use the checked window and never activate BetterShot:
    /// activating the app makes macOS leave a full-screen Space (#43).
    private static func checkCallSites() {
        let selector = source("Sources/Capture/RegionSelectionOverlay.swift")
        precondition(selector.contains("CaptureOverlayPanel.makeSelectorWindow("),
                     "RegionSelectionOverlay opens the checked selector window")
        precondition(!selector.contains(".fullScreenPrimary"), "The selector never keeps out of full-screen Spaces")
        precondition(!selector.contains("NSApp.activate"), "Opening the selector never activates BetterShot")

        let presenter = source("Sources/BetterShot/RecordingBarPresenter.swift")
        guard let start = presenter.range(of: "func showPicker(") else {
            preconditionFailure("RecordingBarPresenter.showPicker exists")
        }
        let rest = presenter[start.upperBound...]
        let showPicker = rest[..<(rest.range(of: "\n    }\n")?.lowerBound ?? rest.endIndex)]
        precondition(!showPicker.contains("NSApp.activate"), "Opening the capture bar never activates BetterShot")
    }

    private static func source(_ path: String) -> String {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            preconditionFailure("Run from the repository root: \(path) is unreadable")
        }
        return text
    }
}
