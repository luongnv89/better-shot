//
//  BatchResizePreviewRenderer.swift
//  BetterShot
//
//  Before-and-after thumbnails for the batch resize window (#12). They are
//  for looking only: Start always runs the engine on the original files, so
//  a preview never becomes a saved image.
//

import CoreGraphics
import Foundation
import ImageIO

nonisolated struct BatchResizePreview: Sendable {
    /// The source, downscaled.
    let original: CGImage
    /// The batch copy at preview size: the same layout as the export on a
    /// canvas scaled down to fit `BatchResizePreviewRenderer.maxPixelSize`.
    let resized: CGImage
    /// The source's own pixel size.
    let originalSize: CGSize
}

nonisolated enum BatchResizePreviewRenderer {
    /// The longest side of a preview, in pixels: sharp in the slideshow on a
    /// Retina display, small enough to render a list of them quickly.
    static let maxPixelSize = 640

    /// `settings` is what the batch exports with (`BatchResizeEngine.settings(background:)`
    /// and the target canvas); only its canvas is scaled here.
    static func render(source: URL, settings: AnnotationBackgroundSettings) throws -> BatchResizePreview {
        guard let target = settings.fixedCanvasSize,
              let imageSource = CGImageSourceCreateWithURL(
                  source as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              // Like the export, ignore EXIF orientation: a copy shows the pixels as stored.
              let original = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: false,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                  kCGImageSourceShouldCache: false
              ] as CFDictionary)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }

        // The fixed-size layout is proportional, so the downscaled source on a
        // canvas shrunk by the same factor matches the export apart from scale.
        let scale = min(1, CGFloat(maxPixelSize) / CGFloat(max(target.width, target.height)))
        var previewSettings = settings
        previewSettings.fixedCanvasSize = AnnotationCanvasSize(
            width: Int((CGFloat(target.width) * scale).rounded()),
            height: Int((CGFloat(target.height) * scale).rounded()),
            scaling: target.scaling
        )
        let resized = try AnnotationBackgroundRenderer.compose(
            contentImage: original,
            settings: previewSettings,
            colorSpace: colorSpace(for: original)
        )
        return BatchResizePreview(original: original, resized: resized,
                                  originalSize: CGSize(width: width, height: height))
    }

    /// The export's choice: the image's own RGB space when an 8-bit
    /// premultiplied context can use it, otherwise device RGB.
    private static func colorSpace(for image: CGImage) -> CGColorSpace {
        guard let colorSpace = image.colorSpace, colorSpace.model == .rgb,
              CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) != nil
        else {
            return CGColorSpaceCreateDeviceRGB()
        }
        return colorSpace
    }
}
