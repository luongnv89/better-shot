//
//  ComparisonImageSources.swift
//  BetterShot
//

import Foundation
import UniformTypeIdentifiers

/// Where image 2 comes from besides the file picker (#10): a drop on the
/// editor, the Media Gallery, or the newest other capture. Pure, so the
/// standalone check covers it; the editor model adapts History records and
/// gallery items to `Candidate`s and names the open capture's files.
nonisolated enum ComparisonImageSources {
    /// A capture the editor could offer as image 2.
    struct Candidate: Identifiable, Equatable, Sendable {
        let title: String
        let url: URL
        let isScreenshot: Bool

        /// `choices` keeps each file once, so its path identifies it.
        var id: String { url.standardizedFileURL.path }
    }

    /// The image files in a drop, in order. Web links, folders and other files are left out.
    static func imageFileURLs(_ urls: [URL]) -> [URL] {
        urls.filter { $0.isFileURL && isImageFile($0) }
    }

    static func isImageFile(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }

    /// The open capture's files and the image 2 companion beside each, so a
    /// capture is never offered as its own second image.
    static func excludedPaths(for openFiles: [URL]) -> Set<String> {
        Set(openFiles.flatMap { [$0, CommittedSecondImage.companionURL(forDisplay: $0)] }
            .map(\.standardizedFileURL.path))
    }

    /// The screenshots that can be image 2, in the order given (newest first
    /// for History and the gallery): image files that exist and are not
    /// excluded, each file once.
    static func choices(
        _ candidates: [Candidate], excluding excluded: Set<String>, fileExists: (URL) -> Bool
    ) -> [Candidate] {
        var seen = excluded
        return candidates.filter { candidate in
            guard candidate.isScreenshot, isImageFile(candidate.url),
                  !seen.contains(candidate.id), fileExists(candidate.url) else { return false }
            seen.insert(candidate.id)
            return true
        }
    }
}
