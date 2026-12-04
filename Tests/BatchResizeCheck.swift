import Foundation

/// Batch resize bookkeeping (#11) with a stand-in renderer: one result per
/// image in order, a failure never stops the rest, names come from
/// `ScreenshotFileNaming`, and no output ever lands on a source or an
/// existing file.
@main
enum BatchResizeCheck {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BatchResizeCheck-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try checkNamesAndFailures(root)
        try checkCollisions(root)
        try checkOutputFolderBesideSources(root)
        try checkFolderErrors(root)
        print("batch resize: ordered results, failure isolation, names, collisions, sources untouched, folder errors")
    }

    static func makeSource(_ name: String, in directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try Data("source \(name)".utf8).write(to: url)
        return url
    }

    /// A stand-in renderer that writes a marker, or fails for names containing "broken".
    static func render(_ source: URL, _ destination: URL) throws {
        guard !source.lastPathComponent.contains("broken") else {
            throw Failure(errorDescription: "\(source.lastPathComponent) is not an image.")
        }
        try Data("resized \(source.lastPathComponent)".utf8).write(to: destination)
    }

    static func checkNamesAndFailures(_ root: URL) throws {
        let input = root.appendingPathComponent("input", isDirectory: true)
        let output = root.appendingPathComponent("output/nested", isDirectory: true)
        let sources = try [
            makeSource("first.png", in: input),
            makeSource("broken.png", in: input),
            makeSource("third.jpeg", in: input),
            input.appendingPathComponent("missing.png")
        ]
        let target = AnnotationCanvasSizePreset.mac1280x800.size
        var progress: [(Int, Int)] = []
        let report = BatchResizeEngine.run(
            sources: sources, target: target, outputDirectory: output,
            render: { source, destination in
                precondition(!sources.contains(destination), "a source must never be a destination")
                if source.lastPathComponent == "missing.png" { throw CocoaError(.fileReadNoSuchFile) }
                try render(source, destination)
            },
            progress: { completed, total, _ in progress.append((completed, total)) }
        )
        precondition(report.results.map(\.source) == sources, "one result per source, in order")
        precondition(progress.map(\.0) == [1, 2, 3, 4] && progress.allSatisfy { $0.1 == 4 }, "progress per image")
        precondition(report.written.map(\.lastPathComponent) == ["first-1280x800.png", "third-1280x800.png"],
                     "names come from ScreenshotFileNaming, got \(report.written)")
        precondition(report.written.allSatisfy { $0.deletingLastPathComponent().standardizedFileURL
                .resolvingSymlinksInPath() == output.standardizedFileURL.resolvingSymlinksInPath() },
                     "outputs go to the chosen folder, which is created when missing")
        precondition(report.failures.map(\.source.lastPathComponent) == ["broken.png", "missing.png"])
        precondition(report.results[1].failureMessage == "broken.png is not an image.",
                     "a failure carries its message, got \(String(describing: report.results[1].failureMessage))")
        precondition(report.results[3].failureMessage?.isEmpty == false, "a missing file is reported")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
        precondition(leftovers == ["first-1280x800.png", "third-1280x800.png"],
                     "failed images write nothing: \(leftovers)")
        for source in sources.prefix(3) {
            let contents = try String(contentsOf: source, encoding: .utf8)
            precondition(contents == "source \(source.lastPathComponent)",
                         "\(source.lastPathComponent) must be untouched")
        }
    }

    /// Same names from two folders, different extensions, different case, and
    /// a previous run's outputs all get their own file.
    static func checkCollisions(_ root: URL) throws {
        let output = root.appendingPathComponent("collisions", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let existing = output.appendingPathComponent("shot-1242x2688.png")
        try Data("keep me".utf8).write(to: existing)
        let sources = try [
            makeSource("shot.png", in: root.appendingPathComponent("a")),
            makeSource("shot.jpg", in: root.appendingPathComponent("b")),
            makeSource("SHOT.png", in: root.appendingPathComponent("c"))
        ]
        let target = AnnotationCanvasSizePreset.iPhone1242x2688.size
        let first = BatchResizeEngine.run(sources: sources, target: target, outputDirectory: output, render: render)
        precondition(first.failures.isEmpty)
        precondition(first.written.map(\.lastPathComponent)
                     == ["shot-1242x2688-1.png", "shot-1242x2688-2.png", "SHOT-1242x2688-3.png"],
                     "collisions are numbered, got \(first.written.map(\.lastPathComponent))")
        let kept = try String(contentsOf: existing, encoding: .utf8)
        precondition(kept == "keep me", "existing files are never overwritten")
        let second = BatchResizeEngine.run(sources: [sources[0]], target: target, outputDirectory: output,
                                           render: render)
        precondition(second.written.map(\.lastPathComponent) == ["shot-1242x2688-4.png"], "a rerun never overwrites")
    }

    /// Writing into the sources' own folder must never replace a source, even
    /// one already named like a resized copy.
    static func checkOutputFolderBesideSources(_ root: URL) throws {
        let folder = root.appendingPathComponent("same", isDirectory: true)
        let sources = try [
            makeSource("icon.png", in: folder),
            makeSource("icon-1280x800.png", in: folder)
        ]
        let report = BatchResizeEngine.run(sources: sources, target: AnnotationCanvasSize(width: 1280, height: 800),
                                           outputDirectory: folder, render: render)
        precondition(report.failures.isEmpty)
        precondition(report.written.map(\.lastPathComponent) == ["icon-1280x800-1.png", "icon-1280x800-1280x800.png"],
                     "got \(report.written.map(\.lastPathComponent))")
        for source in sources {
            let contents = try String(contentsOf: source, encoding: .utf8)
            precondition(contents == "source \(source.lastPathComponent)",
                         "\(source.lastPathComponent) must be untouched")
        }
    }

    /// An output folder that cannot be created fails every image with that reason.
    static func checkFolderErrors(_ root: URL) throws {
        let file = root.appendingPathComponent("not-a-folder")
        try Data().write(to: file)
        let sources = try [makeSource("one.png", in: root), makeSource("two.png", in: root)]
        var rendered = 0
        let report = BatchResizeEngine.run(sources: sources, target: AnnotationCanvasSize(width: 10, height: 10),
                                           outputDirectory: file.appendingPathComponent("out"),
                                           render: { _, _ in rendered += 1 })
        precondition(rendered == 0 && report.failures.count == 2 && report.written.isEmpty)
        precondition(report.failures.allSatisfy { $0.failureMessage?.isEmpty == false })
        let empty = BatchResizeEngine.run(sources: [], target: AnnotationCanvasSize(width: 10, height: 10),
                                          outputDirectory: root, render: render)
        precondition(empty.results.isEmpty)
    }
}
