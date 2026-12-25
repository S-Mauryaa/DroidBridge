import Foundation
import Combine

@MainActor
public final class TransferManager: ObservableObject {
    @Published public private(set) var jobs: [TransferJob] = []
    @Published public private(set) var isTransferring: Bool = false

    public var onJobCompleted: ((TransferJob) -> Void)?

    private let executor: TransferExecutor
    private var tokens: [UUID: CancellationToken] = [:]
    private var workerTask: Task<Void, Never>?
    private var speedTrackers: [UUID: SpeedTracker] = [:]

    public init(executor: TransferExecutor = ADBProcessRunner()) {
        self.executor = executor
    }

    public var activeJobs: [TransferJob] {
        jobs.filter { !$0.status.isTerminal }
    }

    public var currentSpeedBytesPerSecond: Double {
        jobs
            .filter { $0.status == .active }
            .reduce(0.0) { $0 + $1.bytesPerSecond }
    }

    public var totalFractionCompleted: Double {
        let pending = jobs.filter { !$0.status.isTerminal }
        guard !pending.isEmpty else { return 1.0 }
        let totalBytes = pending.reduce(UInt64(0)) { $0 &+ max($1.totalBytes, 1) }
        guard totalBytes > 0 else { return 0 }
        let doneBytes = pending.reduce(0.0) { acc, job in
            acc + Double(max(job.totalBytes, 1)) * job.fractionCompleted
        }
        return min(1.0, max(0.0, doneBytes / Double(totalBytes)))
    }

    @discardableResult
    public func enqueue(_ job: TransferJob) -> UUID {
        jobs.insert(job, at: 0)
        startQueueIfNeeded()
        return job.id
    }

    public func enqueueBatch(_ newJobs: [TransferJob]) {
        guard !newJobs.isEmpty else { return }
        for job in newJobs.reversed() {
            jobs.insert(job, at: 0)
        }
        startQueueIfNeeded()
    }

    public func cancel(jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        if jobs[idx].status == .queued {
            jobs[idx].status = .cancelled
            jobs[idx].bytesPerSecond = 0
            jobs[idx].completedAt = Date()
            updateTransferringFlag()
            return
        }
        if let token = tokens[jobID] {
            token.cancel()
        }
    }

    public func cancelAll() {
        for idx in jobs.indices where !jobs[idx].status.isTerminal {
            if jobs[idx].status == .queued {
                jobs[idx].status = .cancelled
                jobs[idx].bytesPerSecond = 0
                jobs[idx].completedAt = Date()
            } else if let token = tokens[jobs[idx].id] {
                token.cancel()
            }
        }
        updateTransferringFlag()
    }

    public func retry(jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[idx].status.isTerminal else { return }
        jobs[idx].status = .queued
        jobs[idx].transferredBytes = 0
        jobs[idx].fractionCompleted = 0
        jobs[idx].bytesPerSecond = 0
        jobs[idx].peakBytesPerSecond = 0
        jobs[idx].startedAt = nil
        jobs[idx].completedAt = nil
        jobs[idx].currentSubFile = nil
        startQueueIfNeeded()
    }

    public func removeJob(id: UUID) {
        cancel(jobID: id)
        jobs.removeAll { $0.id == id }
        tokens.removeValue(forKey: id)
        speedTrackers.removeValue(forKey: id)
        updateTransferringFlag()
    }

    public func clearFinished() {
        jobs.removeAll { $0.status.isTerminal }
    }

    private func startQueueIfNeeded() {
        updateTransferringFlag()
        guard workerTask == nil else { return }

        workerTask = Task { [weak self] in
            guard let self else { return }
            while let nextID = self.nextQueuedJobID() {
                await self.runJob(id: nextID)
            }
            self.workerTask = nil
            self.updateTransferringFlag()
        }
    }

    private func nextQueuedJobID() -> UUID? {
        // FIFO order among queued items (newest inserted at index 0, so take last queued).
        jobs.last(where: { $0.status == .queued })?.id
    }

    private func runJob(id: UUID) async {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        let jobSnapshot = jobs[idx]
        let token = CancellationToken()
        tokens[id] = token
        speedTrackers[id] = SpeedTracker()

        jobs[idx].status = .active
        jobs[idx].startedAt = Date()
        updateTransferringFlag()

        do {
            let result = try await executor.execute(job: jobSnapshot, cancellation: token) { [weak self] progress in
                Task { @MainActor [weak self] in
                    self?.applyProgress(progress, for: id)
                }
            }
            if let doneIdx = jobs.firstIndex(where: { $0.id == id }) {
                jobs[doneIdx].status = .completed
                jobs[doneIdx].transferredBytes = max(jobs[doneIdx].totalBytes, result.bytesTransferred)
                jobs[doneIdx].totalBytes = max(jobs[doneIdx].totalBytes, result.bytesTransferred)
                jobs[doneIdx].fractionCompleted = 1.0
                jobs[doneIdx].bytesPerSecond = 0
                jobs[doneIdx].averageBytesPerSecond = result.averageBytesPerSecond
                jobs[doneIdx].peakBytesPerSecond = max(jobs[doneIdx].peakBytesPerSecond, result.averageBytesPerSecond)
                jobs[doneIdx].completedAt = Date()
                jobs[doneIdx].currentSubFile = nil
                onJobCompleted?(jobs[doneIdx])
            }
        } catch ADBError.cancelled {
            if let failIdx = jobs.firstIndex(where: { $0.id == id }) {
                jobs[failIdx].status = .cancelled
                jobs[failIdx].bytesPerSecond = 0
                jobs[failIdx].completedAt = Date()
            }
        } catch {
            if let failIdx = jobs.firstIndex(where: { $0.id == id }) {
                jobs[failIdx].status = .failed(error.localizedDescription)
                jobs[failIdx].bytesPerSecond = 0
                jobs[failIdx].completedAt = Date()
            }
        }

        tokens.removeValue(forKey: id)
        speedTrackers.removeValue(forKey: id)
        updateTransferringFlag()
    }

    private func applyProgress(_ progress: TransferExecutionProgress, for id: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }),
              jobs[idx].status == .active else { return }

        jobs[idx].transferredBytes = progress.bytesTransferred
        jobs[idx].totalBytes = max(jobs[idx].totalBytes, progress.totalBytes)
        jobs[idx].fractionCompleted = progress.fraction
        if let file = progress.currentFile, !file.isEmpty {
            jobs[idx].currentSubFile = file
        }

        if var tracker = speedTrackers[id] {
            let speed = tracker.record(bytes: progress.bytesTransferred)
            speedTrackers[id] = tracker
            jobs[idx].bytesPerSecond = speed
            if speed > jobs[idx].peakBytesPerSecond {
                jobs[idx].peakBytesPerSecond = speed
            }
        }
    }

    private func updateTransferringFlag() {
        isTransferring = jobs.contains { !$0.status.isTerminal }
    }
}

/// Exponential moving average speed tracker for smooth, jitter-free MB/s & ETA readouts.
public struct SpeedTracker: Sendable {
    private var lastBytes: UInt64 = 0
    private var lastTimestamp: Date?
    private var smoothedSpeed: Double = 0

    public init() {}

    public mutating func record(bytes: UInt64, at now: Date = Date()) -> Double {
        guard let previous = lastTimestamp else {
            lastBytes = bytes
            lastTimestamp = now
            return 0
        }
        let dt = now.timeIntervalSince(previous)
        guard dt >= 0.08 else {
            return smoothedSpeed
        }
        let delta = bytes >= lastBytes ? Double(bytes - lastBytes) : 0
        let instant = delta / dt
        if smoothedSpeed == 0 {
            smoothedSpeed = instant
        } else {
            smoothedSpeed = smoothedSpeed * 0.65 + instant * 0.35
        }
        lastBytes = bytes
        lastTimestamp = now
        return smoothedSpeed
    }
}
