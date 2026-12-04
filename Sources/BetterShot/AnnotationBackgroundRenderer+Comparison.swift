//
//  AnnotationBackgroundRenderer+Comparison.swift
//  BetterShot
//

import CoreGraphics

/// The export side of two-image layouts (#9). Image 2 gets its own border,
/// corners and shadow like the screenshot; the camera turns the pair as one
/// card. Without a comparison every helper returns what `compose` used before.
extension AnnotationBackgroundRenderer {
    /// Image 2 as `compose` draws it, in the bitmap's y-up space.
    nonisolated struct ComparisonPhoto {
        let image: CGImage
        let geometry: AnnotationScreenshotFrameGeometry

        func drawBacking(_ settings: AnnotationBackgroundSettings, castsShadow: Bool, in context: CGContext) {
            drawScreenshotFrameBacking(settings, geometry: geometry, castsShadow: castsShadow, context: context)
        }

        func drawImage(in context: CGContext) {
            AnnotationBackgroundRenderer.drawImage(image, in: geometry.imageRect, clippedTo: geometry.imagePath,
                                                   context: context)
        }
    }

    /// The settings and layout `compose` renders: a comparison hides the
    /// device frame and fits a Fill canvas.
    nonisolated static func resolvedLayout(
        _ settings: AnnotationBackgroundSettings,
        contentSize: CGSize,
        comparison: AnnotationComparisonImage?
    ) -> (settings: AnnotationBackgroundSettings, layout: AnnotationBackgroundLayout) {
        let resolved = settings.resolved(forComparison: comparison != nil)
        return (resolved, AnnotationBackgroundLayout.make(contentSize: contentSize, settings: resolved,
                                                          comparison: comparison?.layoutInput))
    }

    /// A single screenshot on a ratio canvas snaps to its native pixels; a
    /// comparison layout already places both images on whole pixels.
    nonisolated static func snapsToNativePixels(
        _ settings: AnnotationBackgroundSettings,
        _ layout: AnnotationBackgroundLayout
    ) -> Bool {
        settings.fixedCanvasSize == nil && layout.comparison == nil
    }

    /// The screenshot's card: its border ring, or its slot's card in a comparison.
    nonisolated static func primaryCardRect(
        _ layout: AnnotationBackgroundLayout,
        imageRect: CGRect,
        borderWidth: CGFloat,
        canvasHeight: Int
    ) -> CGRect {
        layout.comparison.map { flipped($0.primaryCard, canvasHeight: CGFloat(canvasHeight)) }
            ?? imageRect.insetBy(dx: -borderWidth, dy: -borderWidth)
    }

    nonisolated static func comparisonPhoto(
        _ comparison: AnnotationComparisonImage?,
        layout: AnnotationBackgroundLayout,
        settings: AnnotationBackgroundSettings,
        canvasHeight: Int
    ) -> ComparisonPhoto? {
        guard let comparison, let slots = layout.comparison else { return nil }
        return ComparisonPhoto(image: comparison.image, geometry: AnnotationScreenshotFrameGeometry(
            imageRect: flipped(slots.secondaryImage, canvasHeight: CGFloat(canvasHeight)),
            cardRect: flipped(slots.secondaryCard, canvasHeight: CGFloat(canvasHeight)),
            settings: settings, cornerMultipliers: layout.secondaryCornerMultipliers(for: settings)
        ))
    }

    /// What the camera turns around, top-left origin: the screenshot, or the pair as one card.
    nonisolated static func cameraPivotRect(
        _ layout: AnnotationBackgroundLayout,
        imageRect: CGRect,
        canvasHeight: Int
    ) -> CGRect {
        layout.comparison == nil ? flipped(imageRect, canvasHeight: CGFloat(canvasHeight)) : layout.cardRect
    }
}
