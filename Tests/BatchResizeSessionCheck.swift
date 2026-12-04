import Foundation

/// The batch resize window's phases (#12): the draft adds, dedupes, and
/// removes images; a run records results in order and turns only the engine's
/// cancellation into Cancelled; finishing cancels what never ran; Retry takes
/// only failed and cancelled images and keeps the other results; queued
/// sources join the next draft once; the slideshow stops at both ends.
@main
enum BatchResizeSessionCheck {
    static let folder = URL(fileURLWithPath: "/tmp/BatchResizeSessionCheck/out", isDirectory: true)

    static func source(_ name: String) -> URL {
        URL(fileURLWithPath: "/tmp/BatchResizeSessionCheck/in").appendingPathComponent(name)
    }

    static func main() {
        checkDraft()
        checkRun()
        checkCancel()
        checkRetry()
        checkQueuedSources()
        checkSlideshow()
        print("batch session: draft dedupe/remove/start, ordered results, cancel mapping, retry only failed "
              + "and cancelled, queued sources, slideshow ends")
    }

    static func checkDraft() {
        var draft = BatchDraft(outputFolder: folder)
        precondition(!draft.canStart && draft.start() == nil, "an empty draft cannot start")
        let first = source("a.png"), second = source("b.png")
        let sameAsFirst = URL(fileURLWithPath: "/tmp/BatchResizeSessionCheck/in/../in/a.png")
        draft.add([first, second, sameAsFirst, second])
        precondition(draft.items.map(\.source) == [first, second], "each file is listed once, in order: \(draft.items)")
        precondition(draft.canStart)
        let firstID = draft.items[0].id
        draft.remove(firstID)
        precondition(draft.items.map(\.source) == [second], "remove drops only that image")
        draft.add([first])
        precondition(draft.items.map(\.source) == [second, first] && draft.items[1].id != firstID,
                     "an image added again is a new row")
        draft.remove(draft.items[0].id)
        draft.remove(draft.items[0].id)
        precondition(!draft.canStart && draft.start() == nil, "removing every image disables Start")

        // Start while running: the run copies the draft, so later edits never reach it.
        draft.add([first, second])
        guard let run = draft.start() else { preconditionFailure("a draft with images starts") }
        draft.remove(draft.items[0].id)
        draft.add([source("c.png")])
        precondition(run.items.map(\.source) == [first, second], "a running batch keeps its images")
        precondition(run.outputFolder == folder)
    }

    static func checkRun() {
        let sources = [source("one.png"), source("two.png"), source("three.png")]
        guard var run = BatchDraft(outputFolder: folder, sources: sources).start() else { preconditionFailure() }
        let ids = run.items.map(\.id)
        precondition(run.statuses[ids[0]] == .working && run.statuses[ids[1]] == .pending,
                     "the first image works first")
        precondition(run.completed == 0 && run.fraction == 0)

        let written = folder.appendingPathComponent("one-1280x800.png")
        run.record(.written(written), forItemAt: 0)
        precondition(run.statuses[ids[0]] == .written(written) && run.statuses[ids[1]] == .working,
                     "a result moves the next image to working")
        run.record(.failed("two.png is not an image."), forItemAt: 1)
        precondition(run.statuses[ids[1]] == .failed("two.png is not an image."), "a failure keeps its message")
        run.record(.written(folder.appendingPathComponent("again.png")), forItemAt: 0)
        precondition(run.statuses[ids[0]] == .written(written), "a finished image is never recorded twice")
        run.record(.written(written), forItemAt: 7)
        precondition(run.completed == 2 && abs(run.fraction - 2.0 / 3.0) < 0.0001, "progress counts finished images")
        precondition(run.statuses[ids[2]] == .working)
        run.record(.written(folder.appendingPathComponent("three-1280x800.png")), forItemAt: 2)
        precondition(run.fraction == 1)

        let outcome = run.finish()
        precondition(outcome.results.map(\.item.source) == sources, "results keep the list order")
        precondition(outcome.written.count == 2 && outcome.failedCount == 1 && outcome.cancelledCount == 0)
        precondition(outcome.retryItems.map(\.item.id) == [ids[1]], "only the failure can be retried")
        guard case .finished(let finished) = BatchSession.finished(outcome) else { preconditionFailure() }
        precondition(finished.results == BatchSession.finished(outcome).results)
    }

    static func checkCancel() {
        let sources = [source("one.png"), source("two.png"), source("three.png"), source("four.png")]
        guard var run = BatchDraft(outputFolder: folder, sources: sources).start() else { preconditionFailure() }
        let ids = run.items.map(\.id)
        run.record(.written(folder.appendingPathComponent("one.png")), forItemAt: 0)
        run.requestCancel()
        precondition(run.isCancelRequested)
        // The in-flight image fails for its own reason; that is still a failure.
        run.record(.failed("The disk is full."), forItemAt: 1)
        precondition(run.statuses[ids[1]] == .failed("The disk is full."),
                     "a real failure after Cancel stays a failure")
        precondition(run.statuses[ids[2]] == .pending, "nothing new starts after Cancel")
        run.record(.failed(BatchResizeEngine.cancelledMessage), forItemAt: 2)
        precondition(run.statuses[ids[2]] == .cancelled, "the engine's cancellation reads as Cancelled")
        precondition(BatchResizeEngine.Cancelled().localizedDescription == BatchResizeEngine.cancelledMessage,
                     "the engine reports a cancelled image with cancelledMessage")

        // Four never reported (the run ended early): finishing cancels it.
        let outcome = run.finish()
        precondition(outcome.results.map(\.status) == [
            .written(folder.appendingPathComponent("one.png")), .failed("The disk is full."), .cancelled, .cancelled
        ], "got \(outcome.results.map(\.status))")
        precondition(outcome.failedCount == 1 && outcome.cancelledCount == 2)
    }

    static func checkRetry() {
        let sources = [source("one.png"), source("two.png"), source("three.png")]
        guard var run = BatchDraft(outputFolder: folder, sources: sources).start() else { preconditionFailure() }
        let ids = run.items.map(\.id)
        let one = folder.appendingPathComponent("one.png")
        run.record(.written(one), forItemAt: 0)
        run.record(.failed("broken"), forItemAt: 1)
        run.requestCancel()
        run.record(.failed(BatchResizeEngine.cancelledMessage), forItemAt: 2)
        let outcome = run.finish()

        // Retry-non-failed: a written image is never offered.
        let retry = outcome.retryItems
        precondition(retry.map(\.item.id) == [ids[1], ids[2]], "failed and cancelled images retry, written ones never")
        precondition(outcome.retry([]) == nil, "nothing to retry starts nothing")

        // A proof from another batch is refused.
        guard var other = BatchDraft(outputFolder: folder, sources: [source("x.png")]).start() else {
            preconditionFailure()
        }
        other.record(.failed("x"), forItemAt: 0)
        let foreign = other.finish().retryItems
        precondition(outcome.retry(foreign) == nil && outcome.retry(retry + foreign) == nil,
                     "Retry only takes this batch's images")

        guard var again = outcome.retry([retry[0]]) else { preconditionFailure("a failed image retries") }
        precondition(again.items.map(\.id) == [ids[1]] && again.outputFolder == folder, "only the chosen image reruns")
        precondition(again.results.map(\.status) == [.written(one), .working, .cancelled],
                     "rows not retried keep their results while the retry runs")
        let two = folder.appendingPathComponent("two.png")
        again.record(.written(two), forItemAt: 0)
        let merged = again.finish()
        precondition(merged.results.map(\.item.id) == ids, "a retry keeps the list order")
        precondition(merged.results.map(\.status) == [.written(one), .written(two), .cancelled],
                     "got \(merged.results.map(\.status))")
        precondition(merged.retryItems.map(\.item.id) == [ids[2]], "the still-cancelled image can retry next")
    }

    static func checkQueuedSources() {
        var queue = BatchSources()
        let alpha = source("a.png"), beta = source("b.png"), gamma = source("c.png")
        queue.queue([alpha, beta])
        queue.queue([beta, URL(fileURLWithPath: "/tmp/BatchResizeSessionCheck/in/./a.png"), gamma])
        precondition(queue.queued == [alpha, beta, gamma], "queued sources are deduplicated: \(queue.queued)")
        var during = BatchSources()
        let delta = source("d.png")
        let listedAlpha = URL(fileURLWithPath: "/tmp/BatchResizeSessionCheck/in/./a.png")
        during.queue([alpha, delta, delta], excluding: [listedAlpha])
        precondition(during.queued == [delta], "sources already in the running batch are not queued: \(during.queued)")

        guard var run = BatchDraft(outputFolder: folder, sources: [alpha]).start() else { preconditionFailure() }
        run.record(.written(folder.appendingPathComponent("a.png")), forItemAt: 0)
        let draft = run.finish().editAgain(adding: queue.take())
        precondition(queue.queued.isEmpty, "taking the queue empties it")
        precondition(draft.items.map(\.source) == [alpha, beta, gamma], "the next draft holds every source once")
        precondition(draft.outputFolder == folder, "the next draft keeps the folder")
        precondition(BatchSession.editing(draft).results.allSatisfy { $0.status == .pending })
    }

    static func checkSlideshow() {
        precondition(BatchSlideshow(itemIDs: []) == nil, "no images, no slideshow")
        let draft = BatchDraft(outputFolder: folder, sources: [source("1.png"), source("2.png"), source("3.png")])
        let ids = draft.items.map(\.id)
        guard var show = BatchSlideshow(itemIDs: ids, startingAt: ids[1]) else { preconditionFailure() }
        precondition(show.current == ids[1] && show.canGoBack && show.canGoForward, "opens on the chosen image")
        show.next()
        precondition(show.current == ids[2] && !show.canGoForward)
        show.next()
        precondition(show.current == ids[2], "Next stops at the last image")
        show.previous()
        show.previous()
        show.previous()
        precondition(show.current == ids[0] && !show.canGoBack, "Previous stops at the first image")
        let missing = BatchDraft(outputFolder: folder, sources: [source("4.png")]).items[0].id
        precondition(BatchSlideshow(itemIDs: ids, startingAt: missing)?.current == ids[0],
                     "an unknown start opens on the first image")
    }
}
