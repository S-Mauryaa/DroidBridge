import Foundation

public struct ADBProgressUpdate: Equatable, Sendable {
    public let percentage: Double?       // 0.0 ... 1.0
    public let currentFile: String?
    public let bytesTransferred: UInt64?
    public let totalBytes: UInt64?
    public let isSummary: Bool
    public let summaryRateMBps: Double?
    public let summaryBytes: UInt64?
    public let summarySeconds: Double?

    public init(
        percentage: Double? = nil,
        currentFile: String? = nil,
        bytesTransferred: UInt64? = nil,
        totalBytes: UInt64? = nil,
        isSummary: Bool = false,
        summaryRateMBps: Double? = nil,
        summaryBytes: UInt64? = nil,
        summarySeconds: Double? = nil
    ) {
        self.percentage = percentage
        self.currentFile = currentFile
        self.bytesTransferred = bytesTransferred
        self.totalBytes = totalBytes
        self.isSummary = isSummary
        self.summaryRateMBps = summaryRateMBps
        self.summaryBytes = summaryBytes
        self.summarySeconds = summarySeconds
    }
}

public enum ADBProgressParser {
    // Examples emitted by `adb push` / `adb pull`:
    //   [  0%] /sdcard/Download/video.mp4
    //   [ 42%] /sdcard/Download/video.mp4: 42%
    //   [ 42%] /sdcard/Download/video.mp4: 524288/1248304
    //   /Users/me/video.mp4: 1 file pushed, 0 skipped. 245.3 MB/s (5242880000 bytes in 20.382s)
    //   /sdcard/Movies/: 12 files pulled, 0 skipped. 312.8 MB/s (12345678900 bytes in 37.651s)
    //   [100%] /sdcard/Download/movie.mkv

    private static let percentRegex = try! NSRegularExpression(
        pattern: #"^\[\s*(\d{1,3})%\]\s*(.*)$"#
    )
    private static let byteRatioRegex = try! NSRegularExpression(
        pattern: #"^(.*?):\s*(\d+)\s*/\s*(\d+)\s*$"#
    )
    private static let summaryRegex = try! NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*([KMG]?B/s)\s*\((\d+)\s*bytes?\s*in\s*(\d+(?:\.\d+)?)s\)"#
    )

    /// Splits raw PTY output chunks containing `\r` and `\n` into clean lines.
    public static func splitLines(buffer: inout String, newChunk: String) -> [String] {
        buffer.append(newChunk)
        var lines: [String] = []
        var current = ""
        for ch in buffer {
            if ch == "\r" || ch == "\n" {
                let trimmed = current.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty {
                    lines.append(trimmed)
                }
                current.removeAll(keepingCapacity: true)
            } else {
                current.append(ch)
            }
        }
        buffer = current
        return lines
    }

    public static func parse(line: String) -> ADBProgressUpdate? {
        let cleaned = stripANSI(line).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        let nsRange = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)

        if let match = percentRegex.firstMatch(in: cleaned, range: nsRange),
           let pctRange = Range(match.range(at: 1), in: cleaned),
           let restRange = Range(match.range(at: 2), in: cleaned),
           let pctInt = Int(cleaned[pctRange]) {
            let pct = min(1.0, max(0.0, Double(pctInt) / 100.0))
            let rest = String(cleaned[restRange]).trimmingCharacters(in: .whitespaces)

            let restNS = NSRange(rest.startIndex..<rest.endIndex, in: rest)
            if let ratioMatch = byteRatioRegex.firstMatch(in: rest, range: restNS),
               let fileRange = Range(ratioMatch.range(at: 1), in: rest),
               let curRange = Range(ratioMatch.range(at: 2), in: rest),
               let totRange = Range(ratioMatch.range(at: 3), in: rest),
               let cur = UInt64(rest[curRange]),
               let tot = UInt64(rest[totRange]) {
                let fileName = POSIXPath.lastComponent(of: String(rest[fileRange]))
                return ADBProgressUpdate(
                    percentage: tot > 0 ? min(1.0, Double(cur) / Double(tot)) : pct,
                    currentFile: fileName.isEmpty ? nil : fileName,
                    bytesTransferred: cur,
                    totalBytes: tot
                )
            }

            // Strip trailing ": 42%" if present
            let strippedFile = rest.replacingOccurrences(
                of: #":\s*\d{1,3}%$"#,
                with: "",
                options: .regularExpression
            ).trimmingCharacters(in: .whitespaces)
            let fileName = strippedFile.isEmpty ? nil : POSIXPath.lastComponent(of: strippedFile)
            return ADBProgressUpdate(percentage: pct, currentFile: fileName)
        }

        if let match = summaryRegex.firstMatch(in: cleaned, range: nsRange),
           let rateRange = Range(match.range(at: 1), in: cleaned),
           let unitRange = Range(match.range(at: 2), in: cleaned),
           let bytesRange = Range(match.range(at: 3), in: cleaned),
           let secsRange = Range(match.range(at: 4), in: cleaned),
           let rawRate = Double(cleaned[rateRange]),
           let totalBytes = UInt64(cleaned[bytesRange]),
           let secs = Double(cleaned[secsRange]) {
            let unit = String(cleaned[unitRange])
            let mbPerSec: Double
            switch unit {
            case "GB/s": mbPerSec = rawRate * 1000.0
            case "KB/s": mbPerSec = rawRate / 1000.0
            case "B/s": mbPerSec = rawRate / 1_000_000.0
            default: mbPerSec = rawRate
            }
            return ADBProgressUpdate(
                percentage: 1.0,
                bytesTransferred: totalBytes,
                totalBytes: totalBytes,
                isSummary: true,
                summaryRateMBps: mbPerSec,
                summaryBytes: totalBytes,
                summarySeconds: secs
            )
        }

        return nil
    }

    public static func stripANSI(_ input: String) -> String {
        input.replacingOccurrences(
            of: "\u{001B}\\[[0-9;]*[A-Za-z]",
            with: "",
            options: .regularExpression
        )
    }
}
