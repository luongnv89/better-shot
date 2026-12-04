//
//  AnnotationCanvas+Comparison.swift
//  BetterShot
//

import AppKit
import SwiftUI

// What the live canvas draws for a two-image layout (#9): image 2 from the
// same scaled layout as the export, with its own border, corners and shadow.

/// The canvas's images: the screenshot, blurred when Screenshot progressive
/// blur is on, and image 2 when there is one.
struct AnnotationCanvasPhotos {
    let screenshot: NSImage
    let second: AnnotationCanvasSecondPhoto?

    init(
        model: AnnotationEditorModel,
        layout: AnnotationBackgroundLayout,
        display: AnnotationBackgroundDisplayLayout,
        screenshot: NSImage
    ) {
        self.screenshot = screenshot
        let settings = model.renderBackgroundSettings
        second = display.comparison.flatMap { slots in
            model.secondPreviewImage.map { image in
                AnnotationCanvasSecondPhoto(image: image, geometry: AnnotationScreenshotFrameGeometry(
                    imageRect: slots.secondaryImage, cardRect: slots.secondaryCard, settings: settings,
                    cornerMultipliers: layout.secondaryCornerMultipliers(for: settings)
                ))
            }
        }
    }
}

struct AnnotationCanvasSecondPhoto {
    let image: NSImage
    let geometry: AnnotationScreenshotFrameGeometry
}

extension AnnotationCanvas {
    @ViewBuilder
    func secondPhotoBacking(_ photo: AnnotationCanvasSecondPhoto?) -> some View {
        if let photo {
            screenshotFrameBacking(geometry: photo.geometry,
                                   imageCornerRadii: swiftUICornerRadii(photo.geometry.imageCornerRadii))
        }
    }

    @ViewBuilder
    func secondPhotoImage(_ photo: AnnotationCanvasSecondPhoto?) -> some View {
        if let photo {
            screenshot(photo.image, imageFrame: photo.geometry.imageRect,
                       clipCorners: swiftUICornerRadii(photo.geometry.imageCornerRadii))
        }
    }
}

extension AnnotationBackgroundDisplayLayout {
    /// The screenshot's card: the whole card, or its own photo's in a comparison.
    var primaryCardFrame: CGRect {
        comparison?.primaryCard ?? cardFrame
    }

    /// What the camera turns around: the screenshot, or the pair as one card, as in the export.
    var cameraPivotFrame: CGRect {
        comparison == nil ? imageFrame : cardFrame
    }
}

/// Image 2's part of a settled scene's identity.
struct AnnotationSceneSettleComparison: Equatable {
    let layout: AnnotationComparisonLayoutInput
    let secondSourceID: ObjectIdentifier
}

extension AnnotationEditorModel {
    /// Annotations and pointer input cover the whole canvas once there is one.
    var annotatesWholeCanvas: Bool {
        comparisonLayoutInput != nil || backgroundSettings.usesCanvasLayout
    }

    var comparisonSettleKey: AnnotationSceneSettleComparison? {
        guard let comparisonLayoutInput, let secondPreviewImage else { return nil }
        return AnnotationSceneSettleComparison(layout: comparisonLayoutInput,
                                               secondSourceID: ObjectIdentifier(secondPreviewImage))
    }

    /// Image 2 for a settled scene render: its preview, laid out at its full size.
    func settledComparisonImage(for key: AnnotationSceneSettleComparison?) -> AnnotationComparisonImage? {
        guard let key, let image = secondPreviewImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        return AnnotationComparisonImage(geometry: key.layout.geometry, image: image,
                                         pixelSize: key.layout.secondContentSize)
    }
}
