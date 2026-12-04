import AVFoundation
import CoreGraphics

/// Bounded waits for `ExportIntegration.makeMovie`. A stalled encoder, seen with a
/// locked console session (issue #26), fails the run instead of hanging it.
@MainActor
enum MovieWriting {
    /// Waits for the input to accept another frame, at most 30 s.
    static func waitUntilReady(_ input: AVAssetWriterInput, frame: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        while !input.isReadyForMoreMediaData {
            try check(deadline, "waiting to append frame \(frame)", seconds: 30)
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Finishes the movie. Polls a flag instead of awaiting `finishWriting()`, which
    /// can wait forever in CoreMedia; the caller reads `status` only afterwards.
    static func finish(_ writer: AVAssetWriter, duration: Double) async throws {
        let seconds = 30 + duration * 2
        let deadline = ContinuousClock.now + .seconds(seconds)
        let finished = CompletionFlag()
        writer.finishWriting { finished.set() }
        while !finished.isSet {
            try check(deadline, "AVAssetWriter.finishWriting", seconds: seconds)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Whether the console session is locked, the state behind the issue #26 hangs.
    nonisolated static func consoleSessionLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private static func check(_ deadline: ContinuousClock.Instant, _ step: String, seconds: Double) throws {
        guard ContinuousClock.now >= deadline else { return }
        let session = consoleSessionLocked() ? "locked" : "unlocked"
        throw IntegrationStall(
            "makeMovie: \(step) did not finish within \(Int(seconds)) s; console session \(session). "
                + "A locked or sleeping Mac stalls video encoding: unlock it and rerun make test.")
    }
}

/// A step that stopped making progress; `ExportIntegration.main` prints it and exits 1.
struct IntegrationStall: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Set from an AVFoundation callback queue, read from the main actor.
final class CompletionFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}
