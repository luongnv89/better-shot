//
//  AnnotationCanvasSizePreset.swift
//  BetterShot
//
//  Exact output sizes for the image editor canvas. Foundation and
//  CoreGraphics only, so other image features can reuse the App Store table.
//

import CoreGraphics
import Foundation

/// App Store screenshot sizes offered next to the aspect ratios.
nonisolated enum AnnotationCanvasSizePreset: String, CaseIterable, Identifiable, Sendable {
    case mac1280x800
    case mac1440x900
    case mac2560x1600
    case mac2880x1800
    case iPhone1242x2688
    case iPhone2688x1242
    case iPhone1284x2778
    case iPhone2778x1284

    nonisolated enum Platform: String, CaseIterable, Sendable {
        case macOS
        case iPhone

        var title: String {
            switch self {
            case .macOS: "macOS App Store"
            case .iPhone: "iPhone App Store"
            }
        }
    }

    var id: String { rawValue }

    var platform: Platform {
        switch self {
        case .mac1280x800, .mac1440x900, .mac2560x1600, .mac2880x1800: .macOS
        case .iPhone1242x2688, .iPhone2688x1242, .iPhone1284x2778, .iPhone2778x1284: .iPhone
        }
    }

    var width: Int {
        switch self {
        case .mac1280x800: 1280
        case .mac1440x900: 1440
        case .mac2560x1600: 2560
        case .mac2880x1800: 2880
        case .iPhone1242x2688: 1242
        case .iPhone2688x1242: 2688
        case .iPhone1284x2778: 1284
        case .iPhone2778x1284: 2778
        }
    }

    var height: Int {
        switch self {
        case .mac1280x800: 800
        case .mac1440x900: 900
        case .mac2560x1600: 1600
        case .mac2880x1800: 1800
        case .iPhone1242x2688: 2688
        case .iPhone2688x1242: 1242
        case .iPhone1284x2778: 2778
        case .iPhone2778x1284: 1284
        }
    }

    var title: String {
        AnnotationCanvasSize.title(width: width, height: height)
    }

    var size: AnnotationCanvasSize {
        AnnotationCanvasSize(width: width, height: height)
    }

    static func presets(for platform: Platform) -> [Self] {
        allCases.filter { $0.platform == platform }
    }
}

/// How the screenshot occupies a fixed-size canvas.
nonisolated enum AnnotationCanvasScaling: String, CaseIterable, Identifiable, Sendable {
    case fit
    case fill

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: "Fit"
        case .fill: "Fill"
        }
    }
}

/// An exact output size in pixels. Set on `AnnotationBackgroundSettings`, it
/// replaces the aspect ratio; nil keeps the ratio canvas that grows around the
/// native-size screenshot. Every initializer clamps each side to
/// `pixelRange`, so decoded, typed, and preset sizes share one bound.
nonisolated struct AnnotationCanvasSize: Equatable, Hashable, Sendable {
    static let pixelRange = 1...8192

    let width: Int
    let height: Int
    var scaling: AnnotationCanvasScaling

    init(width: Int, height: Int, scaling: AnnotationCanvasScaling = .fit) {
        self.width = Self.clamped(width)
        self.height = Self.clamped(height)
        self.scaling = scaling
    }

    static func clamped(_ value: Int) -> Int {
        min(max(value, pixelRange.lowerBound), pixelRange.upperBound)
    }

    /// Why text typed into Custom Size is not a size.
    nonisolated enum EntryError: Error, Equatable {
        case notWholePixels
        case outOfRange

        var message: String {
            switch self {
            case .notWholePixels:
                "Enter a whole number of pixels for each side."
            case .outOfRange:
                "Each side must be \(pixelRange.lowerBound) to \(pixelRange.upperBound) pixels."
            }
        }
    }

    /// Reads the sides typed into Custom Size. Unlike `init`, it never clamps,
    /// so the editor can say what to fix instead of exporting a size nobody typed.
    static func parse(width: String, height: String) -> Result<AnnotationCanvasSize, EntryError> {
        guard let widthValue = Int(width), let heightValue = Int(height) else {
            return .failure(.notWholePixels)
        }
        guard pixelRange.contains(widthValue), pixelRange.contains(heightValue) else {
            return .failure(.outOfRange)
        }
        return .success(AnnotationCanvasSize(width: widthValue, height: heightValue))
    }

    static func title(width: Int, height: Int) -> String {
        "\(width) × \(height)"
    }

    var title: String {
        Self.title(width: width, height: height)
    }

    /// The App Store preset with these dimensions, if any; the scaling mode
    /// does not take part, so a filled preset is still that preset.
    var preset: AnnotationCanvasSizePreset? {
        AnnotationCanvasSizePreset.allCases.first { $0.width == width && $0.height == height }
    }

    var cgSize: CGSize {
        CGSize(width: width, height: height)
    }
}
