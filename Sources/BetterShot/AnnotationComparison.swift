//
//  AnnotationComparison.swift
//  BetterShot
//

import CoreGraphics
import Foundation
import ImageIO

/// Two-image layouts (#9): a second image beside (side by side) or below
/// (stacked) the screenshot on one shared background.
nonisolated enum ComparisonOrientation: String, Codable, CaseIterable, Sendable {
    case sideBySide
    case stacked

    var title: String {
        switch self {
        case .sideBySide: "Side by Side"
        case .stacked: "Stacked"
        }
    }
}

/// The arrangement of the two images. Every value passes through the clamping
/// initializer, from the inspector, undo and decoding alike, and changes only
/// through the value-returning transitions, so no path stores an out-of-range
/// split or gap. Orientation and swap never touch the second image.
nonisolated struct ComparisonGeometry: Codable, Equatable, Sendable {
    static let splitRange: ClosedRange<CGFloat> = 0.2...0.8
    static let gapRange: ClosedRange<CGFloat> = 0...0.2
    static let defaultSplitRatio: CGFloat = 0.5
    /// Tauri's fixed side-by-side gap (`SIDE_BY_SIDE_GAP_RATIO`).
    static let defaultGap: CGFloat = 0.04

    private(set) var orientation: ComparisonOrientation
    /// The first slot's share (left, or top) of the two images' length along the split.
    private(set) var splitRatio: CGFloat
    /// Space between the images as a fraction of their combined length along the split.
    private(set) var gap: CGFloat
    /// Puts the second image in the first slot. The images themselves never trade places:
    /// the screenshot stays the base image and keeps its annotations.
    private(set) var swapped: Bool

    init(
        orientation: ComparisonOrientation = .sideBySide,
        splitRatio: CGFloat = ComparisonGeometry.defaultSplitRatio,
        gap: CGFloat = ComparisonGeometry.defaultGap,
        swapped: Bool = false
    ) {
        self.orientation = orientation
        self.splitRatio = Self.clamp(splitRatio, to: Self.splitRange, fallback: Self.defaultSplitRatio)
        self.gap = Self.clamp(gap, to: Self.gapRange, fallback: Self.defaultGap)
        self.swapped = swapped
    }

    private enum CodingKeys: String, CodingKey {
        case orientation, splitRatio, gap, swapped
    }

    /// Decoding goes through the clamping initializer: an out-of-range or
    /// unreadable split or gap loads clamped, an unknown orientation as side by side.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let orientation = (try? container.decodeIfPresent(String.self, forKey: .orientation))
            .flatMap(ComparisonOrientation.init(rawValue:)) ?? .sideBySide
        let splitRatio = (try? container.decodeIfPresent(Double.self, forKey: .splitRatio))
            ?? Double(Self.defaultSplitRatio)
        let gap = (try? container.decodeIfPresent(Double.self, forKey: .gap)) ?? Double(Self.defaultGap)
        self.init(
            orientation: orientation,
            splitRatio: CGFloat(splitRatio),
            gap: CGFloat(gap),
            swapped: (try? container.decodeIfPresent(Bool.self, forKey: .swapped)) ?? false
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(orientation.rawValue, forKey: .orientation)
        try container.encode(Double(splitRatio), forKey: .splitRatio)
        try container.encode(Double(gap), forKey: .gap)
        try container.encode(swapped, forKey: .swapped)
    }

    func with(orientation newOrientation: ComparisonOrientation) -> ComparisonGeometry {
        ComparisonGeometry(orientation: newOrientation, splitRatio: splitRatio, gap: gap, swapped: swapped)
    }

    func with(splitRatio newRatio: CGFloat) -> ComparisonGeometry {
        ComparisonGeometry(orientation: orientation, splitRatio: newRatio, gap: gap, swapped: swapped)
    }

    func with(gap newGap: CGFloat) -> ComparisonGeometry {
        ComparisonGeometry(orientation: orientation, splitRatio: splitRatio, gap: newGap, swapped: swapped)
    }

    func toggledSwap() -> ComparisonGeometry {
        ComparisonGeometry(orientation: orientation, splitRatio: splitRatio, gap: gap, swapped: !swapped)
    }

    /// The screenshot's share of the split: the first slot's, or the second's once swapped.
    var primaryShare: CGFloat {
        swapped ? 1 - splitRatio : splitRatio
    }

    private static func clamp(_ value: CGFloat, to range: ClosedRange<CGFloat>, fallback: CGFloat) -> CGFloat {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// A second image the user picked in this editor session. It lives only in the
/// editor: nothing is written to History or the save folder until a commit
/// copies it into a companion file.
nonisolated struct StagedSecondImage: Equatable, Sendable {
    let pickedURL: URL
}

/// The second image's companion file beside the History display image,
/// always `<file>.second.png`. Apart from decoding, `companion(forDisplay:)`,
/// called by the History store when it writes that file, is the only way to
/// make one, so a staged (picked) URL can never reach the sidecar.
nonisolated struct CommittedSecondImage: Codable, Equatable, Sendable {
    let companionFileName: String

    private init(companionFileName: String) {
        self.companionFileName = companionFileName
    }

    static func companion(forDisplay displayURL: URL) -> CommittedSecondImage {
        CommittedSecondImage(companionFileName: companionFileName(forDisplay: displayURL))
    }

    /// e.g. `BetterShot_2026.png` -> `BetterShot_2026.png.second.png`. Always PNG, so
    /// cleanup knows the name without reading the sidecar; the whole display
    /// name, as for the sidecar, keeps `Foo.png` and `Foo.jpg` apart.
    static func companionFileName(forDisplay displayURL: URL) -> String {
        displayURL.lastPathComponent + ".second.png"
    }

    static func companionURL(forDisplay displayURL: URL) -> URL {
        displayURL.deletingLastPathComponent().appendingPathComponent(companionFileName(forDisplay: displayURL))
    }

    /// The companion file for this display image. A decoded name that is not
    /// exactly that file's (another directory, `..`, another stem) resolves to
    /// nothing, so a sidecar can never point a read or a delete elsewhere.
    func url(forDisplay displayURL: URL) -> URL? {
        companionFileName == Self.companionFileName(forDisplay: displayURL)
            ? Self.companionURL(forDisplay: displayURL)
            : nil
    }
}

/// The comparison as the `.bettershot` sidecar stores it. The second image is
/// required and only ever committed, so a stored comparison without one does
/// not decode.
nonisolated struct StoredComparison: Codable, Equatable, Sendable {
    var geometry: ComparisonGeometry
    var secondImage: CommittedSecondImage
}

nonisolated enum SecondImageState: Equatable, Sendable {
    case staged(StagedSecondImage)
    case committed(CommittedSecondImage)
}

/// The editor's comparison: the arrangement and where image 2 comes from.
/// Orientation and swap change geometry only, so switching between side by
/// side and stacked keeps the second image.
nonisolated struct EditorComparison: Equatable, Sendable {
    var geometry: ComparisonGeometry
    var secondImage: SecondImageState

    init(geometry: ComparisonGeometry = ComparisonGeometry(), secondImage: SecondImageState) {
        self.geometry = geometry
        self.secondImage = secondImage
    }

    init(stored: StoredComparison) {
        self.init(geometry: stored.geometry, secondImage: .committed(stored.secondImage))
    }

    mutating func setOrientation(_ newOrientation: ComparisonOrientation) {
        geometry = geometry.with(orientation: newOrientation)
    }

    mutating func swapSlots() {
        geometry = geometry.toggledSwap()
    }

    /// The file image 2 is read from: the picked file, or the committed companion
    /// beside `displayURL`.
    func secondImageURL(displayURL: URL?) -> URL? {
        switch secondImage {
        case .staged(let staged): staged.pickedURL
        case .committed(let committed): displayURL.flatMap(committed.url(forDisplay:))
        }
    }
}

/// What the layout needs from a comparison. Only image 2's aspect ratio
/// matters, so a preview of it lays out exactly like the full-size file.
nonisolated struct AnnotationComparisonLayoutInput: Equatable, Sendable {
    var geometry: ComparisonGeometry
    /// Image 2's full-resolution pixel size.
    var secondContentSize: CGSize
}

/// A comparison for a render or a commit: the arrangement and image 2's file.
nonisolated struct AnnotationComparisonSource: Equatable, Sendable {
    var geometry: ComparisonGeometry
    var secondImageURL: URL
}

/// Image 2 decoded for `AnnotationBackgroundRenderer.compose`. `pixelSize` is
/// the full-resolution size the layout uses, even when `image` is a preview.
nonisolated struct AnnotationComparisonImage: @unchecked Sendable {
    var geometry: ComparisonGeometry
    var image: CGImage
    var pixelSize: CGSize

    var layoutInput: AnnotationComparisonLayoutInput {
        AnnotationComparisonLayoutInput(geometry: geometry, secondContentSize: pixelSize)
    }
}

/// Image 2 the right way up. Phone photos often store an EXIF orientation;
/// its size, the editor preview, the export and the companion file all read
/// image 2 here, so they agree. An image without one decodes exactly as stored.
nonisolated enum AnnotationSecondImageDecoder {
    /// The upright pixel size.
    static func size(at url: URL) -> CGSize? {
        guard let source = source(at: url), let stored = storedInfo(source) else { return nil }
        let size = stored.size
        return (5...8).contains(stored.orientation) ? CGSize(width: size.height, height: size.width) : size
    }

    /// The upright image, at full size or with its longer edge at most `maxPixelSize`.
    static func image(at url: URL, maxPixelSize: CGFloat? = nil) -> CGImage? {
        guard let source = source(at: url), let stored = storedInfo(source) else { return nil }
        let longest = max(stored.size.width, stored.size.height)
        let limit = min(maxPixelSize ?? longest, longest)
        if stored.orientation == 1, limit >= longest {
            return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
        }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(limit.rounded(.up)))
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func source(at url: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    private static func storedInfo(_ source: CGImageSource) -> (size: CGSize, orientation: UInt32)? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0 else { return nil }
        let orientation = properties[kCGImagePropertyOrientation] as? UInt32 ?? 1
        return (CGSize(width: width, height: height), (1...8).contains(orientation) ? orientation : 1)
    }
}
