//
//  AnnotationBackgroundLayout+Comparison.swift
//  BetterShot
//

import CoreGraphics

extension AnnotationBackgroundSettings {
    /// The settings a two-image layout (#9) renders with. Device frames are
    /// off, as Tauri treats side by side and stacked as frame types of their
    /// own, and Fill fits the pair, since covering the canvas with two cards
    /// would crop one image. The stored settings keep both for when image 2
    /// is removed.
    nonisolated func resolved(forComparison isActive: Bool) -> AnnotationBackgroundSettings {
        guard isActive else { return self }
        var settings = self
        settings.deviceFrame = .none
        if let target = fixedCanvasSize, target.scaling == .fill {
            settings.fixedCanvasSize = AnnotationCanvasSize(width: target.width, height: target.height, scaling: .fit)
        }
        return settings
    }
}

extension AnnotationBackgroundLayout {
    /// The layout for the screenshot alone, or, with a comparison, for the
    /// screenshot and image 2 on one canvas. Without one this is exactly
    /// `make(contentSize:settings:)`.
    ///
    /// The pair forms one composition card that the canvas pads, aligns and
    /// offsets as it does a single screenshot. Along the split, the cards' lengths
    /// follow the split ratio, with the screenshot at its native size on ratio
    /// canvases; image 2 scales to its card's length, and the shorter card
    /// centres across the split. Slot rects sit on whole pixels.
    nonisolated static func make(
        contentSize: CGSize,
        settings: AnnotationBackgroundSettings,
        comparison: AnnotationComparisonLayoutInput?
    ) -> AnnotationBackgroundLayout {
        guard let comparison,
              contentSize.width > 0, contentSize.height > 0,
              comparison.secondContentSize.width > 0, comparison.secondContentSize.height > 0 else {
            return make(contentSize: contentSize, settings: settings)
        }
        let settings = settings.resolved(forComparison: true)
        let composition = AnnotationComparisonComposition(
            contentSize: contentSize,
            secondContentSize: comparison.secondContentSize,
            geometry: comparison.geometry,
            border: settings.screenshotBorderThickness(for: contentSize)
        )

        if let target = settings.fixedCanvasSize {
            let placed = placeFixedCard(cardSize: composition.size, target: target, settings: settings)
            let slots = composition.slots.placed(at: placed.cardRect.origin, scale: placed.scale)
            return AnnotationBackgroundLayout(
                canvasSize: target.cgSize,
                cardRect: placed.cardRect,
                imageRect: slots.primaryImage,
                padding: placed.padding,
                contentScale: placed.scale,
                comparison: slots
            )
        }

        let placed = placeRatioCard(
            cardSize: composition.size,
            paddingBasis: min(composition.size.width, composition.size.height),
            settings: settings
        )
        // The export's bitmap is the canvas rounded up; snapping the card inside
        // it keeps every slot on whole pixels and on the canvas.
        let canvasSize = CGSize(width: placed.canvasSize.width.rounded(.up),
                                height: placed.canvasSize.height.rounded(.up))
        func snapped(_ origin: CGFloat, room: CGFloat) -> CGFloat {
            min(max(0, origin.rounded()), max(0, room))
        }
        let cardRect = CGRect(
            origin: CGPoint(x: snapped(placed.cardRect.minX, room: canvasSize.width - composition.size.width),
                            y: snapped(placed.cardRect.minY, room: canvasSize.height - composition.size.height)),
            size: composition.size
        )
        let slots = composition.slots.placed(at: cardRect.origin, scale: 1)
        return AnnotationBackgroundLayout(
            canvasSize: canvasSize,
            cardRect: cardRect,
            imageRect: slots.primaryImage,
            padding: placed.padding,
            contentScale: 1,
            comparison: slots
        )
    }

    /// The screenshot's corners: rounded unless they sit on a canvas edge the
    /// alignment sticks to.
    nonisolated func primaryCornerMultipliers(
        for settings: AnnotationBackgroundSettings
    ) -> AnnotationCornerMultipliers {
        guard let comparison else { return cornerRadiusMultipliers(for: settings) }
        return photoCornerMultipliers(comparison.primaryCard, settings: settings)
    }

    nonisolated func secondaryCornerMultipliers(
        for settings: AnnotationBackgroundSettings
    ) -> AnnotationCornerMultipliers {
        photoCornerMultipliers(comparison?.secondaryCard ?? .zero, settings: settings)
    }

    /// Like `cornerRadiusMultipliers(for:)` for one photo of a pair: a corner
    /// squares only where the photo itself touches a stuck canvas edge.
    private nonisolated func photoCornerMultipliers(
        _ card: CGRect,
        settings: AnnotationBackgroundSettings
    ) -> AnnotationCornerMultipliers {
        let alignment = settings.effectiveCanvasAlignment
        let tolerance: CGFloat = 0.5
        let top = alignment.sticksToTop && card.minY <= tolerance
        let bottom = alignment.sticksToBottom && card.maxY >= canvasSize.height - tolerance
        let leading = alignment.sticksToLeading && card.minX <= tolerance
        let trailing = alignment.sticksToTrailing && card.maxX >= canvasSize.width - tolerance
        return AnnotationCornerMultipliers(
            topLeft: top || leading ? 0 : 1,
            topRight: top || trailing ? 0 : 1,
            bottomLeft: bottom || leading ? 0 : 1,
            bottomRight: bottom || trailing ? 0 : 1
        )
    }
}

/// The two photos in the composition's own space: top-left origin, in the
/// screenshot's pixels. Image lengths are whole; each card rings its image
/// with the border, which, as for a single screenshot, may be fractional.
nonisolated struct AnnotationComparisonComposition {
    let size: CGSize
    let slots: AnnotationComparisonSlots

    init(contentSize: CGSize, secondContentSize: CGSize, geometry: ComparisonGeometry, border: CGFloat) {
        // Each image's slot has room for its ring all round. As for a single
        // screenshot, the ring may be fractional, which keeps a scaled-down
        // preview in proportion; the images themselves land on whole pixels.
        let border = max(0, border)
        let room = border
        let sideBySide = geometry.orientation == .sideBySide
        func along(_ size: CGSize) -> CGFloat { sideBySide ? size.width : size.height }
        func across(_ size: CGSize) -> CGFloat { sideBySide ? size.height : size.width }
        func size(along length: CGFloat, across breadth: CGFloat) -> CGSize {
            sideBySide ? CGSize(width: length, height: breadth) : CGSize(width: breadth, height: length)
        }

        // Along the split the slots' lengths follow the split ratio; image 2
        // fills its slot's length and keeps its own shape across.
        let primaryImage = contentSize
        let primarySlot = along(primaryImage) + room * 2
        let share = geometry.primaryShare
        let secondaryLength = max(1, (primarySlot * (1 - share) / share - room * 2).rounded())
        let secondaryImage = size(along: secondaryLength,
                                  across: max(1, (secondaryLength * across(secondContentSize)
                                                  / along(secondContentSize)).rounded()))
        let secondarySlot = secondaryLength + room * 2
        let gap = (geometry.gap * (primarySlot + secondarySlot)).rounded()
        let breadth = max(across(primaryImage), across(secondaryImage))

        let firstSlot = geometry.swapped ? secondarySlot : primarySlot
        func rect(for image: CGSize, isFirst: Bool) -> CGRect {
            let alongOrigin = (isFirst ? 0 : firstSlot + gap) + room
            let acrossOrigin = room + (breadth - across(image)) / 2
            let origin = sideBySide
                ? CGPoint(x: alongOrigin, y: acrossOrigin)
                : CGPoint(x: acrossOrigin, y: alongOrigin)
            return CGRect(origin: origin, size: image)
        }
        let primaryRect = rect(for: primaryImage, isFirst: !geometry.swapped)
        let secondaryRect = rect(for: secondaryImage, isFirst: geometry.swapped)
        self.size = size(along: primarySlot + gap + secondarySlot, across: breadth + room * 2)
        slots = AnnotationComparisonSlots(
            primaryCard: primaryRect.insetBy(dx: -border, dy: -border),
            primaryImage: primaryRect,
            secondaryCard: secondaryRect.insetBy(dx: -border, dy: -border),
            secondaryImage: secondaryRect
        )
    }
}

extension AnnotationComparisonSlots {
    /// Scales the composition onto the canvas at `origin`. Each image's origin
    /// snaps to a whole pixel and its card follows it; sizes only scale, as a
    /// fixed canvas scales a single screenshot, so annotations keep their aspect.
    nonisolated func placed(at origin: CGPoint, scale: CGFloat) -> AnnotationComparisonSlots {
        func place(image: CGRect, card: CGRect) -> (image: CGRect, card: CGRect) {
            let placedImage = CGRect(x: (origin.x + image.minX * scale).rounded(),
                                     y: (origin.y + image.minY * scale).rounded(),
                                     width: image.width * scale, height: image.height * scale)
            let inset = (image.minX - card.minX) * scale
            return (placedImage, placedImage.insetBy(dx: -inset, dy: -inset))
        }
        let primary = place(image: primaryImage, card: primaryCard)
        let secondary = place(image: secondaryImage, card: secondaryCard)
        return AnnotationComparisonSlots(primaryCard: primary.card, primaryImage: primary.image,
                                         secondaryCard: secondary.card, secondaryImage: secondary.image)
    }
}
