import Foundation

public struct LocalFileService: Sendable {
    public init() {}

    public func listDirectory(at path: String) throws -> [FileItem] {
        let fm = FileManager.default
        let normalized = POSIXPath.normalize(path)
        let url = URL(fileURLWithPath: normalized)
        let keys: [URLResourceKey] = [
            .nameKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]
        let contents = try fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: []
        )

        return contents.compactMap { entryURL -> FileItem? in
            let values = try? entryURL.resourceValues(forKeys: Set(keys))
            let name = values?.name ?? entryURL.lastPathComponent
            let isLink = values?.isSymbolicLink ?? false
            var isDir = values?.isDirectory ?? false
            if isLink {
                var checkDir: ObjCBool = false
                if fm.fileExists(atPath: entryURL.path, isDirectory: &checkDir) {
                    isDir = checkDir.boolValue
                }
            }
            let size: UInt64
            let attrs = try? fm.attributesOfItem(atPath: entryURL.path)
            if isDir {
                size = 0
            } else if let s = values?.fileSize, s >= 0 {
                size = UInt64(s)
            } else if let n = attrs?[.size] as? NSNumber {
                size = n.uint64Value
            } else {
                size = 0
            }
            let perms = (attrs?[.posixPermissions] as? NSNumber)?.uint32Value ?? 0
            return FileItem(
                path: entryURL.path,
                name: name,
                isDirectory: isDir,
                isSymlink: isLink,
                size: size,
                modifiedAt: values?.contentModificationDate,
                permissions: perms,
                location: .mac
            )
        }
    }

    public func itemExists(at path: String) -> Bool {
        FileManager.default.fileExists(atPath: POSIXPath.normalize(path))
    }

    public func createDirectory(at path: String) throws {
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: POSIXPath.normalize(path)),
            withIntermediateDirectories: true
        )
    }

    public func renameItem(from sourcePath: String, to destinationPath: String) throws {
        try FileManager.default.moveItem(
            atPath: POSIXPath.normalize(sourcePath),
            toPath: POSIXPath.normalize(destinationPath)
        )
    }

    public func trashItems(paths: [String]) throws {
        let fm = FileManager.default
        for path in paths {
            let url = URL(fileURLWithPath: POSIXPath.normalize(path))
            try fm.trashItem(at: url, resultingItemURL: nil)
        }
    }

    public func deleteItemsPermanently(paths: [String]) throws {
        let fm = FileManager.default
        for path in paths {
            let normalized = POSIXPath.normalize(path)
            if normalized == "/" || normalized == NSHomeDirectory() {
                throw ADBError.invalidPath("Refusing to delete protected directory \(normalized)")
            }
            try fm.removeItem(atPath: normalized)
        }
    }

    /// Computes exact 64-bit byte size of a local file or directory tree.
    public func computeSize(of path: String, isDirectory: Bool) -> UInt64 {
        let fm = FileManager.default
        let normalized = POSIXPath.normalize(path)
        if !isDirectory {
            if let attrs = try? fm.attributesOfItem(atPath: normalized),
               let n = attrs[.size] as? NSNumber {
                return n.uint64Value
            }
            return 0
        }
        guard let enumerator = fm.enumerator(
            at: URL(fileURLWithPath: normalized),
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) else {
            return 0
        }
        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            guard let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  vals.isRegularFile == true,
                  let size = vals.fileSize, size > 0 else {
                continue
            }
            total &+= UInt64(size)
        }
        return total
    }

    public func macStorageInfo(at path: String = NSHomeDirectory()) -> StorageInfo? {
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]),
        let total = values.volumeTotalCapacity, total > 0 else {
            return nil
        }
        let avail = UInt64(max(0, values.volumeAvailableCapacityForImportantUsage ?? Int64(values.volumeAvailableCapacity ?? 0)))
        let totalU = UInt64(total)
        let used = totalU > avail ? totalU - avail : 0
        return StorageInfo(totalBytes: totalU, usedBytes: used, availableBytes: avail, mountPath: "/")
    }
}
