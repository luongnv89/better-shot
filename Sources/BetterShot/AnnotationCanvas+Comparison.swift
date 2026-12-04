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
    /// Where the backings' shadows stop, as the export cuts them at the canvas
    /// edge (#24). Nil under a camera effect: the projected foreground is
    /// already clipped to the canvas, and a cut before the projection would
    /// drop shadow the tilt brings back in.
    let backingClip: CGRect?

    init(
        model: AnnotationEditorModel,
        layout: AnnotationBackgroundLayout,
        display: AnnotationBackgroundDisplayLayout,
        screenshot: NSImage
    ) {
        self.screenshot = screenshot
        let showsCamera = !model.isCropping && model.editingTextID == nil
        backingClip = showsCamera && model.backgroundSettings.camera.hasEffect ? nil : display.canvasFrame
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
    /// Both photos' backings (shadows, borders, device-frame backs) in the
    /// export's order, cut at the canvas edge where the export cuts them.
    func photoBackings(
        _ photos: AnnotationCanvasPhotos,
        screenshot geometry: AnnotationScreenshotFrameGeometry,
        imageCornerRadii: RectangleCornerRadii
    ) -> some View {
        ZStack(alignment: .topLeading) {
            secondPhotoBacking(photos.second)
            screenshotFrameBacking(geometry: geometry, imageCornerRadii: imageCornerRadii)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .canvasClip(photos.backingClip)
    }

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

extension View {
    /// Masks to `frame`, in this view's coordinates; nil leaves it whole.
    @ViewBuilder
    func canvasClip(_ frame: CGRect?) -> some View {
        if let frame {
            mask {
                Rectangle()
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            }
        } else {
            self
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
