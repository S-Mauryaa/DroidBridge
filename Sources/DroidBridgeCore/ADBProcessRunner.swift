import Foundation
import Darwin

public final class CancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var _isCancelled = false
    private var handlers: [@Sendable () -> Void] = []

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isCancelled
    }

    public func onCancel(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        let alreadyCancelled = _isCancelled
        if !alreadyCancelled {
            handlers.append(handler)
        }
        lock.unlock()
        if alreadyCancelled {
            handler()
        }
    }

    public func cancel() {
        lock.lock()
        if _isCancelled {
            lock.unlock()
            return
        }
        _isCancelled = true
        let toRun = handlers
        handlers.removeAll()
        lock.unlock()
        for handler in toRun {
            handler()
        }
    }
}

public struct TransferExecutionProgress: Sendable {
    public let bytesTransferred: UInt64
    public let totalBytes: UInt64
    public let fraction: Double
    public let currentFile: String?

    public init(bytesTransferred: UInt64, totalBytes: UInt64, fraction: Double, currentFile: String? = nil) {
        self.bytesTransferred = bytesTransferred
        self.totalBytes = totalBytes
        self.fraction = fraction
        self.currentFile = currentFile
    }
}

public protocol TransferExecutor: Sendable {
    func execute(
        job: TransferJob,
        cancellation: CancellationToken,
        onProgress: @escaping @Sendable (TransferExecutionProgress) -> Void
    ) async throws -> TransferExecutionResult
}

public struct TransferExecutionResult: Sendable {
    public let bytesTransferred: UInt64
    public let averageBytesPerSecond: Double

    public init(bytesTransferred: UInt64, averageBytesPerSecond: Double) {
        self.bytesTransferred = bytesTransferred
        self.averageBytesPerSecond = averageBytesPerSecond
    }
}

/// High-speed ADB transfer executor using Google's native `adb push` / `adb pull`
/// (with `delayed_ack`, `sendrecv_v2`, 64-bit file sizes, and optional `-Z` raw / `-z lz4`).
/// Runs inside a POSIX PTY so live percentage & byte-accurate progress streams out in real time.
public final class ADBProcessRunner: TransferExecutor, @unchecked Sendable {
    public let adbPath: String?
    public let serverPort: UInt16

    public init(adbPath: String? = ADBLocator.findADBBinary(), serverPort: UInt16 = ADBLocator.serverPort()) {
        self.adbPath = adbPath
        self.serverPort = serverPort
    }

    public func startServer() throws {
        guard let adbPath else { throw ADBError.binaryNotFound }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: adbPath)
        process.arguments = ["start-server"]
        var env = ProcessInfo.processInfo.environment
        if serverPort != 5037 {
            env["ANDROID_ADB_SERVER_PORT"] = String(serverPort)
        }
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let errData = pipe.fileHandleForReading.readDataToEndOfFile()
            throw ADBError.commandFailed(String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    public func execute(
        job: TransferJob,
        cancellation: CancellationToken,
        onProgress: @escaping @Sendable (TransferExecutionProgress) -> Void
    ) async throws -> TransferExecutionResult {
        guard let adbPath else { throw ADBError.binaryNotFound }
        if cancellation.isCancelled { throw ADBError.cancelled }

        let args = buildArguments(for: job)
        let startedAt = Date()
        let totalExpected = job.totalBytes

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try self.runWithPTY(
                        executable: adbPath,
                        arguments: args,
                        expectedTotalBytes: totalExpected,
                        destinationPath: job.direction == .toMac ? job.destinationPath : nil,
                        isDirectory: job.isDirectory,
                        startedAt: startedAt,
                        cancellation: cancellation,
                        onProgress: onProgress
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func buildArguments(for job: TransferJob) -> [String] {
        var args: [String] = ["-s", job.serial]
        let compressionFlags = job.speedMode.adbCompressionFlags(forPath: job.sourcePath, isDirectory: job.isDirectory)

        switch job.direction {
        case .toAndroid:
            args.append("push")
            if job.syncOnlyChanged {
                args.append("--sync")
            }
            args.append(contentsOf: compressionFlags)
            args.append(job.sourcePath)
            args.append(job.destinationPath)
        case .toMac:
            args.append("pull")
            if job.preserveTimestamps {
                args.append("-a")
            }
            args.append(contentsOf: compressionFlags)
            args.append(job.sourcePath)
            args.append(job.destinationPath)
        }
        return args
    }

    private func runWithPTY(
        executable: String,
        arguments: [String],
        expectedTotalBytes: UInt64,
        destinationPath: String?,
        isDirectory: Bool,
        startedAt: Date,
        cancellation: CancellationToken,
        onProgress: @escaping @Sendable (TransferExecutionProgress) -> Void
    ) throws -> TransferExecutionResult {
        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        var winSize = winsize(ws_row: 40, ws_col: 200, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&masterFD, &slaveFD, nil, nil, &winSize) == 0 else {
            throw ADBError.commandFailed("Failed to allocate PTY for transfer progress.")
        }

        let masterHandle = FileHandle(fileDescriptor: masterFD, closeOnDealloc: true)
        let slaveHandle = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        if serverPort != 5037 {
            env["ANDROID_ADB_SERVER_PORT"] = String(serverPort)
        }
        env["TERM"] = "xterm-256color"
        process.environment = env
        process.standardOutput = slaveHandle
        process.standardError = slaveHandle

        cancellation.onCancel {
            if process.isRunning {
                process.terminate()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0) {
                    if process.isRunning {
                        kill(process.processIdentifier, SIGKILL)
                    }
                }
            }
        }

        try process.run()
        // Close parent copy of slave fd so master receives EOF when child exits.
        try? slaveHandle.close()

        var lineBuffer = ""
        var rawLog: [String] = []
        var latestBytes: UInt64 = 0
        var latestTotal: UInt64 = expectedTotalBytes
        var summaryRateBytesPerSec: Double?
        var summaryTotalBytes: UInt64?
        var lastEmitTime = Date.distantPast

        // Optional local file size polling when pulling a single file (fallback if adb prints only % integers).
        let shouldPollLocalFile = (destinationPath != nil && !isDirectory)

        var readBuf = [UInt8](repeating: 0, count: 4096)
        while true {
            var pfd = pollfd(fd: masterFD, events: Int16(POLLIN | POLLHUP), revents: 0)
            let pollRes = Darwin.poll(&pfd, 1, 150)

            if pollRes > 0 && (pfd.revents & Int16(POLLIN)) != 0 {
                let n = Darwin.read(masterFD, &readBuf, readBuf.count)
                if n > 0 {
                    let chunk = String(decoding: readBuf[..<n], as: UTF8.self)
                    let lines = ADBProgressParser.splitLines(buffer: &lineBuffer, newChunk: chunk)
                    for line in lines {
                        if let parsed = ADBProgressParser.parse(line: line) {
                            if parsed.isSummary {
                                if let sb = parsed.summaryBytes {
                                    summaryTotalBytes = sb
                                    latestBytes = sb
                                    latestTotal = max(latestTotal, sb)
                                }
                                if let mbps = parsed.summaryRateMBps {
                                    summaryRateBytesPerSec = mbps * 1_000_000.0
                                }
                            } else {
                                if let bt = parsed.bytesTransferred {
                                    latestBytes = bt
                                } else if let pct = parsed.percentage, latestTotal > 0 {
                                    latestBytes = UInt64(Double(latestTotal) * pct)
                                }
                                if let tot = parsed.totalBytes, tot > latestTotal {
                                    latestTotal = tot
                                }
                                let now = Date()
                                if now.timeIntervalSince(lastEmitTime) >= 0.05 {
                                    lastEmitTime = now
                                    let frac = parsed.percentage ?? (latestTotal > 0 ? min(1.0, Double(latestBytes) / Double(latestTotal)) : 0)
                                    onProgress(TransferExecutionProgress(
                                        bytesTransferred: latestBytes,
                                        totalBytes: max(latestTotal, latestBytes),
                                        fraction: frac,
                                        currentFile: parsed.currentFile
                                    ))
                                }
                            }
                        } else {
                            let clean = ADBProgressParser.stripANSI(line).trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty {
                                rawLog.append(clean)
                                if rawLog.count > 20 { rawLog.removeFirst() }
                            }
                        }
                    }
                } else if n <= 0 && errno != EINTR && errno != EAGAIN {
                    break
                }
            } else if pollRes > 0 && (pfd.revents & Int16(POLLHUP | POLLERR)) != 0 {
                break
            } else if pollRes == 0 {
                // Poll timeout: update progress from local destination file size if pulling a huge single file
                if shouldPollLocalFile, let dest = destinationPath,
                   let attrs = try? FileManager.default.attributesOfItem(atPath: dest),
                   let localSize = attrs[.size] as? UInt64, localSize > latestBytes {
                    latestBytes = localSize
                    let frac = latestTotal > 0 ? min(0.999, Double(latestBytes) / Double(latestTotal)) : 0
                    onProgress(TransferExecutionProgress(
                        bytesTransferred: latestBytes,
                        totalBytes: max(latestTotal, latestBytes),
                        fraction: frac,
                        currentFile: POSIXPath.lastComponent(of: dest)
                    ))
                }
                if !process.isRunning {
                    break
                }
            }
            if cancellation.isCancelled && !process.isRunning {
                break
            }
        }

        // Flush remaining buffer line
        if !lineBuffer.isEmpty {
            let trimmed = lineBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = ADBProgressParser.parse(line: trimmed), parsed.isSummary {
                if let sb = parsed.summaryBytes { summaryTotalBytes = sb; latestBytes = sb }
                if let mbps = parsed.summaryRateMBps { summaryRateBytesPerSec = mbps * 1_000_000.0 }
            }
        }

        try? masterHandle.close()
        process.waitUntilExit()

        if cancellation.isCancelled {
            throw ADBError.cancelled
        }

        if process.terminationStatus != 0 {
            let detail = rawLog.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            throw ADBError.commandFailed(detail.isEmpty ? "ADB transfer exited with code \(process.terminationStatus)." : detail)
        }

        let elapsed = max(0.001, Date().timeIntervalSince(startedAt))
        let finalBytes = summaryTotalBytes ?? max(latestBytes, expectedTotalBytes)
        let avgRate = summaryRateBytesPerSec ?? (Double(finalBytes) / elapsed)
        return TransferExecutionResult(bytesTransferred: finalBytes, averageBytesPerSecond: avgRate)
    }
}
