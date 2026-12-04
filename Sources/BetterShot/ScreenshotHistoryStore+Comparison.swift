//
//  ScreenshotHistoryStore+Comparison.swift
//  BetterShot
//

import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Image 2 of a two-image layout (#9) lives beside its History image as
/// `<file>.second.png`. Only a commit writes it, from the editor's staged
/// image, and the store removes it with the edit or the screenshot.
extension ScreenshotHistoryStore {
    /// e.g. `BetterShot_2026.png` -> `BetterShot_2026.png.second.png`.
    static func secondImageURL(for displayURL: URL) -> URL {
        CommittedSecondImage.companionURL(forDisplay: displayURL)
    }

    /// Writes image 2's companion for `comparison`, or removes it without one,
    /// and returns `document` naming the committed companion. This is the only
    /// place a staged image becomes a `CommittedSecondImage` the sidecar stores.
    static func commitSecondImage(
        _ comparison: AnnotationComparisonSource?,
        displayURL: URL,
        into document: AnnotationDocument
    ) throws -> AnnotationDocument {
        var document = document
        let destination = secondImageURL(for: displayURL)
        guard let comparison else {
            document.comparison = nil
            try removeSecondImage(for: displayURL)
            return document
        }
        if comparison.secondImageURL.standardizedFileURL != destination.standardizedFileURL {
            try writeSecondImage(from: comparison.secondImageURL, to: destination)
        }
        document.comparison = StoredComparison(geometry: comparison.geometry,
                                               secondImage: .companion(forDisplay: displayURL))
        return document
    }

    static func removeSecondImage(for displayURL: URL) throws {
        let url = secondImageURL(for: displayURL)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Copies image 2 into its companion file, replacing any earlier one
    /// atomically: a PNG keeps its bytes, anything else is re-encoded as an
    /// upright PNG, which keeps every decoded pixel.
    nonisolated static func writeSecondImage(from sourceURL: URL, to destinationURL: URL) throws {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let stagingURL = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(".BetterShot-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: stagingURL) }
        if CGImageSourceGetType(source) as String? == UTType.png.identifier {
            try FileManager.default.copyItem(at: sourceURL, to: stagingURL)
        } else {
            // Stored upright, so the PNG needs no orientation of its own.
            guard let image = AnnotationSecondImageDecoder.image(at: sourceURL),
                  let destination = CGImageDestinationCreateWithURL(
                    stagingURL as CFURL, UTType.png.identifier as CFString, 1, nil
                  ) else {
                throw CocoaError(.fileWriteUnknown)
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        }
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            _ = try FileManager.default.replaceItemAt(destinationURL, withItemAt: stagingURL)
        } else {
            try FileManager.default.moveItem(at: stagingURL, to: destinationURL)
        }
    }
}
