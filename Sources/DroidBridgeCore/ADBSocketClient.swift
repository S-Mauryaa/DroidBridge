import Foundation
import Darwin

/// Thread-safe POSIX TCP client for communicating directly with the ADB server daemon.
/// Uses the binary ADB sync protocol (`LIS2`/`STA2` with `LIST`/`STAT` fallback) so
/// filenames with spaces, quotes, emojis, and arbitrary 64-bit file sizes (>4 GB) work cleanly.
public final class ADBSocketClient: @unchecked Sendable {
    public let host: String
    public let port: UInt16

    public init(host: String = "127.0.0.1", port: UInt16 = ADBLocator.serverPort()) {
        self.host = host
        self.port = port
    }

    // MARK: - Low-level Socket Helpers

    private final class SocketHandle: @unchecked Sendable {
        private let lock = NSLock()
        private var _fd: Int32

        init(_ fd: Int32) {
            self._fd = fd
        }

        var fd: Int32 {
            lock.lock()
            defer { lock.unlock() }
            return _fd
        }

        func close() {
            lock.lock()
            let current = _fd
            _fd = -1
            lock.unlock()
            if current >= 0 {
                Darwin.shutdown(current, SHUT_RDWR)
                Darwin.close(current)
            }
        }

        deinit {
            close()
        }
    }

    private func connectSocket(timeoutSeconds: Double? = 10.0) throws -> SocketHandle {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw ADBError.serverConnectionFailed(String(cString: strerror(errno)))
        }

        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        if let timeoutSeconds {
            var tv = timeval(
                tv_sec: Int(timeoutSeconds),
                tv_usec: __darwin_suseconds_t((timeoutSeconds - floor(timeoutSeconds)) * 1_000_000)
            )
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else {
            Darwin.close(fd)
            throw ADBError.serverConnectionFailed("Invalid host \(host)")
        }

        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            let msg = String(cString: strerror(errno))
            Darwin.close(fd)
            throw ADBError.serverConnectionFailed(msg)
        }
        return SocketHandle(fd)
    }

    private func writeAll(fd: Int32, bytes: [UInt8]) throws {
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { raw in
                Darwin.send(fd, raw.baseAddress!.advanced(by: sent), bytes.count - sent, 0)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw ADBError.serverConnectionFailed(String(cString: strerror(errno)))
            }
            if n == 0 {
                throw ADBError.serverConnectionFailed("Connection closed unexpectedly.")
            }
            sent += n
        }
    }

    private func readExact(fd: Int32, count: Int) throws -> [UInt8] {
        guard count > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: count)
        var received = 0
        while received < count {
            let n = buffer.withUnsafeMutableBytes { raw in
                Darwin.recv(fd, raw.baseAddress!.advanced(by: received), count - received, 0)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw ADBError.serverConnectionFailed(String(cString: strerror(errno)))
            }
            if n == 0 {
                throw ADBError.protocolError("Unexpected EOF from ADB server.")
            }
            received += n
        }
        return buffer
    }

    private func readUntilEOF(fd: Int32, maxBytes: Int = 16 * 1024 * 1024) throws -> Data {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 16384)
        while data.count < maxBytes {
            let n = Darwin.recv(fd, &chunk, chunk.count, 0)
            if n < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { break }
                throw ADBError.serverConnectionFailed(String(cString: strerror(errno)))
            }
            if n == 0 { break }
            data.append(contentsOf: chunk[..<n])
        }
        return data
    }

    private func sendADBRequest(fd: Int32, command: String) throws {
        let payload = Array(command.utf8)
        let prefix = String(format: "%04x", payload.count)
        try writeAll(fd: fd, bytes: Array(prefix.utf8) + payload)
    }

    private func expectOKAY(fd: Int32) throws {
        let status = try readExact(fd: fd, count: 4)
        let tag = String(decoding: status, as: UTF8.self)
        if tag == "OKAY" { return }
        if tag == "FAIL" {
            let msg = try readLengthPrefixedString(fd: fd)
            if msg.lowercased().contains("unauthorized") {
                throw ADBError.deviceUnauthorized
            }
            if msg.lowercased().contains("offline") {
                throw ADBError.deviceOffline
            }
            throw ADBError.remoteError(msg)
        }
        throw ADBError.protocolError("Unexpected ADB response tag: \(tag)")
    }

    private func readLengthPrefixedString(fd: Int32) throws -> String {
        let lenBytes = try readExact(fd: fd, count: 4)
        let lenHex = String(decoding: lenBytes, as: UTF8.self)
        guard let length = Int(lenHex, radix: 16) else {
            throw ADBError.protocolError("Invalid hex length prefix: \(lenHex)")
        }
        if length == 0 { return "" }
        let payload = try readExact(fd: fd, count: length)
        return String(decoding: payload, as: UTF8.self)
    }

    private func readUInt32LE(_ bytes: [UInt8], offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private func readUInt64LE(_ bytes: [UInt8], offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<8 {
            value |= UInt64(bytes[offset + i]) << (i * 8)
        }
        return value
    }

    private func readInt64LE(_ bytes: [UInt8], offset: Int) -> Int64 {
        Int64(bitPattern: readUInt64LE(bytes, offset: offset))
    }

    private func appendUInt32LE(_ value: UInt32, to bytes: inout [UInt8]) {
        bytes.append(UInt8(value & 0xFF))
        bytes.append(UInt8((value >> 8) & 0xFF))
        bytes.append(UInt8((value >> 16) & 0xFF))
        bytes.append(UInt8((value >> 24) & 0xFF))
    }

    // MARK: - Host Commands

    public func isServerReachable() -> Bool {
        do {
            _ = try serverVersion()
            return true
        } catch {
            return false
        }
    }

    public func serverVersion() throws -> Int {
        let sock = try connectSocket(timeoutSeconds: 3)
        defer { sock.close() }
        try sendADBRequest(fd: sock.fd, command: "host:version")
        try expectOKAY(fd: sock.fd)
        let hex = try readLengthPrefixedString(fd: sock.fd)
        guard let version = Int(hex, radix: 16) else {
            throw ADBError.protocolError("Invalid ADB version: \(hex)")
        }
        return version
    }

    public func listDevices() throws -> [DeviceInfo] {
        let sock = try connectSocket(timeoutSeconds: 5)
        defer { sock.close() }
        try sendADBRequest(fd: sock.fd, command: "host:devices-l")
        try expectOKAY(fd: sock.fd)
        let text = try readLengthPrefixedString(fd: sock.fd)
        return Self.parseDevicesList(text)
    }

    /// Streams device list updates using ADB's push-based `host:track-devices-l`.
    public func trackDevices() -> AsyncThrowingStream<[DeviceInfo], Error> {
        AsyncThrowingStream { continuation in
            let socketBox = LockedBox<SocketHandle?>(nil)
            let work = Task.detached(priority: .utility) { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    let sock = try self.connectSocket(timeoutSeconds: nil)
                    socketBox.value = sock
                    defer {
                        sock.close()
                        socketBox.value = nil
                    }
                    try self.sendADBRequest(fd: sock.fd, command: "host:track-devices-l")
                    try self.expectOKAY(fd: sock.fd)

                    while !Task.isCancelled {
                        let text = try self.readLengthPrefixedString(fd: sock.fd)
                        continuation.yield(Self.parseDevicesList(text))
                    }
                    continuation.finish()
                } catch {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in
                socketBox.value?.close()
                work.cancel()
            }
        }
    }

    public static func parseDevicesList(_ output: String) -> [DeviceInfo] {
        var devices: [DeviceInfo] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 2 else { continue }
            let serial = parts[0]
            let state = DeviceConnectionState(adbState: parts[1])
            var product: String?
            var model: String?
            var deviceCode: String?
            var transportId: String?
            for token in parts.dropFirst(2) {
                guard let colon = token.firstIndex(of: ":") else { continue }
                let key = String(token[..<colon])
                let val = String(token[token.index(after: colon)...])
                switch key {
                case "product": product = val
                case "model": model = val
                case "device": deviceCode = val
                case "transport_id": transportId = val
                default: break
                }
            }
            devices.append(
                DeviceInfo(
                    serial: serial,
                    state: state,
                    product: product,
                    model: model,
                    deviceCode: deviceCode,
                    transportId: transportId
                )
            )
        }
        return devices
    }

    public func deviceFeatures(serial: String) throws -> Set<String> {
        let sock = try connectSocket(timeoutSeconds: 5)
        defer { sock.close() }
        try sendADBRequest(fd: sock.fd, command: "host-serial:\(serial):features")
        try expectOKAY(fd: sock.fd)
        let text = try readLengthPrefixedString(fd: sock.fd)
        let items = text
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return Set(items)
    }

    // MARK: - Transport & Shell

    private func openTransport(serial: String, timeoutSeconds: Double = 15) throws -> SocketHandle {
        let sock = try connectSocket(timeoutSeconds: timeoutSeconds)
        do {
            try sendADBRequest(fd: sock.fd, command: "host:transport:\(serial)")
            try expectOKAY(fd: sock.fd)
            return sock
        } catch {
            sock.close()
            throw error
        }
    }

    public func runShell(serial: String, command: String, timeoutSeconds: Double = 30) throws -> String {
        let sock = try openTransport(serial: serial, timeoutSeconds: timeoutSeconds)
        defer { sock.close() }
        try sendADBRequest(fd: sock.fd, command: "shell:\(command)")
        try expectOKAY(fd: sock.fd)
        let data = try readUntilEOF(fd: sock.fd)
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Sync Protocol (64-bit v2 with v1 fallback)

    private func openSyncChannel(serial: String, timeoutSeconds: Double = 20) throws -> SocketHandle {
        let sock = try openTransport(serial: serial, timeoutSeconds: timeoutSeconds)
        do {
            try sendADBRequest(fd: sock.fd, command: "sync:")
            try expectOKAY(fd: sock.fd)
            return sock
        } catch {
            sock.close()
            throw error
        }
    }

    private func sendSyncPathRequest(fd: Int32, id: String, path: String) throws {
        let pathBytes = Array(path.utf8)
        var frame: [UInt8] = Array(id.utf8)
        appendUInt32LE(UInt32(pathBytes.count), to: &frame)
        frame.append(contentsOf: pathBytes)
        try writeAll(fd: fd, bytes: frame)
    }

    public func listDirectory(serial: String, path: String, preferV2: Bool = true) throws -> [FileItem] {
        let normalizedPath = POSIXPath.normalize(path)
        if preferV2 {
            do {
                return try listDirectoryV2(serial: serial, path: normalizedPath)
            } catch ADBError.remoteError(let msg) where msg.lowercased().contains("unknown") {
                return try listDirectoryV1(serial: serial, path: normalizedPath)
            } catch ADBError.protocolError {
                return try listDirectoryV1(serial: serial, path: normalizedPath)
            }
        } else {
            return try listDirectoryV1(serial: serial, path: normalizedPath)
        }
    }

    private func listDirectoryV2(serial: String, path: String) throws -> [FileItem] {
        let sock = try openSyncChannel(serial: serial)
        defer { sock.close() }
        try sendSyncPathRequest(fd: sock.fd, id: "LIS2", path: path)

        var items: [FileItem] = []
        var symlinkIndices: [Int] = []

        while true {
            let idBytes = try readExact(fd: sock.fd, count: 4)
            let id = String(decoding: idBytes, as: UTF8.self)
            if id == "DONE" {
                // Consume remaining 72 bytes of msg_dent_v2
                _ = try readExact(fd: sock.fd, count: 72)
                break
            } else if id == "DNT2" {
                let payload = try readExact(fd: sock.fd, count: 72)
                let errorCode = readUInt32LE(payload, offset: 0)
                let mode = readUInt32LE(payload, offset: 20)
                let size = readUInt64LE(payload, offset: 36)
                let mtime = readInt64LE(payload, offset: 52)
                let nameLen = Int(readUInt32LE(payload, offset: 68))
                let nameBytes = try readExact(fd: sock.fd, count: nameLen)
                let name = String(decoding: nameBytes, as: UTF8.self)

                if errorCode != 0 || name == "." || name == ".." || name.isEmpty {
                    continue
                }
                let fileType = mode & 0o170000
                let isDir = fileType == 0o040000
                let isLink = fileType == 0o120000
                let fullPath = POSIXPath.join(path, name)
                let modified = mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(mtime)) : nil
                let item = FileItem(
                    path: fullPath,
                    name: name,
                    isDirectory: isDir,
                    isSymlink: isLink,
                    size: isDir ? 0 : size,
                    modifiedAt: modified,
                    permissions: mode & 0o7777,
                    location: .android
                )
                if isLink {
                    symlinkIndices.append(items.count)
                }
                items.append(item)
            } else if id == "FAIL" {
                let lenBytes = try readExact(fd: sock.fd, count: 4)
                let len = Int(readUInt32LE(lenBytes, offset: 0))
                let msgBytes = try readExact(fd: sock.fd, count: len)
                throw ADBError.remoteError(String(decoding: msgBytes, as: UTF8.self))
            } else {
                throw ADBError.protocolError("Unexpected sync LIS2 frame ID: \(id)")
            }
        }

        // Resolve symlink targets so symlinked folders (like /sdcard) behave as folders.
        if !symlinkIndices.isEmpty && symlinkIndices.count <= 64 {
            for idx in symlinkIndices {
                let targetPath = items[idx].path
                if let resolved = try? statItem(fd: sock.fd, path: targetPath, useV2: true) {
                    items[idx] = FileItem(
                        path: targetPath,
                        name: items[idx].name,
                        isDirectory: resolved.isDirectory,
                        isSymlink: true,
                        size: resolved.isDirectory ? 0 : resolved.size,
                        modifiedAt: resolved.modifiedAt ?? items[idx].modifiedAt,
                        permissions: resolved.permissions,
                        location: .android
                    )
                }
            }
        }

        return items
    }

    private func listDirectoryV1(serial: String, path: String) throws -> [FileItem] {
        let sock = try openSyncChannel(serial: serial)
        defer { sock.close() }
        try sendSyncPathRequest(fd: sock.fd, id: "LIST", path: path)

        var items: [FileItem] = []
        var symlinkIndices: [Int] = []

        while true {
            let idBytes = try readExact(fd: sock.fd, count: 4)
            let id = String(decoding: idBytes, as: UTF8.self)
            if id == "DONE" {
                _ = try readExact(fd: sock.fd, count: 16)
                break
            } else if id == "DENT" {
                let payload = try readExact(fd: sock.fd, count: 16)
                let mode = readUInt32LE(payload, offset: 0)
                let size32 = readUInt32LE(payload, offset: 4)
                let mtime = readUInt32LE(payload, offset: 8)
                let nameLen = Int(readUInt32LE(payload, offset: 12))
                let nameBytes = try readExact(fd: sock.fd, count: nameLen)
                let name = String(decoding: nameBytes, as: UTF8.self)

                if name == "." || name == ".." || name.isEmpty {
                    continue
                }
                let fileType = mode & 0o170000
                let isDir = fileType == 0o040000
                let isLink = fileType == 0o120000
                let fullPath = POSIXPath.join(path, name)
                let modified = mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(mtime)) : nil
                let item = FileItem(
                    path: fullPath,
                    name: name,
                    isDirectory: isDir,
                    isSymlink: isLink,
                    size: isDir ? 0 : UInt64(size32),
                    modifiedAt: modified,
                    permissions: mode & 0o7777,
                    location: .android
                )
                if isLink {
                    symlinkIndices.append(items.count)
                }
                items.append(item)
            } else if id == "FAIL" {
                let lenBytes = try readExact(fd: sock.fd, count: 4)
                let len = Int(readUInt32LE(lenBytes, offset: 0))
                let msgBytes = try readExact(fd: sock.fd, count: len)
                throw ADBError.remoteError(String(decoding: msgBytes, as: UTF8.self))
            } else {
                throw ADBError.protocolError("Unexpected sync LIST frame ID: \(id)")
            }
        }

        if !symlinkIndices.isEmpty && symlinkIndices.count <= 64 {
            for idx in symlinkIndices {
                let targetPath = items[idx].path
                if let resolved = try? statItem(fd: sock.fd, path: targetPath, useV2: false) {
                    items[idx] = FileItem(
                        path: targetPath,
                        name: items[idx].name,
                        isDirectory: resolved.isDirectory,
                        isSymlink: true,
                        size: resolved.isDirectory ? 0 : resolved.size,
                        modifiedAt: resolved.modifiedAt ?? items[idx].modifiedAt,
                        permissions: resolved.permissions,
                        location: .android
                    )
                }
            }
        }

        return items
    }

    public func stat(serial: String, path: String, preferV2: Bool = true) throws -> FileItem? {
        let sock = try openSyncChannel(serial: serial)
        defer { sock.close() }
        return try statItem(fd: sock.fd, path: POSIXPath.normalize(path), useV2: preferV2)
    }

    private func statItem(fd: Int32, path: String, useV2: Bool) throws -> FileItem? {
        let id = useV2 ? "STA2" : "STAT"
        try sendSyncPathRequest(fd: fd, id: id, path: path)
        let respIDBytes = try readExact(fd: fd, count: 4)
        let respID = String(decoding: respIDBytes, as: UTF8.self)
        if respID == "STA2" {
            let payload = try readExact(fd: fd, count: 68)
            let errCode = readUInt32LE(payload, offset: 0)
            let mode = readUInt32LE(payload, offset: 20)
            let size = readUInt64LE(payload, offset: 36)
            let mtime = readInt64LE(payload, offset: 52)
            if errCode != 0 || mode == 0 { return nil }
            let isDir = (mode & 0o170000) == 0o040000
            return FileItem(
                path: path,
                name: POSIXPath.lastComponent(of: path),
                isDirectory: isDir,
                isSymlink: (mode & 0o170000) == 0o120000,
                size: isDir ? 0 : size,
                modifiedAt: mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(mtime)) : nil,
                permissions: mode & 0o7777,
                location: .android
            )
        } else if respID == "STAT" {
            let payload = try readExact(fd: fd, count: 12)
            let mode = readUInt32LE(payload, offset: 0)
            let size32 = readUInt32LE(payload, offset: 4)
            let mtime = readUInt32LE(payload, offset: 8)
            if mode == 0 { return nil }
            let isDir = (mode & 0o170000) == 0o040000
            return FileItem(
                path: path,
                name: POSIXPath.lastComponent(of: path),
                isDirectory: isDir,
                isSymlink: (mode & 0o170000) == 0o120000,
                size: isDir ? 0 : UInt64(size32),
                modifiedAt: mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(mtime)) : nil,
                permissions: mode & 0o7777,
                location: .android
            )
        } else if respID == "FAIL" {
            let lenBytes = try readExact(fd: fd, count: 4)
            let len = Int(readUInt32LE(lenBytes, offset: 0))
            let msgBytes = try readExact(fd: fd, count: len)
            throw ADBError.remoteError(String(decoding: msgBytes, as: UTF8.self))
        }
        throw ADBError.protocolError("Unexpected stat response ID: \(respID)")
    }

    // MARK: - Device Metadata & Remote File Ops

    public func enrichDeviceInfo(_ device: DeviceInfo) -> DeviceInfo {
        guard device.state.isReady else { return device }
        var enriched = device
        if let feats = try? deviceFeatures(serial: device.serial) {
            enriched.features = feats
        }
        let propScript = "echo MFG=$(getprop ro.product.manufacturer); echo MDL=$(getprop ro.product.model); echo REL=$(getprop ro.build.version.release); echo SDK=$(getprop ro.build.version.sdk)"
        if let props = try? runShell(serial: device.serial, command: propScript, timeoutSeconds: 8) {
            for line in props.split(whereSeparator: \.isNewline) {
                let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if s.hasPrefix("MFG=") {
                    let v = String(s.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                    if !v.isEmpty { enriched.manufacturer = v.capitalized }
                } else if s.hasPrefix("MDL=") {
                    let v = String(s.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                    if !v.isEmpty { enriched.model = v }
                } else if s.hasPrefix("REL=") {
                    let v = String(s.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                    if !v.isEmpty { enriched.androidVersion = v }
                } else if s.hasPrefix("SDK=") {
                    enriched.sdkLevel = Int(s.dropFirst(4).trimmingCharacters(in: .whitespaces))
                }
            }
        }
        if let storage = try? fetchStorageInfo(serial: device.serial, path: "/storage/emulated/0") {
            enriched.storage = storage
        } else if let storage = try? fetchStorageInfo(serial: device.serial, path: "/sdcard") {
            enriched.storage = storage
        }
        return enriched
    }

    public func fetchStorageInfo(serial: String, path: String = "/storage/emulated/0") throws -> StorageInfo? {
        let output = try runShell(serial: serial, command: "df -k \(POSIXPath.shellQuote(path))", timeoutSeconds: 8)
        return Self.parseDFOutput(output, fallbackMount: path)
    }

    public static func parseDFOutput(_ output: String, fallbackMount: String = "/storage/emulated/0") -> StorageInfo? {
        let lines = output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }
        // Parse the last data line (handles wrapped filesystem names)
        let dataLine = lines.last!
        let tokens = dataLine.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard tokens.count >= 5 else { return nil }
        // Find numeric total, used, available triplet
        for idx in 0..<(tokens.count - 2) {
            if let totalKB = UInt64(tokens[idx]),
               let usedKB = UInt64(tokens[idx + 1]),
               let availKB = UInt64(tokens[idx + 2]),
               totalKB > 0 {
                let mount = tokens.last ?? fallbackMount
                return StorageInfo(
                    totalBytes: totalKB * 1024,
                    usedBytes: usedKB * 1024,
                    availableBytes: availKB * 1024,
                    mountPath: mount
                )
            }
        }
        return nil
    }

    public func createDirectory(serial: String, path: String) throws {
        let cmd = "mkdir -p \(POSIXPath.shellQuote(POSIXPath.normalize(path))) 2>&1; echo __DB_RC=$?"
        let output = try runShell(serial: serial, command: cmd)
        try checkShellResult(output)
    }

    public func renameItem(serial: String, from sourcePath: String, to destinationPath: String) throws {
        let cmd = "mv \(POSIXPath.shellQuote(POSIXPath.normalize(sourcePath))) \(POSIXPath.shellQuote(POSIXPath.normalize(destinationPath))) 2>&1; echo __DB_RC=$?"
        let output = try runShell(serial: serial, command: cmd)
        try checkShellResult(output)
    }

    public func deleteItems(serial: String, paths: [String]) throws {
        guard !paths.isEmpty else { return }
        let safePaths = paths.map { POSIXPath.normalize($0) }
        for p in safePaths {
            if p == "/" || p == "/sdcard" || p == "/storage" || p == "/storage/emulated/0" {
                throw ADBError.invalidPath("Refusing to delete protected root directory \(p)")
            }
        }
        let args = safePaths.map { POSIXPath.shellQuote($0) }.joined(separator: " ")
        let cmd = "rm -rf \(args) 2>&1; echo __DB_RC=$?"
        let output = try runShell(serial: serial, command: cmd, timeoutSeconds: 120)
        try checkShellResult(output)
    }

    public func computeRemoteSize(serial: String, path: String, isDirectory: Bool, preferV2: Bool = true) -> UInt64 {
        if !isDirectory {
            if let info = try? stat(serial: serial, path: path, preferV2: preferV2) {
                return info.size
            }
        }
        let quoted = POSIXPath.shellQuote(POSIXPath.normalize(path))
        if let output = try? runShell(serial: serial, command: "du -sk \(quoted) 2>/dev/null", timeoutSeconds: 20) {
            let firstToken = output.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: { $0 == " " || $0 == "\t" })
                .first
            if let firstToken, let kb = UInt64(firstToken) {
                return kb * 1024
            }
        }
        return 0
    }

    public func remoteItemExists(serial: String, path: String, preferV2: Bool = true) -> Bool {
        if let _ = try? stat(serial: serial, path: path, preferV2: preferV2) {
            return true
        }
        return false
    }

    private func checkShellResult(_ output: String) throws {
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        guard let marker = lines.last(where: { $0.contains("__DB_RC=") }) else {
            return
        }
        let codeStr = marker.components(separatedBy: "__DB_RC=").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "1"
        let code = Int(codeStr) ?? 1
        if code != 0 {
            let errorLines = lines.filter { !$0.contains("__DB_RC=") }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            throw ADBError.commandFailed(errorLines.isEmpty ? "Command exited with code \(code)" : errorLines)
        }
    }
}

/// Simple thread-safe box for capturing references across Swift concurrency closures.
public final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    public init(_ value: T) {
        self.storage = value
    }

    public var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}
