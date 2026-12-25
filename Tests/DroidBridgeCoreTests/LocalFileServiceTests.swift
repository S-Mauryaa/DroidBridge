import Foundation
import Testing
@testable import DroidBridgeCore

@Suite("Local File Service")
struct LocalFileServiceTests {
    @Test func createListRenameSizeAndDelete() throws {
        let service = LocalFileService()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DroidBridgeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let folder = tempDir.appendingPathComponent("SampleFolder").path
        try service.createDirectory(at: folder)

        let fileA = tempDir.appendingPathComponent("SampleFolder/alpha.bin")
        let dataA = Data(repeating: 0xAB, count: 1024 * 64)
        try dataA.write(to: fileA)

        let hidden = tempDir.appendingPathComponent(".hidden")
        try Data("secret".utf8).write(to: hidden)

        let listing = try service.listDirectory(at: tempDir.path)
        #expect(listing.count == 2)
        #expect(listing.contains { $0.name == "SampleFolder" && $0.isDirectory })
        #expect(listing.contains { $0.name == ".hidden" && $0.isHidden })

        #expect(service.computeSize(of: folder, isDirectory: true) == UInt64(dataA.count))

        let renamed = tempDir.appendingPathComponent("RenamedFolder").path
        try service.renameItem(from: folder, to: renamed)
        #expect(service.itemExists(at: renamed))

        try service.deleteItemsPermanently(paths: [renamed])
        #expect(!service.itemExists(at: renamed))
    }
}
