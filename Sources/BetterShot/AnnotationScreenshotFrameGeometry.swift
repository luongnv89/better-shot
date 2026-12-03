//
//  AnnotationScreenshotFrameGeometry.swift
//  BetterShot
//

import CoreGraphics

/// Shared preview/export geometry for the rounded screenshot and its optional
/// outer border. Keeping both paths together prevents the border from drifting
/// away from the screenshot's per-corner alignment treatment.
nonisolated struct AnnotationScreenshotFrameGeometry {
    let imageRect: CGRect
    let cardRect: CGRect
    let imageCornerRadii: PerCornerRadii
    let cardCornerRadii: PerCornerRadii
    let borderWidth: CGFloat
    /// The device frame drawn instead of the border, in this geometry's space.
    let deviceFrame: AnnotationDeviceFrameGeometry?

    /// `multipliers` come from the layout the rects were taken from
    /// (`AnnotationBackgroundLayout.cornerRadiusMultipliers(for:)`).
    init(
        imageRect: CGRect,
        cardRect: CGRect,
        settings: AnnotationBackgroundSettings,
        cornerMultipliers multipliers: AnnotationCornerMultipliers
    ) {
        self.imageRect = imageRect
        self.cardRect = cardRect
        deviceFrame = nil

        let horizontalInset = max(0, (cardRect.width - imageRect.width) / 2)
        let verticalInset = max(0, (cardRect.height - imageRect.height) / 2)
        borderWidth = settings.border.isVisible
            ? min(horizontalInset, verticalInset)
            : 0

        // Fill makes the screenshot the whole canvas, so rounding it would
        // uncover the canvas corners it is meant to cover.
        let baseImageRadius = settings.requiresCanvasLayout && settings.fixedCanvasSize?.scaling != .fill
            ? max(0, settings.cornerRadius) * min(imageRect.width, imageRect.height)
            : 0
        imageCornerRadii = PerCornerRadii(
            topLeft: baseImageRadius * multipliers.topLeft,
            topRight: baseImageRadius * multipliers.topRight,
            bottomLeft: baseImageRadius * multipliers.bottomLeft,
            bottomRight: baseImageRadius * multipliers.bottomRight
        )

        // A rounded outer border stays concentric with the clipped screenshot:
        // add the ring width to rounded corners, while intentionally square
        // corners (including stuck canvas edges) remain square.
        let baseCardRadius = baseImageRadius > 0 ? baseImageRadius + borderWidth : 0
        cardCornerRadii = PerCornerRadii(
            topLeft: baseCardRadius * multipliers.topLeft,
            topRight: baseCardRadius * multipliers.topRight,
            bottomLeft: baseCardRadius * multipliers.bottomLeft,
            bottomRight: baseCardRadius * multipliers.bottomRight
        )
    }

    var imagePath: CGPath {
        PerCornerRadii.path(in: imageRect, radii: imageCornerRadii)
    }

    var cardPath: CGPath {
        PerCornerRadii.path(in: cardRect, radii: cardCornerRadii)
    }

    /// The exporter's shadow caster is clipped outside this slightly expanded
    /// path. The one-pixel outset removes antialiased caster residue without
    /// visibly separating the soft shadow from the card.
    var imageShadowKnockoutPath: CGPath {
        shadowKnockoutPath(rect: imageRect, radii: imageCornerRadii)
    }

    var cardShadowKnockoutPath: CGPath {
        shadowKnockoutPath(rect: cardRect, radii: cardCornerRadii)
    }

    private func shadowKnockoutPath(rect: CGRect, radii: PerCornerRadii) -> CGPath {
        let outset: CGFloat = 1
        return PerCornerRadii.path(
            in: rect.insetBy(dx: -outset, dy: -outset),
            radii: radii.outset(by: outset)
        )
    }
}

extension AnnotationScreenshotFrameGeometry {
    /// The live canvas's geometry, in view points. With a device frame the
    /// screenshot clip and the card come from the frame, scaled from the
    /// screenshot's own metrics so the canvas matches the export at any zoom.
    static func forCanvas(
        imageRect: CGRect,
        contentSize: CGSize,
        cardRect: CGRect,
        settings: AnnotationBackgroundSettings,
        cornerMultipliers: AnnotationCornerMultipliers
    ) -> AnnotationScreenshotFrameGeometry {
        guard let metrics = settings.deviceFrameMetrics(for: contentSize), imageRect.width > 0 else {
            return AnnotationScreenshotFrameGeometry(imageRect: imageRect, cardRect: cardRect, settings: settings,
                                                     cornerMultipliers: cornerMultipliers)
        }
        return AnnotationScreenshotFrameGeometry(deviceFrame: AnnotationDeviceFrameGeometry(
            metrics: metrics.scaled(by: imageRect.width / contentSize.width), screenRect: imageRect))
    }

    init(deviceFrame: AnnotationDeviceFrameGeometry) {
        imageRect = deviceFrame.screenRect
        cardRect = deviceFrame.frameRect
        let radii = deviceFrame.screenRadii
        imageCornerRadii = PerCornerRadii(topLeft: radii.top, topRight: radii.top,
                                          bottomLeft: radii.bottom, bottomRight: radii.bottom)
        cardCornerRadii = PerCornerRadii(topLeft: 0, topRight: 0, bottomLeft: 0, bottomRight: 0)
        borderWidth = 0
        self.deviceFrame = deviceFrame
    }
}
