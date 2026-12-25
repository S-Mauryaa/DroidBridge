import Foundation

public enum DroidFormatters {
    /// Formats an arbitrary 64-bit byte count (supporting TB/PB with zero 32-bit overflow).
    public static func byteSize(_ bytes: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        if bytes < 1000 {
            return "\(bytes) B"
        }
        var value = Double(bytes)
        var unitIndex = 0
        while value >= 1000.0 && unitIndex < units.count - 1 {
            value /= 1000.0
            unitIndex += 1
        }
        if value >= 100 {
            return String(format: "%.0f %@", value, units[unitIndex])
        } else if value >= 10 {
            return String(format: "%.1f %@", value, units[unitIndex])
        } else {
            return String(format: "%.2f %@", value, units[unitIndex])
        }
    }

    /// Formats transfer speed in decimal MB/s or GB/s.
    public static func speed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0 else { return "0 MB/s" }
        if bytesPerSecond < 1_000 {
            return String(format: "%.0f B/s", bytesPerSecond)
        } else if bytesPerSecond < 1_000_000 {
            return String(format: "%.1f KB/s", bytesPerSecond / 1_000.0)
        } else if bytesPerSecond < 1_000_000_000 {
            return String(format: "%.1f MB/s", bytesPerSecond / 1_000_000.0)
        } else {
            return String(format: "%.2f GB/s", bytesPerSecond / 1_000_000_000.0)
        }
    }

    /// Formats ETA duration cleanly (e.g., "12s", "3m 18s", "1h 04m").
    public static func eta(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "Calculating…" }
        if seconds < 1 { return "<1s" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%dh %02dm", h, m)
        } else if m > 0 {
            return String(format: "%dm %02ds", m, s)
        } else {
            return "\(s)s"
        }
    }

    /// Formats elapsed duration cleanly.
    public static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0s" }
        if seconds < 1.0 {
            return String(format: "%.1fs", seconds)
        }
        return eta(seconds)
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        df.doesRelativeDateFormatting = true
        return df
    }()

    public static func modifiedDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        return dateFormatter.string(from: date)
    }
}

public enum POSIXPath {
    /// Normalizes a POSIX path: collapses duplicate slashes, resolves `.` and `..`, ensures leading `/`.
    public static func normalize(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "/" }
        let isAbsolute = trimmed.hasPrefix("/")
        var parts: [String] = []
        for component in trimmed.split(separator: "/", omittingEmptySubsequences: true) {
            if component == "." { continue }
            if component == ".." {
                if !parts.isEmpty { parts.removeLast() }
            } else {
                parts.append(String(component))
            }
        }
        if parts.isEmpty {
            return isAbsolute ? "/" : "."
        }
        return (isAbsolute ? "/" : "") + parts.joined(separator: "/")
    }

    public static func join(_ directory: String, _ name: String) -> String {
        let cleanDir = normalize(directory)
        let cleanName = name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleanName.isEmpty else { return cleanDir }
        if cleanDir == "/" {
            return "/\(cleanName)"
        }
        return "\(cleanDir)/\(cleanName)"
    }

    public static func parent(of path: String) -> String {
        let normalized = normalize(path)
        guard normalized != "/" else { return "/" }
        guard let lastSlash = normalized.lastIndex(of: "/") else { return "/" }
        if lastSlash == normalized.startIndex { return "/" }
        return String(normalized[..<lastSlash])
    }

    public static func lastComponent(of path: String) -> String {
        let normalized = normalize(path)
        guard normalized != "/" else { return "/" }
        guard let lastSlash = normalized.lastIndex(of: "/") else { return normalized }
        return String(normalized[normalized.index(after: lastSlash)...])
    }

    /// Returns breadcrumb tuples (displayTitle, fullPath) for a POSIX path.
    public static func breadcrumbs(for path: String, rootLabel: String = "Internal Storage", rootPrefix: String? = nil) -> [(title: String, path: String)] {
        let normalized = normalize(path)
        if let prefix = rootPrefix {
            let normPrefix = normalize(prefix)
            if normalized == normPrefix {
                return [(rootLabel, normPrefix)]
            }
            if normalized.hasPrefix(normPrefix + "/") {
                let remainder = String(normalized.dropFirst(normPrefix.count + 1))
                var result: [(String, String)] = [(rootLabel, normPrefix)]
                var current = normPrefix
                for comp in remainder.split(separator: "/") {
                    current = join(current, String(comp))
                    result.append((String(comp), current))
                }
                return result
            }
        }
        if normalized == "/" {
            return [(rootLabel, "/")]
        }
        var result: [(String, String)] = [(rootLabel, "/")]
        var current = ""
        for comp in normalized.split(separator: "/") {
            current += "/\(comp)"
            result.append((String(comp), current))
        }
        return result
    }

    /// Safely single-quotes a string for POSIX / Android mksh / sh shell commands.
    public static func shellQuote(_ value: String) -> String {
        if value.isEmpty { return "''" }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Validates a single file or folder name entered by the user.
    public static func validateFileName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Name cannot be empty."
        }
        if trimmed == "." || trimmed == ".." {
            return "Name cannot be '.' or '..'."
        }
        if trimmed.contains("/") {
            return "Name cannot contain '/'."
        }
        if trimmed.contains("\0") {
            return "Name contains an invalid null character."
        }
        return nil
    }

    /// Generates a unique "keep both" filename (e.g., "movie (1).mp4" or "Photos (1)").
    public static func uniqueName(for name: String, existingNames: Set<String>, isDirectory: Bool) -> String {
        guard existingNames.contains(name) else { return name }
        let base: String
        let ext: String
        if !isDirectory, let dot = name.lastIndex(of: "."), dot != name.startIndex {
            base = String(name[..<dot])
            ext = String(name[dot...])
        } else {
            base = name
            ext = ""
        }
        var index = 1
        while index < 10_000 {
            let candidate = "\(base) (\(index))\(ext)"
            if !existingNames.contains(candidate) {
                return candidate
            }
            index += 1
        }
        return "\(base) (\(UUID().uuidString.prefix(6)))\(ext)"
    }
}

public extension Array where Element == FileItem {
    func sortedItems(by field: SortField, ascending: Bool, foldersFirst: Bool = true) -> [FileItem] {
        sorted { lhs, rhs in
            if foldersFirst && lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            let comparison: ComparisonResult
            switch field {
            case .name:
                comparison = lhs.name.localizedStandardCompare(rhs.name)
            case .size:
                if lhs.size == rhs.size {
                    comparison = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    comparison = lhs.size < rhs.size ? .orderedAscending : .orderedDescending
                }
            case .modifiedAt:
                let ld = lhs.modifiedAt ?? .distantPast
                let rd = rhs.modifiedAt ?? .distantPast
                if ld == rd {
                    comparison = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    comparison = ld < rd ? .orderedAscending : .orderedDescending
                }
            case .kind:
                let lk = lhs.kindDescription
                let rk = rhs.kindDescription
                if lk == rk {
                    comparison = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    comparison = lk.localizedStandardCompare(rk)
                }
            }
            if comparison == .orderedSame {
                return lhs.path < rhs.path
            }
            return ascending ? (comparison == .orderedAscending) : (comparison == .orderedDescending)
        }
    }
}
