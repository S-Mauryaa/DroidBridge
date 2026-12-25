import Testing
@testable import DroidBridgeCore

@Suite("ADB Socket Client Integration")
struct ADBSocketClientTests {
    @Test func hostVersionDevicesFeaturesAndEnrich() throws {
        let server = try MockADBServer()
        defer { server.stop() }
        let client = ADBSocketClient(port: server.port)

        #expect(client.isServerReachable())
        #expect(try client.serverVersion() == 0x29)

        let devices = try client.listDevices()
        #expect(devices.count == 1)
        #expect(devices[0].serial == "R5CT123456A")
        #expect(devices[0].state == .device)
        #expect(devices[0].displayName == "Pixel 9 Pro")

        let enriched = client.enrichDeviceInfo(devices[0])
        #expect(enriched.manufacturer == "Google")
        #expect(enriched.androidVersion == "16")
        #expect(enriched.sdkLevel == 36)
        #expect(enriched.supportsSyncV2)
        #expect(enriched.supportsDelayedAck)
        #expect(enriched.storage?.totalBytes == 250_000_000 * 1024)
        #expect(enriched.storage?.availableBytes == 158_000_000 * 1024)
    }

    @Test func listDirectoryV2SupportsOver4GBAndSymlinksAndUnicode() throws {
        let server = try MockADBServer()
        defer { server.stop() }

        let twelveGB: UInt64 = 12_884_901_888
        server.directoryEntries["/storage/emulated/0/Movies"] = [
            .init(name: ".", mode: 0o040755, size: 0, mtime: 1_700_000_000),
            .init(name: "..", mode: 0o040755, size: 0, mtime: 1_700_000_000),
            .init(name: "Clips", mode: 0o040755, size: 0, mtime: 1_700_000_100),
            .init(name: "4K Movie 🎬.mkv", mode: 0o100644, size: twelveGB, mtime: 1_700_000_200),
            .init(name: "Shortcut", mode: 0o120777, size: 12, mtime: 1_700_000_300)
        ]
        server.statEntries["/storage/emulated/0/Movies/Shortcut"] =
            .init(name: "Shortcut", mode: 0o040755, size: 0, mtime: 1_700_000_300)

        let client = ADBSocketClient(port: server.port)
        let items = try client.listDirectory(serial: "R5CT123456A", path: "/storage/emulated/0/Movies")

        #expect(items.count == 3)
        let movie = try #require(items.first { $0.name == "4K Movie 🎬.mkv" })
        #expect(movie.size == twelveGB)
        #expect(movie.category == .video)

        let shortcut = try #require(items.first { $0.name == "Shortcut" })
        #expect(shortcut.isDirectory == true)
        #expect(shortcut.isSymlink == true)
    }

    @Test func listDirectoryFallsBackToV1WhenDeviceLacksLIS2() throws {
        let server = try MockADBServer()
        defer { server.stop() }
        server.forceV1Only = true
        server.directoryEntries["/sdcard/Download"] = [
            .init(name: "report.pdf", mode: 0o100644, size: 42_000, mtime: 1_700_000_000)
        ]

        let client = ADBSocketClient(port: server.port)
        let items = try client.listDirectory(serial: "R5CT123456A", path: "/sdcard/Download", preferV2: true)
        #expect(items.count == 1)
        #expect(items[0].name == "report.pdf")
        #expect(items[0].size == 42_000)
    }

    @Test func shellOpsAndProtectedRootGuard() throws {
        let server = try MockADBServer()
        defer { server.stop() }
        let client = ADBSocketClient(port: server.port)

        try client.createDirectory(serial: "R5CT123456A", path: "/storage/emulated/0/My Folder's")
        try client.renameItem(serial: "R5CT123456A", from: "/storage/emulated/0/a.mp4", to: "/storage/emulated/0/b.mp4")
        try client.deleteItems(serial: "R5CT123456A", paths: ["/storage/emulated/0/b.mp4"])

        #expect(throws: ADBError.self) {
            try client.deleteItems(serial: "R5CT123456A", paths: ["/storage/emulated/0"])
        }
        #expect(throws: ADBError.self) {
            try client.deleteItems(serial: "R5CT123456A", paths: ["/sdcard"])
        }
        #expect(throws: ADBError.self) {
            try client.deleteItems(serial: "R5CT123456A", paths: ["/"])
        }

        #expect(server.recordedShellCommands.contains { $0.contains("mkdir -p") && $0.contains("'\\''") })
    }

    @Test func trackDevicesStream() async throws {
        let server = try MockADBServer()
        defer { server.stop() }
        let client = ADBSocketClient(port: server.port)

        var received: [[DeviceInfo]] = []
        for try await list in client.trackDevices() {
            received.append(list)
            break
        }
        #expect(received.first?.count == 1)
        #expect(received.first?.first?.serial == "R5CT123456A")
    }
}
