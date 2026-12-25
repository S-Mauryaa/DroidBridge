import Testing
@testable import DroidBridgeCore

@Suite("ADB Progress Parser")
struct ProgressParserTests {
    @Test func parsesPercentageAndFile() throws {
        let update = try #require(ADBProgressParser.parse(line: "[ 42%] /storage/emulated/0/Movies/4K_Clip.mp4"))
        #expect(abs((update.percentage ?? -1) - 0.42) < 0.001)
        #expect(update.currentFile == "4K_Clip.mp4")
        #expect(update.isSummary == false)
    }

    @Test func parsesByteRatioProgress() throws {
        let update = try #require(ADBProgressParser.parse(line: "[ 50%] /sdcard/Download/archive.tar: 6442450944/12884901888"))
        #expect(update.bytesTransferred == 6_442_450_944)
        #expect(update.totalBytes == 12_884_901_888)
        #expect(abs((update.percentage ?? -1) - 0.5) < 0.001)
        #expect(update.currentFile == "archive.tar")
    }

    @Test func parsesSummaryLineMBps() throws {
        let line = "/Users/dev/movie.mkv: 1 file pushed, 0 skipped. 284.6 MB/s (12884901888 bytes in 43.182s)"
        let update = try #require(ADBProgressParser.parse(line: line))
        #expect(update.isSummary == true)
        #expect(abs((update.summaryRateMBps ?? 0) - 284.6) < 0.01)
        #expect(update.summaryBytes == 12_884_901_888)
        #expect(abs((update.summarySeconds ?? 0) - 43.182) < 0.001)
    }

    @Test func parsesSummaryLineGBps() throws {
        let line = "/sdcard/huge.iso: 1 file pulled, 0 skipped. 1.12 GB/s (50000000000 bytes in 44.64s)"
        let update = try #require(ADBProgressParser.parse(line: line))
        #expect(abs((update.summaryRateMBps ?? 0) - 1120.0) < 0.1)
    }

    @Test func splitLinesHandlesCarriageReturns() {
        var buffer = ""
        let l1 = ADBProgressParser.splitLines(buffer: &buffer, newChunk: "[ 10%] /a.bin\r[ 20%] /a.bin\r[ 3")
        #expect(l1 == ["[ 10%] /a.bin", "[ 20%] /a.bin"])
        #expect(buffer == "[ 3")
        let l2 = ADBProgressParser.splitLines(buffer: &buffer, newChunk: "0%] /a.bin\n")
        #expect(l2 == ["[ 30%] /a.bin"])
        #expect(buffer == "")
    }

    @Test func stripsANSIEscapeCodes() throws {
        let raw = "\u{001B}[K[ 88%] /sdcard/test.mp4"
        let update = try #require(ADBProgressParser.parse(line: raw))
        #expect(abs((update.percentage ?? -1) - 0.88) < 0.001)
    }
}
