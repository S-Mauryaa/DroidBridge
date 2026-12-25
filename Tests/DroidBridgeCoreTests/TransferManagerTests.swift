import Foundation
import Testing
@testable import DroidBridgeCore

private final class StubTransferExecutor: TransferExecutor, @unchecked Sendable {
    var shouldFail = false
    var simulatedDelayMs: UInt64 = 10

    func execute(
        job: TransferJob,
        cancellation: CancellationToken,
        onProgress: @escaping @Sendable (TransferExecutionProgress) -> Void
    ) async throws -> TransferExecutionResult {
        for step in 1...4 {
            if cancellation.isCancelled {
                throw ADBError.cancelled
            }
            try await Task.sleep(nanoseconds: simulatedDelayMs * 1_000_000)
            let frac = Double(step) / 4.0
            let bytes = UInt64(Double(job.totalBytes) * frac)
            onProgress(TransferExecutionProgress(bytesTransferred: bytes, totalBytes: job.totalBytes, fraction: frac))
        }
        if shouldFail {
            throw ADBError.commandFailed("Simulated cable disconnect")
        }
        return TransferExecutionResult(bytesTransferred: job.totalBytes, averageBytesPerSecond: 312_000_000)
    }
}

@Suite("Transfer Manager & Runner")
struct TransferManagerTests {
    @Test func adbProcessRunnerBuildsOptimalArguments() {
        let runner = ADBProcessRunner(adbPath: "/opt/homebrew/bin/adb")

        let rawPush = TransferJob(
            serial: "SER1",
            direction: .toAndroid,
            itemName: "video.mp4",
            sourcePath: "/Users/me/video.mp4",
            destinationDirectory: "/sdcard/Movies",
            destinationPath: "/sdcard/Movies/video.mp4",
            isDirectory: false,
            totalBytes: 10_000_000_000,
            speedMode: .rawMaxSpeed,
            syncOnlyChanged: true
        )
        #expect(
            runner.buildArguments(for: rawPush) ==
            ["-s", "SER1", "push", "--sync", "-Z", "/Users/me/video.mp4", "/sdcard/Movies/video.mp4"]
        )

        let autoTextPull = TransferJob(
            serial: "SER1",
            direction: .toMac,
            itemName: "notes.txt",
            sourcePath: "/sdcard/Documents/notes.txt",
            destinationDirectory: "/Users/me/Downloads",
            destinationPath: "/Users/me/Downloads/notes.txt",
            isDirectory: false,
            totalBytes: 500_000,
            speedMode: .autoSmart,
            preserveTimestamps: true
        )
        #expect(
            runner.buildArguments(for: autoTextPull) ==
            ["-s", "SER1", "pull", "-a", "-z", "lz4", "/sdcard/Documents/notes.txt", "/Users/me/Downloads/notes.txt"]
        )

        let autoVideoPull = TransferJob(
            serial: "SER1",
            direction: .toMac,
            itemName: "clip.mkv",
            sourcePath: "/sdcard/Movies/clip.mkv",
            destinationDirectory: "/Users/me/Downloads",
            destinationPath: "/Users/me/Downloads/clip.mkv",
            isDirectory: false,
            totalBytes: 8_000_000_000,
            speedMode: .autoSmart,
            preserveTimestamps: true
        )
        #expect(
            runner.buildArguments(for: autoVideoPull) ==
            ["-s", "SER1", "pull", "-a", "-Z", "/sdcard/Movies/clip.mkv", "/Users/me/Downloads/clip.mkv"]
        )
    }

    @MainActor
    @Test func queueCompletesJobAndRecordsAverageSpeed() async throws {
        let executor = StubTransferExecutor()
        let manager = TransferManager(executor: executor)

        let job = TransferJob(
            serial: "SER1",
            direction: .toAndroid,
            itemName: "huge.mkv",
            sourcePath: "/tmp/huge.mkv",
            destinationDirectory: "/sdcard/Movies",
            destinationPath: "/sdcard/Movies/huge.mkv",
            isDirectory: false,
            totalBytes: 20_000_000_000
        )
        let id = manager.enqueue(job)

        for _ in 0..<50 {
            if manager.jobs.first(where: { $0.id == id })?.status == .completed { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        let done = try #require(manager.jobs.first { $0.id == id })
        #expect(done.status == .completed)
        #expect(done.fractionCompleted == 1.0)
        #expect(done.transferredBytes == 20_000_000_000)
        #expect(done.averageBytesPerSecond == 312_000_000)
    }

    @MainActor
    @Test func cancelAndRetry() async throws {
        let executor = StubTransferExecutor()
        executor.simulatedDelayMs = 80
        let manager = TransferManager(executor: executor)

        let job = TransferJob(
            serial: "SER1",
            direction: .toMac,
            itemName: "backup.tar",
            sourcePath: "/sdcard/backup.tar",
            destinationDirectory: "/tmp",
            destinationPath: "/tmp/backup.tar",
            isDirectory: false,
            totalBytes: 1_000_000_000
        )
        let id = manager.enqueue(job)
        try await Task.sleep(nanoseconds: 30_000_000)
        manager.cancel(jobID: id)
        try await Task.sleep(nanoseconds: 250_000_000)

        #expect(manager.jobs.first { $0.id == id }?.status == .cancelled)

        executor.simulatedDelayMs = 5
        manager.retry(jobID: id)
        for _ in 0..<50 {
            if manager.jobs.first(where: { $0.id == id })?.status == .completed { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        #expect(manager.jobs.first { $0.id == id }?.status == .completed)
    }

    @Test func speedTrackerSmoothsValues() {
        var tracker = SpeedTracker()
        let t0 = Date(timeIntervalSince1970: 1000)
        #expect(tracker.record(bytes: 0, at: t0) == 0)
        let s1 = tracker.record(bytes: 100_000_000, at: t0.addingTimeInterval(0.5))
        #expect(abs(s1 - 200_000_000) < 1.0)
        let s2 = tracker.record(bytes: 250_000_000, at: t0.addingTimeInterval(1.0))
        // EMA: 0.65 * 200M + 0.35 * 300M = 235M
        #expect(abs(s2 - 235_000_000) < 1.0)
    }
}
