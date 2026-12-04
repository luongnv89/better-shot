//
//  BatchResizeWindowController.swift
//  BetterShot
//
//  The Batch Resize window (#12). One store lives for the app session, so a
//  batch's results are still there when the window reopens.
//

import AppKit
import SwiftUI

@MainActor
final class BatchResizeWindowController: NSWindowController, NSWindowDelegate {
    static let shared = BatchResizeWindowController(store: BatchResizeStore())

    let store: BatchResizeStore

    init(store: BatchResizeStore) {
        self.store = store
        super.init(window: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Shows the window and adds `sources` to the batch. While a batch runs
    /// they wait for the next one.
    func open(sources: [URL] = [], on screen: NSScreen? = nil) {
        store.add(sources)
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: BatchResizeView(store: store)))
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.title = "Batch Resize"
            window.setContentSize(NSSize(width: 980, height: 660))
            window.contentMinSize = BatchResizeView.minimumSize
            window.isReleasedWhenClosed = false
            window.delegate = self
            if let screen = screen ?? NSScreen.main {
                window.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - window.frame.width / 2,
                    y: screen.visibleFrame.midY - window.frame.height / 2))
            }
            self.window = window
            AppActivationPolicy.enter()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Closing cancels a running batch: the image in progress finishes and the
    /// rest are marked Cancelled.
    func windowWillClose(_ notification: Notification) {
        store.windowClosed()
        window = nil
        AppActivationPolicy.leave()
    }
}
