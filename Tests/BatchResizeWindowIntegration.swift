import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@testable import BetterShot

/// The Batch Resize window (#12) through its store and the production engine:
/// images are added, deduplicated, and removed; size, background, and folder
/// are chosen; previews show each original and its resized copy at the
/// target's proportions and match the export pixels (EXIF orientation
/// included) while nothing is written before Start; progress, per-image
/// results, and the export card follow the run; Retry re-runs only failed
/// and cancelled images; Cancel and closing the window stop the remaining
/// images; images added during a run wait for the next draft; the engine never
/// runs on the main thread; the screenshot folder setting is never changed.
/// Writes window snapshots to .build/batch-window-snapshots.
@main
struct BatchResizeWindowIntegration {
    static let snapshots = URL(fileURLWithPath: ".build/batch-window-snapshots", isDirectory: true)

    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        precondition(ProcessInfo.processInfo.environment["BETTERSHOT_TESTING"] == "1",
                     "Run through Tests/run-exports.sh")
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try? FileManager.default.removeItem(at: snapshots)
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)

        let inputs = directory.appendingPathComponent("in", isDirectory: true)
        try FileManager.default.createDirectory(at: inputs, withIntermediateDirectories: true)
        let fixtures = Fixtures(
            landscape: inputs.appendingPathComponent("landscape.png"),
            portrait: inputs.appendingPathComponent("portrait.jpg"),
            rotated: inputs.appendingPathComponent("rotated-exif6.jpg"),
            broken: inputs.appendingPathComponent("broken.png")
        )
        try write(makeImage(width: 1920, height: 1080), to: fixtures.landscape, type: .png)
        try write(makeImage(width: 900, height: 1600), to: fixtures.portrait, type: .jpeg)
        try write(makeImage(width: 1200, height: 800), to: fixtures.rotated, type: .jpeg, orientation: 6)
        try Data("not an image".utf8).write(to: fixtures.broken)

        let savedFolderSetting = UserDefaults.standard.object(forKey: "bs_saveDirectory") as? String
        try await checkBatch(fixtures, root: directory)
        let agreement = try await checkPreviewsMatchExport(fixtures, root: directory)
        try await checkCancel(fixtures, root: directory)
        try await checkCloseDuringRun(fixtures, root: directory)
        try await checkTransferCards(fixtures, root: directory)
        let folderSetting = UserDefaults.standard.object(forKey: "bs_saveDirectory") as? String
        precondition(folderSetting == savedFolderSetting,
                     "choosing a batch folder must never change the screenshot folder setting")
        try await snapshotWindow(fixtures, root: directory)
        print("PASS batch window: add/dedupe/remove, size/background/folder, previews at the target's proportions "
              + "matching the export (\(agreement)), nothing written before Start, ordered progress and results, "
              + "Retry only failed/cancelled, Cancel and close stop the rest, queued images, engine off main, "
              + "one-copy and all-failed cards")
    }

    struct Fixtures {
        let landscape: URL
        let portrait: URL
        let rotated: URL
        let broken: URL
    }

    // MARK: - Add, preview, start, results, retry

    @MainActor static func checkBatch(_ fixtures: Fixtures, root: URL) async throws {
        let probe = EngineProbe()
        let store = BatchResizeStore(runner: probe.runner)
        let output = root.appendingPathComponent("chosen/out", isDirectory: true)
        try await checkDraft(store, fixtures: fixtures, output: output)
        try await checkRun(store, probe: probe, output: output)
        try snapshotStates("finished", store)
        try await checkRetry(store, probe: probe, fixtures: fixtures, output: output)
    }

    /// AC1 and AC2: add (deduplicated), remove, size, background, folder, and
    /// previews for every readable image with nothing written yet (P4).
    @MainActor static func checkDraft(_ store: BatchResizeStore, fixtures: Fixtures, output: URL) async throws {
        precondition(store.outputFolder.standardizedFileURL.path
                     == URL(fileURLWithPath: AppPreferences.saveDirectory).standardizedFileURL.path,
                     "the folder starts at the screenshot folder")
        precondition(store.startProblem == "Add images to start." && store.start() == nil,
                     "an empty batch cannot start")
        store.add([fixtures.landscape, fixtures.portrait, fixtures.broken, fixtures.landscape])
        store.add([fixtures.rotated])
        precondition(store.session.results.map(\.item.source)
                     == [fixtures.landscape, fixtures.portrait, fixtures.broken, fixtures.rotated])
        store.remove(store.session.results[3].item.id)
        precondition(store.session.results.map(\.item.source)
                     == [fixtures.landscape, fixtures.portrait, fixtures.broken], "Remove drops the image")

        store.sizeChoice = .custom
        store.customWidth = "12a"
        precondition(store.sizeProblem == "Enter a whole number of pixels for each side." && store.start() == nil,
                     "a custom size that is not a number blocks Start and says why")
        store.customWidth = "9000"
        precondition(store.sizeProblem == "Each side must be 1 to 8192 pixels." && store.startProblem != nil,
                     "an out-of-range custom size blocks Start")
        store.customWidth = "1000"
        precondition(store.target == AnnotationCanvasSize(width: 1000, height: 800) && store.startProblem == nil)
        store.sizeChoice = .preset(.mac1280x800)
        store.background = .solid(.green)
        store.outputFolder = output
        precondition(store.outputFolder == output)

        await store.previewTask?.value
        let ids = store.session.results.map(\.item.id)
        for (id, source) in zip(ids.prefix(2), [fixtures.landscape, fixtures.portrait]) {
            guard let preview = store.previews[id] else {
                preconditionFailure("\(source.lastPathComponent) has a preview")
            }
            let original = preview.original, resized = preview.resized
            precondition(max(original.width, original.height) <= 640, "the original preview is a thumbnail")
            precondition(abs(Double(original.width) / Double(original.height)
                             - preview.originalSize.width / preview.originalSize.height) < 0.01,
                         "the original preview keeps the source's shape")
            precondition(max(resized.width, resized.height) == 640
                         && abs(Double(resized.width) * 800 / 1280 - Double(resized.height)) <= 1,
                         "the resized preview has 1280 × 800 proportions, got \(resized.width) × \(resized.height)")
        }
        precondition(store.previews[ids[2]] == nil && store.previewFailures[ids[2]] != nil,
                     "an unreadable image says it has no preview")
        let beforeStart = (try? FileManager.default.contentsOfDirectory(atPath: output.path)) ?? []
        precondition(beforeStart.isEmpty, "previews never write to the output folder, found \(beforeStart)")
    }

    /// What the window showed when the engine reported an image.
    struct ProgressSnapshot {
        let completed: Int
        let statuses: [BatchItemStatus]
        let card: TransferStatus?
    }

    /// AC4: progress, per-image results, and the result card.
    @MainActor static func checkRun(_ store: BatchResizeStore, probe: EngineProbe, output: URL) async throws {
        var snapshots: [ProgressSnapshot] = []
        probe.onProgress = { completed in
            // Results reach the main actor in order, so by now every earlier image is shown.
            DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    let statuses = store.session.results.map(\.status)
                    snapshots.append(ProgressSnapshot(completed: completed, statuses: statuses,
                                                      card: store.transferStatus))
                }
            }
        }
        let task = store.start()
        precondition(store.isRunning && store.transferStatus == .working(stage: .exporting, progress: 0),
                     "Start shows the progress card at 0%")
        precondition(store.session.results.map(\.status) == [.working, .pending, .pending])
        await task?.value
        probe.onProgress = nil
        precondition(probe.progress.map(\.0) == [1, 2, 3] && probe.progress.allSatisfy { $0.1 == 3 })
        precondition(snapshots.count == 3)
        precondition(snapshots[1].completed == 2 && snapshots[1].card == .working(stage: .exporting, progress: 1.0 / 3)
                     && writtenName(snapshots[1].statuses[0]) == "landscape-1280x800.png"
                     && snapshots[1].statuses[1] == .working,
                     "after the first image its row is written and the card shows 33%: \(snapshots[1])")
        precondition(snapshots[2].card == .working(stage: .exporting, progress: 2.0 / 3))

        let written = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
        precondition(written == ["landscape-1280x800.png", "portrait-1280x800.png"], "got \(written)")
        for name in written {
            let image = load(output.appendingPathComponent(name))
            precondition(image.width == 1280 && image.height == 800, "\(name) is \(image.width) × \(image.height)")
        }
        let results = store.session.results.map(\.status)
        precondition(writtenName(results[0]) == "landscape-1280x800.png"
                     && writtenName(results[1]) == "portrait-1280x800.png",
                     "rows show where each copy went: \(results)")
        guard case .failed(let reason) = results[2], !reason.isEmpty,
              reason != BatchResizeEngine.cancelledMessage else {
            preconditionFailure("the unreadable image fails with a reason, got \(results[2])")
        }
        guard case .failed(let headline, _, true) = store.transferStatus, headline == "1 of 3 images failed" else {
            let card = String(describing: store.transferStatus)
            preconditionFailure("a failure shows the failed card with Retry, got \(card)")
        }
        precondition(!probe.ranOnMain, "the engine never runs on the main thread")
    }

    /// Retry after the unreadable image is fixed: only it runs, the written
    /// copies are not repeated, and the card turns to Export complete.
    @MainActor static func checkRetry(
        _ store: BatchResizeStore, probe: EngineProbe, fixtures: Fixtures, output: URL
    ) async throws {
        let ids = store.session.results.map(\.item.id)
        try write(makeImage(width: 600, height: 600), to: fixtures.broken, type: .png)
        defer { try? Data("not an image".utf8).write(to: fixtures.broken) }
        precondition(store.retry(ids[0]) == nil, "a written image cannot be retried")
        guard let retry = store.retry(ids[2]) else { preconditionFailure("a failed image can be retried") }
        await retry.value
        precondition(probe.jobs.last == [fixtures.broken], "Retry runs only the failed image")
        let after = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
        precondition(after == ["broken-1280x800.png", "landscape-1280x800.png", "portrait-1280x800.png"],
                     "Retry writes the failed image and repeats nothing, got \(after)")
        precondition(writtenName(store.session.results[2].status) == "broken-1280x800.png"
                     && writtenName(store.session.results[0].status) == "landscape-1280x800.png")
        precondition(store.transferStatus == .exported(url: output), "a complete batch reveals its folder")
        precondition(!probe.ranOnMain, "the engine never runs on the main thread")
    }

    static func writtenName(_ status: BatchItemStatus) -> String? {
        if case .written(let url) = status { url.lastPathComponent } else { nil }
    }

    // MARK: - Preview against export

    @MainActor static func checkPreviewsMatchExport(_ fixtures: Fixtures, root: URL) async throws -> String {
        let store = BatchResizeStore(runner: EngineProbe().runner)
        store.add([fixtures.rotated, fixtures.landscape])
        store.sizeChoice = .preset(.iPhone1242x2688)
        store.background = .solid(.black)
        let output = root.appendingPathComponent("compare", isDirectory: true)
        store.outputFolder = output
        await store.previewTask?.value
        let previews = store.session.results.map { store.previews[$0.item.id] }
        await store.start()?.value
        var differences: [String] = []
        for (result, preview) in zip(store.session.results, previews) {
            guard case .written(let url) = result.status, let preview else {
                preconditionFailure("\(result.item.source.lastPathComponent) exports and previews")
            }
            let exported = load(url)
            precondition(exported.width == 1242 && exported.height == 2688)
            let difference = meanDifference(preview.resized, exported)
            precondition(difference < 4, "\(result.item.source.lastPathComponent) preview differs from the export "
                         + "by \(difference) per channel")
            differences.append(String(format: "%.2f", difference))
        }
        return "mean difference " + differences.joined(separator: ", ")
    }

    // MARK: - Transfer cards

    /// A row that fails mid-run offers no Retry until the batch finishes.
    @MainActor static func checkNoRetryWhileRunning(_ fixtures: Fixtures, root: URL) async throws {
        let probe = EngineProbe()
        let store = BatchResizeStore(runner: probe.runner)
        store.add([fixtures.broken, fixtures.landscape])
        store.outputFolder = root.appendingPathComponent("retry-running", isDirectory: true)
        let gate = DispatchSemaphore(value: 0)
        let reachedSecond = AsyncSignal()
        probe.beforeImage = { index in
            guard index == 2 else { return }
            reachedSecond.signal()
            gate.wait()
        }
        let task = store.start()
        await reachedSecond.wait()
        let failedID = store.session.results[0].item.id
        guard case .failed = store.session.results[0].status else {
            preconditionFailure("the unreadable image fails mid-run, got \(store.session.results[0].status)")
        }
        precondition(store.isRunning && !store.canRetry && store.retry(failedID) == nil && store.retry() == nil,
                     "Retry is unavailable while the batch runs")
        gate.signal()
        await task?.value
        probe.beforeImage = nil
        precondition(store.canRetry && store.session.results[0].status.isRetryable, "Retry returns once it finishes")
    }

    /// AC4: a one-image batch reveals the written copy itself, not the folder;
    /// a batch where every image fails says so and offers Retry.
    @MainActor static func checkTransferCards(_ fixtures: Fixtures, root: URL) async throws {
        let single = BatchResizeStore(runner: EngineProbe().runner)
        let singleOutput = root.appendingPathComponent("single", isDirectory: true)
        single.add([fixtures.landscape])
        single.outputFolder = singleOutput
        await single.start()?.value
        guard case .written(let copy) = single.session.results[0].status else {
            preconditionFailure("the only image is written, got \(single.session.results[0].status)")
        }
        precondition(copy.lastPathComponent == "landscape-1280x800.png" && copy != singleOutput)
        precondition(single.transferStatus == .exported(url: copy), "one written copy reveals that file, "
                     + "got \(String(describing: single.transferStatus))")

        let broken = BatchResizeStore(runner: EngineProbe().runner)
        try await checkNoRetryWhileRunning(fixtures, root: root)

        broken.add([fixtures.broken])
        broken.outputFolder = root.appendingPathComponent("all-failed", isDirectory: true)
        await broken.start()?.value
        precondition(broken.session.results.allSatisfy { if case .failed = $0.status { true } else { false } },
                     "every unreadable image fails: \(broken.session.results.map(\.status))")
        guard case .failed(let headline, _, let canRetry) = broken.transferStatus,
              headline == "Batch resize failed", canRetry else {
            preconditionFailure("an all-failed batch shows the failed card with Retry, "
                                + "got \(String(describing: broken.transferStatus))")
        }
    }

}

// MARK: - Cancel and close

extension BatchResizeWindowIntegration {

    /// P6: Cancel during the first image lets it finish and writes nothing
    /// else; Retry then resizes the cancelled images with a fresh run.
    @MainActor static func checkCancel(_ fixtures: Fixtures, root: URL) async throws {
        let probe = EngineProbe()
        let store = BatchResizeStore(runner: probe.runner)
        let output = root.appendingPathComponent("cancel", isDirectory: true)
        store.add([fixtures.landscape, fixtures.portrait, fixtures.rotated])
        store.outputFolder = output
        probe.onProgress = { completed in
            guard completed == 1 else { return }
            DispatchQueue.main.sync { MainActor.assumeIsolated { store.cancel() } }
        }
        await store.start()?.value
        probe.onProgress = nil
        let files = try FileManager.default.contentsOfDirectory(atPath: output.path)
        precondition(files == ["landscape-1280x800.png"], "Cancel stops the remaining images, got \(files)")
        let statuses = store.session.results.map(\.status)
        precondition(statuses.dropFirst().allSatisfy { $0 == .cancelled }, "the rest are Cancelled: \(statuses)")
        precondition(store.transferStatus == nil, "a cancelled batch without failures shows no card")

        guard let retry = store.retry() else { preconditionFailure("cancelled images can be retried") }
        await retry.value
        precondition(probe.jobs.last == [fixtures.portrait, fixtures.rotated],
                     "Retry runs only the cancelled images, never the written one")
        let after = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
        precondition(after == ["landscape-1280x800.png", "portrait-1280x800.png", "rotated-exif6-1280x800.png"],
                     "a retry after Cancel writes the cancelled images once each, got \(after)")
        precondition(store.transferStatus == .exported(url: output), "a complete batch reveals its folder")
        precondition(store.retry() == nil, "nothing left to retry")
        precondition(!probe.ranOnMain)

        // Images added after a batch finishes start a new draft without the finished ones.
        store.add([fixtures.broken])
        precondition(store.isEditing && store.session.results.map(\.item.source) == [fixtures.broken]
                     && store.outputFolder == output && store.transferStatus == nil,
                     "adding after a batch starts a new draft of just the new images")
    }

    // Closing the window during a run

    /// Closing the window while the second image waits cancels it and the
    /// rest; images opened during the run wait for the next draft; reopening
    /// shows the finished batch.
    @MainActor static func checkCloseDuringRun(_ fixtures: Fixtures, root: URL) async throws {
        let probe = EngineProbe()
        let store = BatchResizeStore(runner: probe.runner)
        let controller = BatchResizeWindowController(store: store)
        let output = root.appendingPathComponent("close", isDirectory: true)
        controller.open(sources: [fixtures.landscape, fixtures.portrait, fixtures.rotated])
        precondition(controller.window?.isVisible == true)
        store.outputFolder = output

        let gate = DispatchSemaphore(value: 0)
        let reachedSecond = AsyncSignal()
        probe.beforeImage = { index in
            guard index == 2 else { return }
            reachedSecond.signal()
            gate.wait()
        }
        let task = store.start()
        await reachedSecond.wait()

        let extra = root.appendingPathComponent("extra.png")
        try write(makeImage(width: 400, height: 300), to: extra, type: .png)
        controller.open(sources: [extra, extra, fixtures.landscape])
        precondition(store.queued.queued == [extra],
                     "images opened during a run are queued once, skipping those already in the batch")
        precondition(writtenName(store.session.results[0].status) == "landscape-1280x800.png"
                     && store.session.results[1].status == .working, "the first image shows Saved during the run")
        // A running batch refuses Start, Remove, and a new folder.
        precondition(store.start() == nil, "a running batch cannot start again")
        store.remove(store.session.results[0].item.id)
        store.outputFolder = root.appendingPathComponent("elsewhere", isDirectory: true)
        precondition(store.session.results.count == 3 && store.outputFolder == output,
                     "a running batch keeps its images and folder")
        try snapshotStates("running", store)

        controller.window?.close()
        gate.signal()
        await task?.value
        probe.beforeImage = nil
        let files = try FileManager.default.contentsOfDirectory(atPath: output.path)
        precondition(files == ["landscape-1280x800.png"], "closing stops the remaining images, got \(files)")
        precondition(store.session.results.dropFirst().allSatisfy { $0.status == .cancelled })
        await store.previewTask?.value
        precondition(store.session.results.allSatisfy { store.previews[$0.item.id] != nil },
                     "previews still finish when the batch starts before they do")
        try snapshotStates("cancelled", store)

        controller.open()
        guard case .finished = store.session else { preconditionFailure("reopening shows the finished batch") }
        store.editAgain()
        precondition(store.session.results.map(\.item.source)
                     == [fixtures.landscape, fixtures.portrait, fixtures.rotated, extra],
                     "the next draft has the batch's images and the queued one once")
        precondition(store.queued.queued.isEmpty)
        controller.window?.close()
        precondition(!probe.ranOnMain)
    }

}

// MARK: - Snapshots

extension BatchResizeWindowIntegration {

    @MainActor static func snapshotWindow(_ fixtures: Fixtures, root: URL) async throws {
        let store = BatchResizeStore(runner: EngineProbe().runner)
        store.add([fixtures.landscape, fixtures.portrait, fixtures.rotated, fixtures.broken])
        store.background = .gradient(AnnotationBackgroundGradient.presets[0])
        store.outputFolder = root.appendingPathComponent("A folder with a rather long name for the narrow window")
        await store.previewTask?.value
        try snapshotStates("editing", store)

        store.openSlideshow(at: store.session.results[1].item.id)
        try snapshotStates("slideshow", store)
        store.slideshow = nil

        store.sizeChoice = .custom
        store.customWidth = "9000"
        try snapshotStates("custom-size", store)

        let empty = BatchResizeStore(runner: EngineProbe().runner)
        try snapshotStates("empty", empty)
    }

    @MainActor static func snapshotStates(_ name: String, _ store: BatchResizeStore) throws {
        for scheme in [ColorScheme.light, .dark] {
            for size in [BatchResizeView.minimumSize, NSSize(width: 980, height: 660)] {
                let url = snapshots.appendingPathComponent("\(name)-\(scheme)-\(Int(size.width)).png")
                try snapshot(BatchResizeView(store: store), scheme: scheme, size: size, to: url)
            }
        }
    }

    @MainActor static func snapshot<V: View>(_ view: V, scheme: ColorScheme, size: NSSize, to url: URL) throws {
        let appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        let hosting = NSHostingView(rootView: view
            .environment(\.colorScheme, scheme)
            .frame(width: size.width, height: size.height))
        hosting.appearance = appearance
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = hosting
        defer { window.contentView = nil; window.close() }
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            preconditionFailure("The batch window failed to render")
        }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }

}

// MARK: - Fixtures and pixels

extension BatchResizeWindowIntegration {

    /// Red on the left half, blue on the right, so orientation and cropping show.
    static func makeImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }

    static func write(_ image: CGImage, to url: URL, type: UTType, orientation: Int? = nil) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func load(_ url: URL) -> CGImage {
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
        precondition(CGImageSourceGetType(source) as String? == UTType.png.identifier, "outputs are PNG")
        return CGImageSourceCreateImageAtIndex(source, 0, nil)!
    }

    /// RGBA bytes in sRGB at `width` × `height`.
    static func pixels(_ image: CGImage, width: Int, height: Int) -> [UInt8] {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                         count: width * height * 4))
    }

    /// Mean absolute difference per color channel, 0...255, with the export
    /// downscaled to the preview's size.
    static func meanDifference(_ preview: CGImage, _ exported: CGImage) -> Double {
        let width = preview.width, height = preview.height
        let lhs = pixels(preview, width: width, height: height)
        let rhs = pixels(exported, width: width, height: height)
        var total = 0
        for offset in stride(from: 0, to: lhs.count, by: 4) {
            for channel in 0..<3 {
                total += abs(Int(lhs[offset + channel]) - Int(rhs[offset + channel]))
            }
        }
        return Double(total) / Double(width * height * 3)
    }
}

// MARK: - Engine probe

/// Wraps the production engine to watch the engine thread: the sources of
/// each job, progress in order, whether anything ran on the main thread, and
/// hooks that run synchronously before each image and after each result.
final class EngineProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var _jobs: [[URL]] = []
    private var _progress: [(Int, Int)] = []
    private var _ranOnMain = false
    private var checks = 0
    private var _beforeImage: (@Sendable (Int) -> Void)?
    private var _onProgress: (@Sendable (Int) -> Void)?

    var jobs: [[URL]] { lock.withLock { _jobs } }
    var progress: [(Int, Int)] { lock.withLock { _progress } }
    var ranOnMain: Bool { lock.withLock { _ranOnMain } }
    /// Called with the 1-based image number before that image renders.
    var beforeImage: (@Sendable (Int) -> Void)? {
        get { lock.withLock { _beforeImage } }
        set { lock.withLock { _beforeImage = newValue } }
    }
    /// Called with the completed count before the store hears about it.
    var onProgress: (@Sendable (Int) -> Void)? {
        get { lock.withLock { _onProgress } }
        set { lock.withLock { _onProgress = newValue } }
    }

    var runner: BatchResizeStore.Runner {
        { [self] job, isCancelled, progress in
            precondition(!Thread.isMainThread, "the engine never runs on the main thread")
            lock.withLock {
                _jobs.append(job.sources)
                _progress = []
                checks = 0
                _ranOnMain = _ranOnMain || Thread.isMainThread
            }
            return BatchResizeStore.runEngine(job, isCancelled: {
                let index = self.lock.withLock {
                    self.checks += 1
                    self._ranOnMain = self._ranOnMain || Thread.isMainThread
                    return self.checks
                }
                self.beforeImage?(index)
                return isCancelled()
            }, progress: { completed, total, result in
                self.lock.withLock {
                    self._progress.append((completed, total))
                    self._ranOnMain = self._ranOnMain || Thread.isMainThread
                }
                self.onProgress?(completed)
                progress(completed, total, result)
            })
        }
    }
}

/// Lets the main actor await a signal sent from the engine thread.
final class AsyncSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var signalled = false
    private var continuation: CheckedContinuation<Void, Never>?

    func signal() {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            signalled = true
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume()
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            let ready = lock.withLock { () -> Bool in
                if signalled { return true }
                self.continuation = continuation
                return false
            }
            if ready { continuation.resume() }
        }
    }
}
