import AppKit

/// The region selector's window. It is a non-activating panel so it takes key
/// focus (Esc, Return, Space) without activating BetterShot: activating the app
/// would make macOS leave another app's full-screen Space for the desktop (#43).
final class CaptureOverlayPanel: NSPanel {
    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask,
                  backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style.union(.nonactivatingPanel),
                   backing: backingStoreType, defer: flag)
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
    }

    /// The selector window for one screen. Kept here, and used by
    /// `RegionSelectionOverlay`, so `CaptureOverlayWindowBehaviorCheck` checks
    /// the window the selector really opens.
    static func makeSelectorWindow(frame: NSRect) -> CaptureOverlayPanel {
        let window = CaptureOverlayPanel(contentRect: frame, styleMask: .borderless,
                                         backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)))
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = CaptureOverlayWindowBehavior.overlay
        return window
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cursorUpdate(with event: NSEvent) {
        // Swallow cursor updates — the selection view manages the cursor itself.
    }
}
