import AppKit

/// Show BetterShot fronts a regular window, never a capture panel or a borderless overlay.
@main @MainActor
enum AppWindowPickerCheck {
    static func main() {
        _ = NSApplication.shared
        let frame = NSRect(x: -10_000, y: -10_000, width: 120, height: 80)
        let panel = NSPanel(contentRect: frame, styleMask: [.titled, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        let overlay = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let editor = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let settings = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let closed = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let windows = [panel, overlay, editor, settings, closed]
        windows.forEach { $0.isReleasedWhenClosed = false }
        defer { windows.forEach { $0.close() } }

        precondition(AppWindowPicker.target(in: []) == nil)
        precondition(AppWindowPicker.target(in: windows) == nil, "Nothing on screen falls back to Settings")
        [panel, overlay, editor, settings].forEach { $0.orderFrontRegardless() }
        precondition(AppWindowPicker.target(in: windows) === editor, "Skip panels and overlays")
        precondition(AppWindowPicker.target(in: [settings, editor]) === settings, "Front-to-back order wins")
        precondition(AppWindowPicker.target(in: [panel, overlay]) == nil, "Panels and overlays never count")
        editor.orderOut(nil)
        precondition(AppWindowPicker.target(in: windows) === settings, "Closed windows are skipped")
        settings.orderOut(nil)
        precondition(AppWindowPicker.target(in: windows) == nil, "Only panels left falls back to Settings")
        print("PASS Show BetterShot picks the frontmost titled window and skips panels, overlays, and closed windows")
    }
}
