//
//  AnnotationDeviceFrameViews.swift
//  BetterShot
//

import SwiftUI

/// Live-canvas device-frame chrome. It runs the export's own Core Graphics
/// routine inside a SwiftUI `Canvas`, so the frame on screen is the frame in
/// the file, and it tilts, blurs and masks with the rest of the card. Draws
/// nothing without a frame. The geometry is in this view's coordinates.
struct AnnotationDeviceFrameChrome: View {
    let geometry: AnnotationDeviceFrameGeometry?
    let layer: AnnotationDeviceFrameRenderer.Layer

    var body: some View {
        if let geometry {
            Canvas { context, _ in
                context.withCGContext { cgContext in
                    AnnotationDeviceFrameRenderer.draw(geometry, layer: layer, in: cgContext)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// What sits under the screenshot when a device frame is on: the card shadow,
/// cast from the frame's silhouette, then the frame's back chrome.
struct AnnotationDeviceFrameBacking: View {
    let geometry: AnnotationDeviceFrameGeometry
    let settings: AnnotationBackgroundSettings
    let castsShadow: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if castsShadow {
                AnnotationOutlineShadowBackdrop(
                    outline: geometry.outline, bounds: geometry.frameRect, strength: settings.shadow,
                    style: settings.shadowStyle, adjustments: settings.shadowAdjustments)
            }
            AnnotationDeviceFrameChrome(geometry: geometry, layer: .back)
            if settings.showsBackgroundInDisplay, geometry.metrics.display > 0 {
                AnnotationDeviceFrameDisplayBackground(geometry: geometry, settings: settings)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The canvas background inside a padded MacBook display (#8), painted by
/// the export's own routine.
struct AnnotationDeviceFrameDisplayBackground: View {
    let geometry: AnnotationDeviceFrameGeometry
    let settings: AnnotationBackgroundSettings

    var body: some View {
        Canvas { context, _ in
            context.withCGContext { cgContext in
                AnnotationBackgroundRenderer.drawDisplayBackground(settings, geometry: geometry, in: cgContext)
            }
        }
        .allowsHitTesting(false)
    }
}

/// `AnnotationCardShadowBackdrop` for any silhouette: the same shadow, sized
/// from `bounds` as the exporter sizes it from the path's bounding box, with
/// the interior knocked back out.
struct AnnotationOutlineShadowBackdrop: View {
    let outline: CGPath
    let bounds: CGRect
    let strength: CGFloat
    let style: AnnotationShadowStyle
    let adjustments: AnnotationShadowAdjustments

    var body: some View {
        var toLocal = CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY)
        let shape = Path(outline.copy(using: &toLocal) ?? outline)
        ZStack(alignment: .topLeading) {
            shape
                .fill(Color.black)
                .modifier(AnnotationCardShadow(strength: strength, style: style, adjustments: adjustments,
                                               size: bounds.size))
            shape
                .fill(Color.black)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: bounds.width, height: bounds.height)
        .position(x: bounds.midX, y: bounds.midY)
    }
}
