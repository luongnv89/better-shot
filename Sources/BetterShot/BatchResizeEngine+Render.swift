//
//  BatchResizeEngine+Render.swift
//  BetterShot
//
//  The production renderer for batch resize: the image editor's export path
//  with a fixed canvas, so a batch copy matches what the editor exports at
//  that size. `AnnotationRenderer.render` only reads the source and writes
//  the destination through a staging file, so a failed image leaves nothing
//  behind.
//

import Foundation
import UniformTypeIdentifiers

extension BatchResizeEngine {
    /// The look a batch applies: the chosen background and nothing else. Like
    /// the Tauri batch resize, the screenshot gets no padding, rounded
    /// corners, shadow, border, or frame; `.none` leaves the canvas
    /// transparent where the screenshot does not cover it.
    static func settings(background: AnnotationBackgroundStyle) -> AnnotationBackgroundSettings {
        var settings = AnnotationBackgroundSettings()
        settings.style = background
        settings.padding = 0
        settings.cornerRadius = 0
        settings.shadow = 0
        return settings
    }

    /// Resizes every source to `target` as lossless PNGs on `background`.
    /// `background`'s own canvas size is replaced by `target`. Call it off
    /// the main thread; it renders one image at a time. `isCancelled` is read
    /// before each image; once it returns true, the image being rendered
    /// finishes and every later one fails with `cancelledMessage`.
    nonisolated static func run(
        sources: [URL],
        target: AnnotationCanvasSize,
        background: AnnotationBackgroundSettings,
        outputDirectory: URL,
        isCancelled: @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> Report {
        var settings = background
        settings.fixedCanvasSize = target
        return run(
            sources: sources,
            target: target,
            outputDirectory: outputDirectory,
            render: { source, destination in
                if isCancelled() { throw Cancelled() }
                try AnnotationRenderer.render(
                    sourceURL: source,
                    shapes: [],
                    backgroundSettings: settings,
                    destinationURL: destination,
                    contentType: .png
                )
            },
            progress: progress
        )
    }
}
