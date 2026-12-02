import AppKit

/// Chooses the window Show BetterShot brings forward.
enum AppWindowPicker {
    /// The first titled, non-panel window that is on screen or minimized. Capture
    /// panels (deck, pins, toasts, capture bar) and borderless overlays never count.
    @MainActor
    static func target(in windows: [NSWindow]) -> NSWindow? {
        windows.first { !($0 is NSPanel) && $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized) }
    }
}
