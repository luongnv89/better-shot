//
//  AnnotationBackgroundLayout.swift
//  BetterShot
//

import CoreGraphics

nonisolated struct AnnotationBackgroundLayout {
    let canvasSize: CGSize
    let cardRect: CGRect
    let imageRect: CGRect
    let padding: CGFloat
    /// Screenshot pixels per canvas pixel. Always 1 for ratio canvases, which
    /// keep the screenshot at native size; fixed sizes resample by this factor.
    let contentScale: CGFloat
    /// The two photo cards of a two-image layout (#9); `cardRect` then holds
    /// both. `imageRect` stays the screenshot's, wherever its slot is.
    var comparison: AnnotationComparisonSlots?

    static func make(contentSize: CGSize, settings: AnnotationBackgroundSettings) -> AnnotationBackgroundLayout {
        guard contentSize.width > 0, contentSize.height > 0 else {
            return AnnotationBackgroundLayout(
                canvasSize: .zero,
                cardRect: .zero,
                imageRect: .zero,
                padding: 0,
                contentScale: 1
            )
        }

        if let target = settings.fixedCanvasSize {
            return makeFixedSize(contentSize: contentSize, target: target, settings: settings)
        }

        guard settings.requiresCanvasLayout else {
            let contentRect = CGRect(origin: .zero, size: contentSize)
            return AnnotationBackgroundLayout(
                canvasSize: contentSize,
                cardRect: contentRect,
                imageRect: contentRect,
                padding: 0,
                contentScale: 1
            )
        }

        return makeRatioCanvas(contentSize: contentSize, settings: settings)
    }

    /// A canvas that grows around the native-size screenshot to the chosen ratio.
    private static func makeRatioCanvas(
        contentSize: CGSize,
        settings: AnnotationBackgroundSettings
    ) -> AnnotationBackgroundLayout {
        let borderThickness = settings.border.pixelThickness(for: contentSize)
        let frameInsets = settings.deviceFrameMetrics(for: contentSize)?.insets.wholePixels
        let cardSize = frameInsets?.frameRect(around: CGRect(origin: .zero, size: contentSize)).size ?? CGSize(
            width: contentSize.width + borderThickness * 2,
            height: contentSize.height + borderThickness * 2
        )
        let placed = placeRatioCard(
            cardSize: cardSize,
            paddingBasis: min(contentSize.width, contentSize.height),
            settings: settings
        )
        let imageRect = frameInsets?.screenRect(in: placed.cardRect, size: contentSize)
            ?? placed.cardRect.insetBy(dx: borderThickness, dy: borderThickness)

        return AnnotationBackgroundLayout(
            canvasSize: placed.canvasSize,
            cardRect: placed.cardRect,
            imageRect: imageRect,
            padding: placed.padding,
            contentScale: 1
        )
    }

    /// Grows the canvas to the chosen ratio around a card of `cardSize` and
    /// places the card by alignment and offset. Padding is a fraction of
    /// `paddingBasis`, the content's shortest edge.
    static func placeRatioCard(
        cardSize: CGSize,
        paddingBasis shortestEdge: CGFloat,
        settings: AnnotationBackgroundSettings
    ) -> AnnotationCardPlacement {
        let alignment = settings.effectiveCanvasAlignment
        let normalizedPadding: CGFloat
        if settings.usesCanvasLayout {
            normalizedPadding = settings.padding
        } else {
            // A border-only export should grow by exactly the outer ring, not
            // inherit the transparent breathing room used by camera effects.
            normalizedPadding = 0
        }
        let padding = max(0, shortestEdge * normalizedPadding)

        // Per-edge padding: stuck edges get zero padding
        let paddingTop: CGFloat = alignment.sticksToTop ? 0 : padding
        let paddingBottom: CGFloat = alignment.sticksToBottom ? 0 : padding
        let paddingLeading: CGFloat = alignment.sticksToLeading ? 0 : padding
        let paddingTrailing: CGFloat = alignment.sticksToTrailing ? 0 : padding

        let minimumSize = CGSize(
            width: cardSize.width + paddingLeading + paddingTrailing,
            height: cardSize.height + paddingTop + paddingBottom
        )
        let canvasSize = expandedSize(
            minimumSize,
            aspectRatio: settings.usesCanvasLayout ? settings.aspectRatio.value : nil
        )

        // Available rect accounts for per-edge padding
        let availableRect = CGRect(
            x: paddingLeading,
            y: paddingTop,
            width: canvasSize.width - paddingLeading - paddingTrailing,
            height: canvasSize.height - paddingTop - paddingBottom
        )
        let origin = CGPoint(
            x: availableRect.minX + max(0, availableRect.width - cardSize.width) * alignment.xFactor,
            y: availableRect.minY + max(0, availableRect.height - cardSize.height) * alignment.yFactor
        )
        let cardRect = CGRect(origin: offsetOrigin(origin, offset: settings.effectiveImageOffset,
                                                   canvasSize: canvasSize, cardSize: cardSize), size: cardSize)
        return AnnotationCardPlacement(canvasSize: canvasSize, cardRect: cardRect, padding: padding, scale: 1)
    }

    /// Moves an aligned card origin by the image offset: on each axis -1 reaches
    /// the left or top canvas edge, +1 the right or bottom edge, values between
    /// move in proportion, and 0 keeps the aligned origin exactly. A Fill card
    /// is larger than its canvas, so there the offset pans which part shows and
    /// the card still covers the canvas.
    static func offsetOrigin(_ aligned: CGPoint, offset: CGPoint, canvasSize: CGSize, cardSize: CGSize) -> CGPoint {
        CGPoint(
            x: offsetCoordinate(aligned.x, offset: offset.x, slack: canvasSize.width - cardSize.width),
            y: offsetCoordinate(aligned.y, offset: offset.y, slack: canvasSize.height - cardSize.height)
        )
    }

    private static func offsetCoordinate(_ aligned: CGFloat, offset: CGFloat, slack: CGFloat) -> CGFloat {
        guard offset != 0, offset.isFinite else { return aligned }
        let lower = min(0, slack)
        let upper = max(0, slack)
        let range = AnnotationBackgroundSettings.imageOffsetRange
        let fraction = min(max(offset, range.lowerBound), range.upperBound)
        let travel = max(0, fraction < 0 ? aligned - lower : upper - aligned)
        return min(max((aligned + fraction * travel).rounded(), lower), upper)
    }

    /// The alignment squares the corners on the edges it sticks to; once the
    /// card is offset, only while it still sits on that edge.
    func cornerRadiusMultipliers(for settings: AnnotationBackgroundSettings) -> AnnotationCornerMultipliers {
        let alignment = settings.effectiveCanvasAlignment
        guard settings.effectiveImageOffset != .zero else { return alignment.cornerMultipliers }
        let tolerance: CGFloat = 0.5
        let top = alignment.sticksToTop && cardRect.minY <= tolerance
        let bottom = alignment.sticksToBottom && cardRect.maxY >= canvasSize.height - tolerance
        let leading = alignment.sticksToLeading && cardRect.minX <= tolerance
        let trailing = alignment.sticksToTrailing && cardRect.maxX >= canvasSize.width - tolerance
        return AnnotationCornerMultipliers(
            topLeft: top || leading ? 0 : 1,
            topRight: top || trailing ? 0 : 1,
            bottomLeft: bottom || leading ? 0 : 1,
            bottomRight: bottom || trailing ? 0 : 1
        )
    }

    func scaled(to frame: CGRect) -> AnnotationBackgroundDisplayLayout {
        guard canvasSize.width > 0, canvasSize.height > 0 else {
            return AnnotationBackgroundDisplayLayout(
                canvasFrame: frame,
                cardFrame: .zero,
                imageFrame: .zero,
                scale: 1
            )
        }

        let scale = frame.width / canvasSize.width
        let cardFrame = CGRect(
            x: frame.minX + cardRect.minX * scale,
            y: frame.minY + cardRect.minY * scale,
            width: cardRect.width * scale,
            height: cardRect.height * scale
        )
        let imageFrame = CGRect(
            x: frame.minX + imageRect.minX * scale,
            y: frame.minY + imageRect.minY * scale,
            width: imageRect.width * scale,
            height: imageRect.height * scale
        )
        return AnnotationBackgroundDisplayLayout(
            canvasFrame: frame,
            cardFrame: cardFrame,
            imageFrame: imageFrame,
            scale: scale,
            comparison: comparison?.scaled(by: scale, origin: frame.origin)
        )
    }

    private static func expandedSize(_ size: CGSize, aspectRatio: CGFloat?) -> CGSize {
        guard let aspectRatio, aspectRatio > 0, size.width > 0, size.height > 0 else {
            return size
        }

        let currentRatio = size.width / size.height
        if currentRatio < aspectRatio {
            return CGSize(width: size.height * aspectRatio, height: size.height)
        }

        return CGSize(width: size.width, height: size.width / aspectRatio)
    }
}

/// Per-corner screenshot radius multipliers: 0 squares a corner, 1 rounds it.
nonisolated struct AnnotationCornerMultipliers: Equatable {
    var topLeft: CGFloat
    var topRight: CGFloat
    var bottomLeft: CGFloat
    var bottomRight: CGFloat
}

extension AnnotationBackgroundAlignment {
    /// `cornerRadiusMultipliers` as a value the frame geometry takes.
    var cornerMultipliers: AnnotationCornerMultipliers {
        let corners = cornerRadiusMultipliers
        return AnnotationCornerMultipliers(topLeft: corners.topLeft, topRight: corners.topRight,
                                           bottomLeft: corners.bottomLeft, bottomRight: corners.bottomRight)
    }
}

/// Free X/Y placement (#3) on top of the 9-point alignment grid. On each axis
/// `imageOffset` runs from -1 (the left or top canvas edge) through 0 (where the
/// alignment puts the card) to +1 (the right or bottom edge).
extension AnnotationBackgroundSettings {
    nonisolated static let imageOffsetRange: ClosedRange<CGFloat> = -1...1

    /// The offset the layout applies, gated exactly like alignment: once the
    /// card leaves the flat plane, camera pan replaces both.
    var effectiveImageOffset: CGPoint {
        camera.hasEffect || !usesCanvasLayout ? .zero : imageOffset
    }
}

struct AnnotationBackgroundDisplayLayout {
    let canvasFrame: CGRect
    let cardFrame: CGRect
    let imageFrame: CGRect
    let scale: CGFloat
    var comparison: AnnotationComparisonSlots?
}

/// A card placed on its canvas: the canvas, the card's rect, the padding
/// used, and the card's scale (1 on ratio canvases).
nonisolated struct AnnotationCardPlacement {
    let canvasSize: CGSize
    let cardRect: CGRect
    let padding: CGFloat
    let scale: CGFloat
}

/// Where a two-image layout (#9) puts each photo: its card (the image plus
/// any border ring) and the image inside it.
nonisolated struct AnnotationComparisonSlots: Equatable {
    var primaryCard: CGRect
    var primaryImage: CGRect
    var secondaryCard: CGRect
    var secondaryImage: CGRect

    /// Maps every rect by `scale`, then moves it to `origin`.
    func scaled(by scale: CGFloat, origin: CGPoint) -> AnnotationComparisonSlots {
        func map(_ rect: CGRect) -> CGRect {
            CGRect(x: origin.x + rect.minX * scale, y: origin.y + rect.minY * scale,
                   width: rect.width * scale, height: rect.height * scale)
        }
        return AnnotationComparisonSlots(primaryCard: map(primaryCard), primaryImage: map(primaryImage),
                                         secondaryCard: map(secondaryCard), secondaryImage: map(secondaryImage))
    }
}
