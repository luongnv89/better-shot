//
//  BatchResizeStore.swift
//  BetterShot
//
//  The batch resize window's model (#12): the session's phases plus the size,
//  background, and folder the user picks. The engine runs off the main thread
//  with a cancel flag it reads before each image; results come back to the
//  main actor as they finish. Nothing here is saved: the folder starts at the
//  screenshot folder and choosing another never changes that setting.
//

import AppKit
import Foundation
import Observation

/// What one run renders.
nonisolated struct BatchResizeJob: Sendable {
    let sources: [URL]
    let target: AnnotationCanvasSize
    let settings: AnnotationBackgroundSettings
    let outputFolder: URL
}

@MainActor
@Observable
final class BatchResizeStore {
    /// Runs a job on the calling (background) thread. The window uses the
    /// production engine; integration checks wrap it to watch the engine thread.
    typealias Runner = @Sendable (
        _ job: BatchResizeJob,
        _ isCancelled: @escaping @Sendable () -> Bool,
        _ progress: @escaping BatchResizeEngine.Progress
    ) -> BatchResizeEngine.Report

    enum SizeChoice: Hashable {
        case preset(AnnotationCanvasSizePreset)
        case custom
    }

    private(set) var session: BatchSession
    /// Images added while a batch runs; they join the next draft.
    private(set) var queued = BatchSources()
    var sizeChoice = SizeChoice.preset(.mac1280x800) { didSet { refreshPreviews() } }
    var customWidth = "1280" { didSet { refreshPreviews() } }
    var customHeight = "800" { didSet { refreshPreviews() } }
    var scaling = AnnotationCanvasScaling.fit { didSet { refreshPreviews() } }
    var background: AnnotationBackgroundStyle { didSet { refreshPreviews() } }
    private(set) var previews: [BatchItemID: BatchResizePreview] = [:]
    private(set) var previewFailures: [BatchItemID: String] = [:]
    var transferStatus: TransferStatus?
    var slideshow: BatchSlideshow?

    @ObservationIgnored private let runner: Runner
    @ObservationIgnored private var cancelFlag: CancelFlag?
    /// The size and look of the last run, which Retry reuses.
    @ObservationIgnored private var runLook: (target: AnnotationCanvasSize, settings: AnnotationBackgroundSettings)?
    @ObservationIgnored private var activeRunID = UUID()
    /// The settings each preview was rendered with, so a change re-renders only stale ones.
    @ObservationIgnored private var previewSettings: [BatchItemID: AnnotationBackgroundSettings] = [:]
    @ObservationIgnored private(set) var previewTask: Task<Void, Never>?

    init(
        outputFolder: URL? = nil,
        runner: @escaping Runner = BatchResizeStore.runEngine
    ) {
        // Resolved here, on the main actor, rather than in a nonisolated default argument.
        let folder = outputFolder ?? URL(fileURLWithPath: AppPreferences.saveDirectory, isDirectory: true)
        session = .editing(BatchDraft(outputFolder: folder))
        self.runner = runner
        // Default Look seeds the background; the batch offers colors and gradients only.
        let look = AppPreferences.defaultBeautifierConfig.annotationBackgroundSettings.style
        if case .customWallpaper = look {
            background = .none
        } else {
            background = look
        }
    }

    // MARK: Settings

    /// The exact output size, or nil while Custom Size holds something that is not a size.
    var target: AnnotationCanvasSize? {
        switch sizeChoice {
        case .preset(let preset):
            AnnotationCanvasSize(width: preset.width, height: preset.height, scaling: scaling)
        case .custom:
            switch AnnotationCanvasSize.parse(width: customWidth, height: customHeight) {
            case .success(let size): AnnotationCanvasSize(width: size.width, height: size.height, scaling: scaling)
            case .failure: nil
            }
        }
    }

    var sizeProblem: String? {
        guard case .custom = sizeChoice,
              case .failure(let error) = AnnotationCanvasSize.parse(width: customWidth, height: customHeight)
        else { return nil }
        return error.message
    }

    /// The batch's look: the chosen background on the exact canvas, as exported.
    var renderSettings: AnnotationBackgroundSettings? {
        guard let target else { return nil }
        var settings = BatchResizeEngine.settings(background: background)
        settings.fixedCanvasSize = target
        return settings
    }

    var outputFolder: URL {
        get {
            switch session {
            case .editing(let draft): draft.outputFolder
            case .running(let run): run.outputFolder
            case .finished(let outcome): outcome.outputFolder
            }
        }
        set {
            guard case .editing(var draft) = session else { return }
            draft.outputFolder = newValue
            session = .editing(draft)
        }
    }

    var isEditing: Bool {
        if case .editing = session { true } else { false }
    }

    var isRunning: Bool {
        if case .running = session { true } else { false }
    }

    /// Why Start is unavailable, or nil when it can start.
    var startProblem: String? {
        guard case .editing(let draft) = session else { return nil }
        if !draft.canStart { return "Add images to start." }
        return sizeProblem
    }

    // MARK: Images

    /// Adds images to the draft. While a batch runs they wait for the next
    /// one; after a batch finishes they start a new draft of their own, with
    /// any that were waiting, so finished images are not resized again.
    func add(_ sources: [URL]) {
        guard !sources.isEmpty else { return }
        switch session {
        case .editing(var draft):
            draft.add(sources)
            session = .editing(draft)
        case .running(let run):
            queued.queue(sources, excluding: run.results.map(\.item.source))
        case .finished(let outcome):
            session = .editing(BatchDraft(outputFolder: outcome.outputFolder, sources: queued.take() + sources))
            transferStatus = nil
            slideshow = nil
        }
        refreshPreviews()
    }

    func remove(_ id: BatchItemID) {
        guard case .editing(var draft) = session else { return }
        draft.remove(id)
        session = .editing(draft)
        if slideshow?.itemIDs.contains(id) == true {
            slideshow = nil
        }
        refreshPreviews()
    }

    /// Back to editing with the finished batch's images and any queued ones.
    func editAgain() {
        guard case .finished(let outcome) = session else { return }
        session = .editing(outcome.editAgain(adding: queued.take()))
        transferStatus = nil
        slideshow = nil
        refreshPreviews()
    }

    /// Opens the slideshow on `id`, stepping through every listed image.
    func openSlideshow(at id: BatchItemID? = nil) {
        slideshow = BatchSlideshow(itemIDs: session.results.map(\.item.id), startingAt: id)
    }

    // MARK: Running

    /// Starts resizing. The returned task ends once every image has a result.
    @discardableResult
    func start() -> Task<Void, Never>? {
        guard case .editing(let draft) = session, let target, let settings = renderSettings,
              let run = draft.start() else {
            return nil
        }
        slideshow = nil
        return launch(run, target: target, settings: settings)
    }

    /// Lets the image being resized finish and cancels the rest.
    func cancel() {
        guard case .running(var run) = session else { return }
        run.requestCancel()
        session = .running(run)
        cancelFlag?.cancel()
    }

    /// Runs every failed and cancelled image again, or only `id`.
    @discardableResult
    func retry(_ id: BatchItemID? = nil) -> Task<Void, Never>? {
        guard canRetry, case .finished(let outcome) = session, let look = runLook else { return nil }
        let items = outcome.retryItems.filter { id == nil || $0.item.id == id }
        guard let run = outcome.retry(items) else { return nil }
        return launch(run, target: look.target, settings: look.settings)
    }

    /// Closing the window cancels a running batch; the image in progress finishes.
    func windowClosed() {
        cancel()
        slideshow = nil
    }

    func dismissStatus() {
        transferStatus = nil
    }

    private func launch(
        _ run: BatchRun, target: AnnotationCanvasSize, settings: AnnotationBackgroundSettings
    ) -> Task<Void, Never> {
        let runID = UUID()
        let flag = CancelFlag()
        activeRunID = runID
        cancelFlag = flag
        runLook = (target, settings)
        session = .running(run)
        transferStatus = .working(stage: .exporting, progress: 0)
        let job = BatchResizeJob(sources: run.items.map(\.source), target: target, settings: settings,
                                 outputFolder: run.outputFolder)
        let runner = runner
        let onResult: @Sendable (Int, BatchResizeEngine.Outcome) -> Void = { [weak self] index, outcome in
            // Never wait for the main actor here: this runs on the engine thread.
            guard let self else { return }
            Task { @MainActor in self.record(outcome, forItemAt: index, runID: runID) }
        }
        return Task { [weak self] in
            let report = await Task.detached(priority: .userInitiated) {
                runner(job, { flag.isCancelled }, { completed, _, result in onResult(completed - 1, result.outcome) })
            }.value
            self?.finish(report, runID: runID)
        }
    }

    private func record(_ outcome: BatchResizeEngine.Outcome, forItemAt index: Int, runID: UUID) {
        guard runID == activeRunID, case .running(var run) = session else { return }
        run.record(outcome, forItemAt: index)
        session = .running(run)
        transferStatus = .working(stage: .exporting, progress: run.fraction)
    }

    private func finish(_ report: BatchResizeEngine.Report, runID: UUID) {
        guard runID == activeRunID, case .running(var run) = session else { return }
        for (index, result) in report.results.enumerated() {
            run.record(result.outcome, forItemAt: index)
        }
        let outcome = run.finish()
        session = .finished(outcome)
        cancelFlag = nil
        transferStatus = Self.transferStatus(for: outcome)
    }

    /// All written: the export card with Reveal (the copy, or the folder for
    /// several). Any failure: the failed card with Retry. Cancelled without
    /// failures: no card, since the user asked for it.
    static func transferStatus(for outcome: BatchOutcome) -> TransferStatus? {
        let written = outcome.written
        if outcome.failedCount == 0 && outcome.cancelledCount == 0 {
            return .exported(url: written.count == 1 ? written[0] : outcome.outputFolder)
        }
        guard outcome.failedCount > 0 else { return nil }
        let total = outcome.results.count
        let headline = outcome.failedCount == total
            ? "Batch resize failed"
            : "\(outcome.failedCount) of \(total) images failed"
        return .failed(headline: headline, message: "See each image's reason in the list, or retry.", canRetry: true)
    }

    /// The production engine: the image editor's export path, one image at a time.
    nonisolated static func runEngine(
        _ job: BatchResizeJob,
        isCancelled: @escaping @Sendable () -> Bool,
        progress: @escaping BatchResizeEngine.Progress
    ) -> BatchResizeEngine.Report {
        BatchResizeEngine.run(sources: job.sources, target: job.target, background: job.settings,
                              outputDirectory: job.outputFolder, isCancelled: isCancelled, progress: progress)
    }

    // MARK: Previews

    /// Renders missing and out-of-date previews one at a time off the main
    /// thread. Previews of removed images are dropped, so the cache holds at
    /// most one per listed image.
    private func refreshPreviews() {
        previewTask?.cancel()
        let items = session.results.map(\.item)
        let listed = Set(items.map(\.id))
        previews = previews.filter { listed.contains($0.key) }
        previewFailures = previewFailures.filter { listed.contains($0.key) }
        previewSettings = previewSettings.filter { listed.contains($0.key) }
        // A running or finished batch previews with the look it was started with.
        guard let settings = isEditing ? renderSettings : runLook?.settings else { return }
        let stale = items.filter { previewSettings[$0.id] != settings }
        guard !stale.isEmpty else { return }
        previewTask = Task { [weak self] in
            for item in stale {
                let source = item.source
                let result = await Task.detached(priority: .userInitiated) {
                    Result { try BatchResizePreviewRenderer.render(source: source, settings: settings) }
                }.value
                guard !Task.isCancelled, let self else { return }
                self.previewSettings[item.id] = settings
                switch result {
                case .success(let preview):
                    self.previews[item.id] = preview
                    self.previewFailures[item.id] = nil
                case .failure:
                    self.previews[item.id] = nil
                    self.previewFailures[item.id] = "No preview: the file can't be read as an image."
                }
            }
        }
    }

    /// Set on the main actor, read on the engine thread, so it is not main-actor isolated.
    nonisolated private final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        func cancel() {
            lock.withLock { cancelled = true }
        }

        var isCancelled: Bool {
            lock.withLock { cancelled }
        }
    }
}

extension BatchResizeStore {
    /// Retry runs once a batch has finished; an image that fails mid-run waits for the end.
    var canRetry: Bool {
        if case .finished = session { runLook != nil } else { false }
    }
}
