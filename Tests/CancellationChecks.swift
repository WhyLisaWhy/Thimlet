import Foundation

private struct CheckFailed: Error {}

@main struct CancellationChecks {
    static func main() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("PersonalBoost-cancel-\(UUID()).bin")
        try Data(repeating: 0xA5, count: 8 * 1024 * 1024).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        var checkpoints = 0
        do {
            _ = try FileOperations.identicalGroups(in: [file, file]) {
                checkpoints += 1
                if checkpoints == 4 { throw CancellationError() }
            }
            fputs("FAIL: streaming comparison ignored cancellation (\(checkpoints) checkpoints)\n", stderr)
            exit(1)
        } catch is CancellationError {}
        guard checkpoints == 4 else { throw CheckFailed() }
        print("PASS: cancellation interrupts a real large file before full hashing")

        checkpoints = 0
        do {
            _ = try FileOperations.identicalGroups(in: [file, file]) {
                checkpoints += 1
                // Each 8 MB hash has 32 chunks plus an EOF check. The 71st
                // checkpoint is in byte equality, after both hashes finished.
                if checkpoints == 71 { throw CancellationError() }
            }
            throw CheckFailed()
        } catch is CancellationError {}
        guard checkpoints == 71 else { throw CheckFailed() }
        print("PASS: cancellation interrupts byte equality after hashing")

        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let parent = Task {
            try await ComparisonWorker.run {
                var reads = 0
                return try FileOperations.identicalGroups(in: [file, file]) {
                    reads += 1
                    if reads == 4 {
                        started.signal()
                        guard release.wait(timeout: .now() + 5) == .success else { throw CheckFailed() }
                    }
                    try Task.checkCancellation()
                }
            }
        }
        let didStart = await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: started.wait(timeout: .now() + 5) == .success) }
        }
        guard didStart else { throw CheckFailed() }
        parent.cancel()
        release.signal()
        do {
            _ = try await parent.value
            fputs("FAIL: parent cancellation left detached worker running\n", stderr)
            exit(1)
        } catch is CancellationError {}
        print("PASS: parent cancellation reaches real detached worker")
    }
}
