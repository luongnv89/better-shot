//
//  BatchResizeEngine.swift
//  BetterShot
//
//  Resizes several images to one exact canvas size and writes the copies to an
//  output folder (#11). This file is the bookkeeping: names, collisions, and
//  one result per image. It is Foundation-only and takes the renderer as a
//  closure, so a standalone check can drive it; the production renderer lives
//  in `BatchResizeEngine+Render.swift`.
//
//  Images are processed one at a time. An 8192 × 8192 canvas is a quarter-
//  gigabyte bitmap, so rendering several at once could exhaust memory.
//

import Foundation

nonisolated enum BatchResizeEngine {
    /// Where one image's copy was written, or the message to show beside it.
    enum Outcome: Equatable, Sendable {
        case written(URL)
        case failed(String)
    }

    /// What happened to one source image. A failure never stops the images
    /// after it.
    struct ItemResult: Equatable, Sendable {
        let source: URL
        let outcome: Outcome

        var destination: URL? {
            if case .written(let url) = outcome { url } else { nil }
        }

        var failureMessage: String? {
            if case .failed(let message) = outcome { message } else { nil }
        }
    }

    /// One result per source, in the order the sources were given.
    struct Report: Equatable, Sendable {
        let results: [ItemResult]

        var written: [URL] { results.compactMap(\.destination) }
        var failures: [ItemResult] { results.filter { $0.failureMessage != nil } }
    }

    /// What a cancelled image reports, so the window can tell Cancel apart
    /// from a real failure.
    static let cancelledMessage = "Cancelled"

    /// Thrown by a render closure to skip an image after the user cancels.
    struct Cancelled: LocalizedError, Sendable {
        var errorDescription: String? { BatchResizeEngine.cancelledMessage }
    }

    /// Writes `source` resized into `destination`. It must never write to
    /// `source`; the engine never passes a source as the destination.
    typealias Render = (_ source: URL, _ destination: URL) throws -> Void
    /// Called after each image with the number finished so far.
    typealias Progress = (_ completed: Int, _ total: Int, _ result: ItemResult) -> Void

    /// Resizes every source to `target` in `outputDirectory`, creating the
    /// folder when it is missing. Each output is named by
    /// `ScreenshotFileNaming.resizedFileName` and made unique against files
    /// already in the folder, earlier outputs of this batch, and every source,
    /// so nothing existing is overwritten and no source is ever written.
    static func run(
        sources: [URL],
        target: AnnotationCanvasSize,
        outputDirectory: URL,
        render: Render,
        progress: Progress? = nil
    ) -> Report {
        let fileManager = FileManager.default
        let directory = outputDirectory.standardizedFileURL
        var folderError: String?
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            folderError = message(for: error)
        }

        let sourceKeys = Set(sources.map(pathKey))
        var reserved = Set<String>()
        var results: [ItemResult] = []
        results.reserveCapacity(sources.count)

        for (index, source) in sources.enumerated() {
            let outcome: Outcome
            if let folderError {
                outcome = .failed(folderError)
            } else {
                let destination = destinationURL(
                    for: source,
                    target: target,
                    in: directory,
                    isTaken: { url in
                        let key = pathKey(url)
                        return reserved.contains(key) || sourceKeys.contains(key)
                            || fileManager.fileExists(atPath: url.path)
                    }
                )
                do {
                    try autoreleasepool { try render(source, destination) }
                    reserved.insert(pathKey(destination))
                    outcome = .written(destination)
                } catch {
                    outcome = .failed(message(for: error))
                }
            }
            let result = ItemResult(source: source, outcome: outcome)
            results.append(result)
            progress?(index + 1, sources.count, result)
        }
        return Report(results: results)
    }

    /// The first free name for `source`'s resized copy in `directory`:
    /// `shot-1280x800.png`, then `shot-1280x800-1.png`, and so on.
    static func destinationURL(
        for source: URL,
        target: AnnotationCanvasSize,
        in directory: URL,
        isTaken: (URL) -> Bool
    ) -> URL {
        let name = ScreenshotFileNaming.resizedFileName(of: source, width: target.width, height: target.height)
        return ScreenshotFileNaming.uniqueURL(for: name, in: directory, separator: "-", isTaken: isTaken)
    }

    /// macOS volumes are case-insensitive by default, so `Shot.png` and
    /// `shot.png` are treated as the same file.
    private static func pathKey(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
    }

    private static func message(for error: Error) -> String {
        let description = error.localizedDescription
        return description.isEmpty ? "The image could not be resized." : description
    }
}
