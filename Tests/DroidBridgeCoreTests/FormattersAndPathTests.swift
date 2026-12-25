import Testing
@testable import DroidBridgeCore

@Suite("Formatters & POSIX Paths")
struct FormattersAndPathTests {
    @Test func byteSizeSupportsLarge64BitValues() {
        #expect(DroidFormatters.byteSize(0) == "0 B")
        #expect(DroidFormatters.byteSize(512) == "512 B")
        #expect(DroidFormatters.byteSize(1_500) == "1.50 KB")
        #expect(DroidFormatters.byteSize(42_500_000) == "42.5 MB")
        // > 4 GB (would overflow 32-bit UInt32!)
        #expect(DroidFormatters.byteSize(12_800_000_000) == "12.8 GB")
        #expect(DroidFormatters.byteSize(256_000_000_000) == "256 GB")
        // > 1 TB
        #expect(DroidFormatters.byteSize(1_450_000_000_000) == "1.45 TB")
    }

    @Test func speedFormatting() {
        #expect(DroidFormatters.speed(0) == "0 MB/s")
        #expect(DroidFormatters.speed(500_000) == "500.0 KB/s")
        #expect(DroidFormatters.speed(245_300_000) == "245.3 MB/s")
        #expect(DroidFormatters.speed(1_250_000_000) == "1.25 GB/s")
    }

    @Test func etaFormatting() {
        #expect(DroidFormatters.eta(nil) == "Calculating…")
        #expect(DroidFormatters.eta(0.4) == "<1s")
        #expect(DroidFormatters.eta(18) == "18s")
        #expect(DroidFormatters.eta(198) == "3m 18s")
        #expect(DroidFormatters.eta(3840) == "1h 04m")
    }

    @Test func posixPathNormalizationAndJoining() {
        #expect(POSIXPath.normalize("/storage/emulated//0/DCIM/./Camera/..") == "/storage/emulated/0/DCIM")
        #expect(POSIXPath.normalize("///") == "/")
        #expect(POSIXPath.join("/storage/emulated/0", "Download") == "/storage/emulated/0/Download")
        #expect(POSIXPath.join("/", "sdcard") == "/sdcard")
        #expect(POSIXPath.parent(of: "/storage/emulated/0/DCIM") == "/storage/emulated/0")
        #expect(POSIXPath.parent(of: "/sdcard") == "/")
        #expect(POSIXPath.lastComponent(of: "/storage/emulated/0/My Movie 4K 🎬.mkv") == "My Movie 4K 🎬.mkv")
    }

    @Test func breadcrumbsWithAndroidRootPrefix() {
        let crumbs = POSIXPath.breadcrumbs(
            for: "/storage/emulated/0/DCIM/Camera",
            rootLabel: "Internal Storage",
            rootPrefix: "/storage/emulated/0"
        )
        #expect(crumbs.count == 3)
        #expect(crumbs[0].title == "Internal Storage")
        #expect(crumbs[0].path == "/storage/emulated/0")
        #expect(crumbs[1].title == "DCIM")
        #expect(crumbs[2].path == "/storage/emulated/0/DCIM/Camera")
    }

    @Test func shellQuotingHandlesSpecialCharacters() {
        #expect(POSIXPath.shellQuote("simple.mp4") == "'simple.mp4'")
        #expect(POSIXPath.shellQuote("it's a $file `id` & movie.mkv") == "'it'\\''s a $file `id` & movie.mkv'")
        #expect(POSIXPath.shellQuote("") == "''")
    }

    @Test func fileNameValidation() {
        #expect(POSIXPath.validateFileName("") != nil)
        #expect(POSIXPath.validateFileName("..") != nil)
        #expect(POSIXPath.validateFileName("foo/bar") != nil)
        #expect(POSIXPath.validateFileName("Vacation 2026 🎥.mp4") == nil)
    }

    @Test func uniqueNameGeneration() {
        let existing: Set<String> = ["movie.mp4", "movie (1).mp4", "Photos"]
        #expect(POSIXPath.uniqueName(for: "movie.mp4", existingNames: existing, isDirectory: false) == "movie (2).mp4")
        #expect(POSIXPath.uniqueName(for: "Photos", existingNames: existing, isDirectory: true) == "Photos (1)")
        #expect(POSIXPath.uniqueName(for: "other.txt", existingNames: existing, isDirectory: false) == "other.txt")
    }

    @Test func sortingKeepsFoldersFirst() {
        let items = [
            FileItem(path: "/z.txt", name: "z.txt", isDirectory: false, size: 100, location: .android),
            FileItem(path: "/a", name: "a", isDirectory: true, size: 0, location: .android),
            FileItem(path: "/b.mp4", name: "b.mp4", isDirectory: false, size: 5_000_000_000, location: .android),
            FileItem(path: "/m", name: "m", isDirectory: true, size: 0, location: .android)
        ]
        let byName = items.sortedItems(by: .name, ascending: true)
        #expect(byName.map(\.name) == ["a", "m", "b.mp4", "z.txt"])

        let bySizeDesc = items.sortedItems(by: .size, ascending: false)
        #expect(bySizeDesc.map(\.name) == ["m", "a", "b.mp4", "z.txt"])
    }
}
