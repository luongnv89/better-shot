//
//  AnnotationBackgroundRenderer+DeviceFrame.swift
//  BetterShot
//

import CoreGraphics

/// The export side of device frames (#7). The frame is laid out top-left
/// first, like the live canvas, then flipped into the y-up bitmap here; with
/// no frame, `compose` takes its original border and corner path untouched.
extension AnnotationBackgroundRenderer {
    nonisolated struct ExportDeviceFrame {
        /// Canvas pixels, top-left origin.
        let geometry: AnnotationDeviceFrameGeometry
        let canvasHeight: CGFloat

        private var flip: CGAffineTransform {
            CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: canvasHeight)
        }

        /// Where the screenshot goes in the bitmap's y-up space.
        var imageRect: CGRect { geometry.screenRect.applying(flip) }

        var screenClipPath: CGPath { flipped(geometry.screenPath) }

        func flipped(_ path: CGPath) -> CGPath {
            var transform = flip
            return path.copy(using: &transform) ?? path
        }

        func drawChrome(_ layer: AnnotationDeviceFrameRenderer.Layer, in context: CGContext) {
            context.saveGState()
            context.concatenate(flip)
            AnnotationDeviceFrameRenderer.draw(geometry, layer: layer, in: context)
            context.restoreGState()
        }

        func drawDisplayBackground(_ settings: AnnotationBackgroundSettings, in context: CGContext) {
            context.saveGState()
            context.concatenate(flip)
            AnnotationBackgroundRenderer.drawDisplayBackground(settings, geometry: geometry, in: context)
            context.restoreGState()
        }
    }

    /// The canvas background inside a padded MacBook display (#8), fitted to
    /// the display as the canvas fill is fitted to the canvas. The context has
    /// a top-left origin: the export calls this inside its flip and the live
    /// canvas calls it directly, so both paint the same display.
    nonisolated static func drawDisplayBackground(
        _ settings: AnnotationBackgroundSettings,
        geometry: AnnotationDeviceFrameGeometry,
        in context: CGContext
    ) {
        guard settings.showsBackgroundInDisplay, geometry.metrics.display > 0 else { return }
        let display = geometry.displayRect
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(geometry.displayPath)
        context.clip()
        // The fill is drawn y-up, like the export's canvas.
        context.translateBy(x: 0, y: display.minY + display.maxY)
        context.scaleBy(x: 1, y: -1)
        drawFill(settings, canvasSize: display.size, in: display, context: context)
    }

    /// Places the frame on the canvas. The screenshot keeps its native size
    /// and snaps to whole pixels inside the frame's insets rounded up, the
    /// room the layout reserved, so the chrome never pushes it between
    /// pixels; a fixed canvas resamples it as placed. The chrome follows the
    /// snapped screenshot.
    nonisolated static func exportDeviceFrame(
        _ settings: AnnotationBackgroundSettings,
        layout: AnnotationBackgroundLayout,
        contentSize: CGSize,
        canvas canvasSize: CGSize
    ) -> ExportDeviceFrame? {
        guard let metrics = settings.deviceFrameMetrics(for: contentSize) else { return nil }
        let scaled = metrics.scaled(by: layout.contentScale)
        var screen = layout.imageRect
        if settings.fixedCanvasSize == nil {
            let insets = scaled.insets.wholePixels
            func snapped(_ origin: CGFloat, low: CGFloat, high: CGFloat) -> CGFloat {
                min(max(low, origin.rounded()), max(low, high))
            }
            screen = CGRect(
                x: snapped(screen.minX, low: insets.left, high: canvasSize.width - contentSize.width - insets.right),
                y: snapped(screen.minY, low: insets.top, high: canvasSize.height - contentSize.height - insets.bottom),
                width: contentSize.width,
                height: contentSize.height
            )
        }
        return ExportDeviceFrame(geometry: AnnotationDeviceFrameGeometry(metrics: scaled, screenRect: screen),
                                 canvasHeight: canvasSize.height)
    }

    /// The card under the screenshot: the frame's shadow and back chrome, or
    /// the original border and shadow when there is no frame.
    nonisolated static func drawCardBacking(
        _ settings: AnnotationBackgroundSettings,
        deviceFrame: ExportDeviceFrame?,
        geometry: AnnotationScreenshotFrameGeometry,
        castsShadow: Bool,
        context: CGContext
    ) {
        guard let deviceFrame else {
            drawScreenshotFrameBacking(settings, geometry: geometry, castsShadow: castsShadow, context: context)
            return
        }
        if castsShadow {
            drawShadow(
                path: deviceFrame.flipped(deviceFrame.geometry.outline),
                knockoutPath: deviceFrame.flipped(deviceFrame.geometry.outline(outset: 1)),
                settings: settings,
                context: context
            )
        }
        deviceFrame.drawChrome(.back, in: context)
        deviceFrame.drawDisplayBackground(settings, in: context)
    }

    /// The screenshot, then any chrome that sits over it (the Dynamic Island).
    nonisolated static func drawScreen(
        _ image: CGImage,
        in rect: CGRect,
        clip path: CGPath,
        frame deviceFrame: ExportDeviceFrame?,
        context: CGContext
    ) {
        drawImage(image, in: rect, clippedTo: path, context: context)
        deviceFrame?.drawChrome(.front, in: context)
    }
}
