import Foundation
import Darwin

/// Lightweight loopback TCP mock of the ADB daemon supporting:
/// - `host:version`, `host:devices-l`, `host:track-devices-l`, `host-serial:<serial>:features`
/// - `host:transport:<serial>` + `sync:` (`LIS2`/`STA2` 64-bit + `LIST`/`STAT` v1 fallback)
/// - `host:transport:<serial>` + `shell:` (props, `df -k`, `mkdir`, `mv`, `rm`, `du -sk`)
final class MockADBServer: @unchecked Sendable {
    struct Entry {
        let name: String
        let mode: UInt32
        let size: UInt64
        let mtime: Int64
    }

    let port: UInt16
    var devicesPayload: String
    var featuresPayload: String = "shell_v2,cmd,stat_v2,ls_v2,sendrecv_v2,delayed_ack"
    var forceV1Only: Bool = false
    var directoryEntries: [String: [Entry]] = [:]
    var statEntries: [String: Entry] = [:]
    var recordedShellCommands: [String] = []

    private let lock = NSLock()
    private var serverFD: Int32 = -1
    private var isRunning = false
    private let acceptQueue = DispatchQueue(label: "MockADBServer.accept")

    init() throws {
        self.devicesPayload = "R5CT123456A\tdevice product:tokay model:Pixel_9_Pro device:tokay transport_id:1\n"

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw NSError(domain: "MockADBServer", code: 1) }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0 // OS picks free port
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0, Darwin.listen(fd, 16) == 0 else {
            Darwin.close(fd)
            throw NSError(domain: "MockADBServer", code: 2)
        }

        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = Darwin.getsockname(fd, $0, &len)
            }
        }
        self.port = UInt16(bigEndian: bound.sin_port)
        self.serverFD = fd
        self.isRunning = true

        acceptQueue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    func stop() {
        lock.lock()
        isRunning = false
        let fd = serverFD
        serverFD = -1
        lock.unlock()
        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
    }

    deinit { stop() }

    private func acceptLoop() {
        while true {
            lock.lock()
            let running = isRunning
            let fd = serverFD
            lock.unlock()
            guard running, fd >= 0 else { break }

            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(fd, $0, &clientLen)
                }
            }
            if clientFD < 0 { break }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.handleClient(fd: clientFD)
            }
        }
    }

    private func readExact(_ fd: Int32, _ count: Int) -> [UInt8]? {
        var buf = [UInt8](repeating: 0, count: count)
        var got = 0
        while got < count {
            let n = buf.withUnsafeMutableBytes { raw in
                Darwin.recv(fd, raw.baseAddress!.advanced(by: got), count - got, 0)
            }
            if n <= 0 { return nil }
            got += n
        }
        return buf
    }

    private func writeAll(_ fd: Int32, _ bytes: [UInt8]) {
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { raw in
                Darwin.send(fd, raw.baseAddress!.advanced(by: sent), bytes.count - sent, 0)
            }
            if n <= 0 { return }
            sent += n
        }
    }

    private func sendOKAY(_ fd: Int32) {
        writeAll(fd, Array("OKAY".utf8))
    }

    private func sendHexPayload(_ fd: Int32, _ text: String) {
        let bytes = Array(text.utf8)
        let prefix = String(format: "%04x", bytes.count)
        writeAll(fd, Array(prefix.utf8) + bytes)
    }

    private func readRequest(_ fd: Int32) -> String? {
        guard let lenBytes = readExact(fd, 4),
              let len = Int(String(decoding: lenBytes, as: UTF8.self), radix: 16),
              let payload = readExact(fd, len) else {
            return nil
        }
        return String(decoding: payload, as: UTF8.self)
    }

    private func appendU32(_ v: UInt32, _ out: inout [UInt8]) {
        out.append(UInt8(v & 0xFF))
        out.append(UInt8((v >> 8) & 0xFF))
        out.append(UInt8((v >> 16) & 0xFF))
        out.append(UInt8((v >> 24) & 0xFF))
    }

    private func appendU64(_ v: UInt64, _ out: inout [UInt8]) {
        for i in 0..<8 {
            out.append(UInt8((v >> (i * 8)) & 0xFF))
        }
    }

    private func readU32(_ b: [UInt8]) -> UInt32 {
        UInt32(b[0]) | (UInt32(b[1]) << 8) | (UInt32(b[2]) << 16) | (UInt32(b[3]) << 24)
    }

    private func handleClient(fd: Int32) {
        defer { Darwin.close(fd) }
        guard let cmd = readRequest(fd) else { return }

        if cmd == "host:version" {
            sendOKAY(fd)
            sendHexPayload(fd, "0029")
        } else if cmd == "host:devices-l" {
            sendOKAY(fd)
            sendHexPayload(fd, devicesPayload)
        } else if cmd == "host:track-devices-l" {
            sendOKAY(fd)
            sendHexPayload(fd, devicesPayload)
            usleep(150_000)
        } else if cmd.hasPrefix("host-serial:") && cmd.hasSuffix(":features") {
            sendOKAY(fd)
            sendHexPayload(fd, featuresPayload)
        } else if cmd.hasPrefix("host:transport:") {
            sendOKAY(fd)
            guard let sub = readRequest(fd) else { return }
            if sub == "sync:" {
                sendOKAY(fd)
                handleSync(fd: fd)
            } else if sub.hasPrefix("shell:") {
                let shellCmd = String(sub.dropFirst(6))
                lock.lock()
                recordedShellCommands.append(shellCmd)
                lock.unlock()
                sendOKAY(fd)
                let output = handleShell(shellCmd)
                writeAll(fd, Array(output.utf8))
            }
        }
    }

    private func handleShell(_ cmd: String) -> String {
        if cmd.contains("getprop ro.product.manufacturer") {
            return "MFG=Google\nMDL=Pixel 9 Pro\nREL=16\nSDK=36\n"
        }
        if cmd.hasPrefix("df -k") {
            return "Filesystem     1K-blocks     Used Available Use% Mounted on\n/dev/fuse      250000000 92000000 158000000  37% /storage/emulated\n"
        }
        if cmd.hasPrefix("du -sk") {
            return "4194304\t/storage/emulated/0/Movies\n"
        }
        if cmd.contains("__DB_RC=") {
            return "__DB_RC=0\n"
        }
        return ""
    }

    private func handleSync(fd: Int32) {
        while let idBytes = readExact(fd, 4),
              let lenBytes = readExact(fd, 4) {
            let id = String(decoding: idBytes, as: UTF8.self)
            let pathLen = Int(readU32(lenBytes))
            guard let pathBytes = readExact(fd, pathLen) else { break }
            let path = String(decoding: pathBytes, as: UTF8.self)

            if id == "LIS2" {
                if forceV1Only {
                    var fail = Array("FAIL".utf8)
                    let msg = Array("unknown command".utf8)
                    appendU32(UInt32(msg.count), &fail)
                    fail.append(contentsOf: msg)
                    writeAll(fd, fail)
                    continue
                }
                let entries = directoryEntries[path] ?? []
                for e in entries {
                    let nameBytes = Array(e.name.utf8)
                    var pkt = Array("DNT2".utf8)
                    appendU32(0, &pkt) // error
                    appendU64(0, &pkt) // dev
                    appendU64(0, &pkt) // ino
                    appendU32(e.mode, &pkt)
                    appendU32(1, &pkt) // nlink
                    appendU32(0, &pkt) // uid
                    appendU32(0, &pkt) // gid
                    appendU64(e.size, &pkt)
                    appendU64(UInt64(bitPattern: e.mtime), &pkt) // atime
                    appendU64(UInt64(bitPattern: e.mtime), &pkt) // mtime
                    appendU64(UInt64(bitPattern: e.mtime), &pkt) // ctime
                    appendU32(UInt32(nameBytes.count), &pkt)
                    pkt.append(contentsOf: nameBytes)
                    writeAll(fd, pkt)
                }
                var done = Array("DONE".utf8)
                done.append(contentsOf: [UInt8](repeating: 0, count: 72))
                writeAll(fd, done)
            } else if id == "LIST" {
                let entries = directoryEntries[path] ?? []
                for e in entries {
                    let nameBytes = Array(e.name.utf8)
                    var pkt = Array("DENT".utf8)
                    appendU32(e.mode, &pkt)
                    appendU32(UInt32(truncatingIfNeeded: e.size), &pkt)
                    appendU32(UInt32(truncatingIfNeeded: e.mtime), &pkt)
                    appendU32(UInt32(nameBytes.count), &pkt)
                    pkt.append(contentsOf: nameBytes)
                    writeAll(fd, pkt)
                }
                var done = Array("DONE".utf8)
                done.append(contentsOf: [UInt8](repeating: 0, count: 16))
                writeAll(fd, done)
            } else if id == "STA2" {
                let e = statEntries[path]
                var pkt = Array("STA2".utf8)
                appendU32(e == nil ? 2 : 0, &pkt)
                appendU64(0, &pkt)
                appendU64(0, &pkt)
                appendU32(e?.mode ?? 0, &pkt)
                appendU32(1, &pkt)
                appendU32(0, &pkt)
                appendU32(0, &pkt)
                appendU64(e?.size ?? 0, &pkt)
                appendU64(UInt64(bitPattern: e?.mtime ?? 0), &pkt)
                appendU64(UInt64(bitPattern: e?.mtime ?? 0), &pkt)
                appendU64(UInt64(bitPattern: e?.mtime ?? 0), &pkt)
                writeAll(fd, pkt)
            } else if id == "STAT" {
                let e = statEntries[path]
                var pkt = Array("STAT".utf8)
                appendU32(e?.mode ?? 0, &pkt)
                appendU32(UInt32(truncatingIfNeeded: e?.size ?? 0), &pkt)
                appendU32(UInt32(truncatingIfNeeded: e?.mtime ?? 0), &pkt)
                writeAll(fd, pkt)
            }
        }
    }
}
