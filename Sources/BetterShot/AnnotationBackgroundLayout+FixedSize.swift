//
//  AnnotationBackgroundLayout+FixedSize.swift
//  BetterShot
//

import CoreGraphics

extension AnnotationBackgroundSettings {
    /// The screenshot border in screenshot pixels. Fill makes the screenshot
    /// itself cover a fixed canvas, so it draws no border, as it draws no
    /// rounded corners; a ring there would show on two edges and crop on two.
    nonisolated func screenshotBorderThickness(for contentSize: CGSize) -> CGFloat {
        fixedCanvasSize?.scaling == .fill ? 0 : border.pixelThickness(for: contentSize)
    }
}

extension AnnotationBackgroundLayout {
    /// The canvas is exactly the target. Fit scales the card (screenshot plus
    /// border) to the largest size inside the padded canvas; Fill scales the
    /// screenshot, without a border, to cover the whole canvas and ignores
    /// padding, leaving the canvas to crop it.
    /// The renderer draws this card as placed, without the native-size pixel
    /// snap, and resamples the screenshot with high-quality interpolation.
    nonisolated static func makeFixedSize(
        contentSize: CGSize,
        target: AnnotationCanvasSize,
        settings: AnnotationBackgroundSettings
    ) -> AnnotationBackgroundLayout {
        let borderThickness = settings.screenshotBorderThickness(for: contentSize)
        let frameInsets = settings.deviceFrameMetrics(for: contentSize)?.insets
        let cardSize = frameInsets?.frameRect(around: CGRect(origin: .zero, size: contentSize)).size ?? CGSize(
            width: contentSize.width + borderThickness * 2,
            height: contentSize.height + borderThickness * 2
        )
        let placed = placeFixedCard(cardSize: cardSize, target: target, settings: settings)
        let scaledBorder = borderThickness * placed.scale
        return AnnotationBackgroundLayout(
            canvasSize: target.cgSize,
            cardRect: placed.cardRect,
            imageRect: frameInsets?.scaled(by: placed.scale).screenRect(in: placed.cardRect)
                ?? placed.cardRect.insetBy(dx: scaledBorder, dy: scaledBorder),
            padding: placed.padding,
            contentScale: placed.scale
        )
    }

    /// Scales a card of `cardSize` into the exact canvas, Fit or Fill, and
    /// places it by alignment and offset.
    nonisolated static func placeFixedCard(
        cardSize: CGSize,
        target: AnnotationCanvasSize,
        settings: AnnotationBackgroundSettings
    ) -> AnnotationCardPlacement {
        let canvasSize = target.cgSize
        let alignment = settings.effectiveCanvasAlignment
        let padding: CGFloat
        let availableRect: CGRect
        switch target.scaling {
        case .fit:
            // Keep at least one pixel for the card, even at extreme padding on tiny canvases.
            let shortestEdge = min(canvasSize.width, canvasSize.height)
            padding = min(max(0, shortestEdge * settings.padding), (shortestEdge - 1) / 2)
            availableRect = paddedRect(canvasSize: canvasSize, padding: padding, alignment: alignment)
        case .fill:
            padding = 0
            availableRect = CGRect(origin: .zero, size: canvasSize)
        }

        let widthScale = availableRect.width / cardSize.width
        let heightScale = availableRect.height / cardSize.height
        let scale = target.scaling == .fit ? min(widthScale, heightScale) : max(widthScale, heightScale)
        let scaledCardSize = CGSize(width: cardSize.width * scale, height: cardSize.height * scale)
        let origin = CGPoint(
            x: alignedOrigin(
                availableRect.minX,
                slack: availableRect.width - scaledCardSize.width,
                factor: alignment.xFactor
            ),
            y: alignedOrigin(
                availableRect.minY,
                slack: availableRect.height - scaledCardSize.height,
                factor: alignment.yFactor
            )
        )
        let cardRect = CGRect(origin: offsetOrigin(origin, offset: settings.effectiveImageOffset,
                                                   canvasSize: canvasSize, cardSize: scaledCardSize),
                              size: scaledCardSize)
        return AnnotationCardPlacement(canvasSize: canvasSize, cardRect: cardRect, padding: padding, scale: scale)
    }

    /// The canvas minus padding on every edge the alignment does not stick to.
    private nonisolated static func paddedRect(
        canvasSize: CGSize,
        padding: CGFloat,
        alignment: AnnotationBackgroundAlignment
    ) -> CGRect {
        let paddingTop: CGFloat = alignment.sticksToTop ? 0 : padding
        let paddingBottom: CGFloat = alignment.sticksToBottom ? 0 : padding
        let paddingLeading: CGFloat = alignment.sticksToLeading ? 0 : padding
        let paddingTrailing: CGFloat = alignment.sticksToTrailing ? 0 : padding
        return CGRect(
            x: paddingLeading,
            y: paddingTop,
            width: canvasSize.width - paddingLeading - paddingTrailing,
            height: canvasSize.height - paddingTop - paddingBottom
        )
    }

    /// Round only the origin, never the size: a rounded size would change
    /// the aspect ratio and shift annotations, which scale from the width.
    /// The clamp wins over rounding (Fit slack is positive, Fill slack
    /// negative), so Fit stays inside the padded canvas and Fill covers it.
    private nonisolated static func alignedOrigin(_ minimum: CGFloat, slack: CGFloat, factor: CGFloat) -> CGFloat {
        let lower = minimum + min(0, slack)
        let upper = minimum + max(0, slack)
        return min(max((minimum + slack * factor).rounded(), lower), upper)
    }
}
