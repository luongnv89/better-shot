//
//  BatchResizeSession.swift
//  BetterShot
//
//  The batch resize window's state (#12) as three phases: a draft the user
//  edits, a run in progress, and the finished results. Each phase offers only
//  its own actions, so a running batch cannot gain or lose images, and Retry
//  takes proofs that only a finished batch can make for its failed or
//  cancelled images. Foundation-only, so a standalone check can drive every
//  transition; sizes and backgrounds stay in the window's store.
//

import Foundation

nonisolated struct BatchItemID: Hashable, Sendable {
    private let raw: UUID

    fileprivate init() {
        raw = UUID()
    }
}

/// One image in the batch. The ID tells two rows apart even after a source
/// is removed and added again.
nonisolated struct BatchItem: Hashable, Sendable {
    let id: BatchItemID
    let source: URL
}

nonisolated enum BatchItemStatus: Equatable, Sendable {
    case pending
    case working
    case written(URL)
    case failed(String)
    case cancelled

    var isFinished: Bool {
        switch self {
        case .pending, .working: false
        case .written, .failed, .cancelled: true
        }
    }

    /// Failed and cancelled images can run again; a written copy never does,
    /// so Retry adds no duplicate `-1` files.
    var isRetryable: Bool {
        switch self {
        case .failed, .cancelled: true
        case .pending, .working, .written: false
        }
    }
}

nonisolated struct BatchResult: Equatable, Sendable {
    let item: BatchItem
    let status: BatchItemStatus
}

/// Proof that an image may run again: only a finished batch makes one, and
/// only for an image that failed or was cancelled.
nonisolated struct BatchRetryItem: Equatable, Sendable {
    let item: BatchItem

    private init(item: BatchItem) {
        self.item = item
    }

    fileprivate static func retryable(in results: [BatchResult]) -> [BatchRetryItem] {
        results.filter(\.status.isRetryable).map { BatchRetryItem(item: $0.item) }
    }
}

/// Images waiting for Start. Adding a source that is already listed does nothing.
nonisolated struct BatchDraft: Sendable {
    private(set) var items: [BatchItem] = []
    var outputFolder: URL

    init(outputFolder: URL, sources: [URL] = []) {
        self.outputFolder = outputFolder
        add(sources)
    }

    mutating func add(_ sources: [URL]) {
        var listed = Set(items.map { BatchSources.key($0.source) })
        for source in sources where listed.insert(BatchSources.key(source)).inserted {
            items.append(BatchItem(id: BatchItemID(), source: source))
        }
    }

    mutating func remove(_ id: BatchItemID) {
        items.removeAll { $0.id == id }
    }

    var canStart: Bool { !items.isEmpty }

    /// Nil when there is nothing to resize.
    func start() -> BatchRun? {
        guard canStart else { return nil }
        return BatchRun(items: items, outputFolder: outputFolder, carried: [])
    }
}

/// A batch in progress. Images run one at a time in list order, so the
/// engine's progress count says which image just finished.
nonisolated struct BatchRun: Sendable {
    let items: [BatchItem]
    let outputFolder: URL
    /// The finished batch a retry came from; its other rows keep their results.
    private let carried: [BatchResult]
    private(set) var statuses: [BatchItemID: BatchItemStatus]
    private(set) var isCancelRequested = false

    fileprivate init(items: [BatchItem], outputFolder: URL, carried: [BatchResult]) {
        self.items = items
        self.outputFolder = outputFolder
        self.carried = carried
        var statuses: [BatchItemID: BatchItemStatus] = [:]
        for item in items {
            statuses[item.id] = .pending
        }
        if let first = items.first {
            statuses[first.id] = .working
        }
        self.statuses = statuses
    }

    /// Records the engine's result for `items[index]` and marks the next image
    /// working. Only the engine's cancellation message reads as Cancelled; any
    /// other failure stays a failure even after Cancel.
    mutating func record(_ outcome: BatchResizeEngine.Outcome, forItemAt index: Int) {
        guard items.indices.contains(index) else { return }
        let id = items[index].id
        guard statuses[id]?.isFinished == false else { return }
        switch outcome {
        case .written(let url):
            statuses[id] = .written(url)
        case .failed(let message) where message == BatchResizeEngine.cancelledMessage:
            statuses[id] = .cancelled
        case .failed(let message):
            statuses[id] = .failed(message)
        }
        let next = index + 1
        if !isCancelRequested, items.indices.contains(next), statuses[items[next].id] == .pending {
            statuses[items[next].id] = .working
        }
    }

    /// The image being resized finishes; the rest end up Cancelled.
    mutating func requestCancel() {
        isCancelRequested = true
    }

    var completed: Int { items.filter { statuses[$0.id]?.isFinished == true }.count }

    var fraction: Double { items.isEmpty ? 1 : Double(completed) / Double(items.count) }

    /// Every row the window lists: this run's images and, for a retry, the
    /// earlier results it left alone.
    var results: [BatchResult] {
        let current = items.map { BatchResult(item: $0, status: statuses[$0.id] ?? .pending) }
        guard !carried.isEmpty else { return current }
        let byID = Dictionary(uniqueKeysWithValues: current.map { ($0.item.id, $0) })
        return carried.map { byID[$0.item.id] ?? $0 }
    }

    /// Ends the run. An image the engine never reached is Cancelled.
    func finish() -> BatchOutcome {
        BatchOutcome(outputFolder: outputFolder, results: results.map { result in
            result.status.isFinished ? result : BatchResult(item: result.item, status: .cancelled)
        })
    }
}

nonisolated struct BatchOutcome: Equatable, Sendable {
    let outputFolder: URL
    let results: [BatchResult]

    fileprivate init(outputFolder: URL, results: [BatchResult]) {
        self.outputFolder = outputFolder
        self.results = results
    }

    var retryItems: [BatchRetryItem] { BatchRetryItem.retryable(in: results) }

    var written: [URL] {
        results.compactMap { result in
            if case .written(let url) = result.status { url } else { nil }
        }
    }

    var failedCount: Int {
        results.filter { if case .failed = $0.status { true } else { false } }.count
    }

    var cancelledCount: Int { results.filter { $0.status == .cancelled }.count }

    /// Runs `items` again into the same folder. Nil when there is nothing to
    /// retry or an item belongs to another batch.
    func retry(_ items: [BatchRetryItem]) -> BatchRun? {
        let retryable = Set(retryItems.map(\.item.id))
        guard !items.isEmpty, items.allSatisfy({ retryable.contains($0.item.id) }) else { return nil }
        return BatchRun(items: items.map(\.item), outputFolder: outputFolder, carried: results)
    }

    /// A new draft with the same images, plus `sources` queued meanwhile.
    func editAgain(adding sources: [URL] = []) -> BatchDraft {
        BatchDraft(outputFolder: outputFolder, sources: results.map(\.item.source) + sources)
    }
}

nonisolated enum BatchSession: Sendable {
    case editing(BatchDraft)
    case running(BatchRun)
    case finished(BatchOutcome)

    /// The rows to list, in order.
    var results: [BatchResult] {
        switch self {
        case .editing(let draft): draft.items.map { BatchResult(item: $0, status: .pending) }
        case .running(let run): run.results
        case .finished(let outcome): outcome.results
        }
    }
}

/// Sources that arrive while a batch runs, held for the next draft.
nonisolated struct BatchSources: Equatable, Sendable {
    private(set) var queued: [URL] = []

    /// Queues each source once, skipping any in `listed` (the running batch's
    /// images), so the queue counts exactly what the next draft adds.
    mutating func queue(_ sources: [URL], excluding listed: [URL] = []) {
        var seen = Set((queued + listed).map(Self.key))
        queued += sources.filter { seen.insert(Self.key($0)).inserted }
    }

    mutating func take() -> [URL] {
        defer { queued = [] }
        return queued
    }

    /// Two URLs naming the same file, such as `a/../b.png` and `b.png`, are one source.
    static func key(_ url: URL) -> String {
        url.standardizedFileURL.path
    }
}

/// Steps through the before-and-after previews one image at a time. It stops
/// at either end rather than wrapping, and never advances on its own.
nonisolated struct BatchSlideshow: Equatable, Sendable {
    let itemIDs: [BatchItemID]
    private(set) var index: Int

    init?(itemIDs: [BatchItemID], startingAt id: BatchItemID? = nil) {
        guard !itemIDs.isEmpty else { return nil }
        self.itemIDs = itemIDs
        index = id.flatMap { itemIDs.firstIndex(of: $0) } ?? 0
    }

    var current: BatchItemID { itemIDs[index] }
    var canGoBack: Bool { index > 0 }
    var canGoForward: Bool { index < itemIDs.count - 1 }

    mutating func next() {
        if canGoForward { index += 1 }
    }

    mutating func previous() {
        if canGoBack { index -= 1 }
    }
}
