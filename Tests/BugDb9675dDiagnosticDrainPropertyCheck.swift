import Foundation

/// SplitMix64 with a fixed seed so every run checks the same cases.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Property for db9675d (stderr was read only after exit, so a child writing more
/// than a pipe buffer deadlocked): for any diagnostic size, run() terminates and
/// returns the exit status with the complete diagnostic text.
@main
enum BugDb9675dDiagnosticDrainPropertyCheck {
    static func main() async throws {
        let watchdog = Thread {
            Thread.sleep(forTimeInterval: 60)
            print("db9675d: run() did not return within 60 s; the diagnostic pipe deadlocked")
            exit(1)
        }
        watchdog.start()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BugDb9675d-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var generator = SeededGenerator(seed: 0xDB96_75D0)
        var sizes = [0, 1, 65_535, 65_536, 200_000]
        sizes += (0..<5).map { _ in Int.random(in: 0...400_000, using: &generator) }
        for (index, size) in sizes.enumerated() {
            let status = Int32.random(in: 1...9, using: &generator)
            let script = directory.appendingPathComponent("fake-\(index).sh")
            try "#!/bin/sh\nif [ \(size) -gt 0 ]; then head -c \(size) /dev/zero | tr '\\0' 'x' >&2; fi\nexit \(status)\n".write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            let output = directory.appendingPathComponent("out-\(index).png").path
            let outcome = try await ScreencaptureRunner.run([output], output: output, executable: script)
            guard case let .exited(exitStatus, diagnostic) = outcome else { preconditionFailure("no PNG was written, got \(outcome)") }
            precondition(exitStatus == status, "exit status \(exitStatus) != \(status)")
            precondition(diagnostic.utf8.count == size && diagnostic.allSatisfy { $0 == "x" },
                         "db9675d: diagnostic of \(size) bytes came back as \(diagnostic.utf8.count)")
        }
        print("diagnostic drain: \(sizes.count) child processes up to \(sizes.max()!) bytes of stderr")
    }
}
