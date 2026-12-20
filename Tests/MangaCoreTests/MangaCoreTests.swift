import XCTest
@testable import MangaCore

final class ZipWriterTests: XCTestCase {
    func testCRC32KnownValue() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
    }

    func testArchiveIsReadableByUnzip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("test.cbz")

        let writer = try ZipWriter(url: url)
        try writer.add(name: "0001.jpg", contents: Data(repeating: 7, count: 1000))
        try writer.add(name: "0002.jpg", contents: Data("ciao".utf8))
        try writer.add(name: "ComicInfo.xml", contents: Data("<ComicInfo/>".utf8))
        try writer.finish()

        XCTAssertThrowsError(try writer.add(name: "x", contents: Data()))

        let unzip = URL(fileURLWithPath: "/usr/bin/unzip")
        guard FileManager.default.isExecutableFile(atPath: unzip.path) else { return }
        let process = Process()
        process.executableURL = unzip
        process.arguments = ["-tq", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let extract = Process()
        extract.executableURL = unzip
        extract.arguments = ["-q", url.path, "-d", dir.appendingPathComponent("out").path]
        try extract.run()
        extract.waitUntilExit()
        let text = try String(contentsOf: dir.appendingPathComponent("out/0002.jpg"), encoding: .utf8)
        XCTAssertEqual(text, "ciao")
    }

    func testDuplicateNamesAreRejected() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try ZipWriter(url: url)
        try writer.add(name: "a", contents: Data())
        XCTAssertThrowsError(try writer.add(name: "a", contents: Data()))
    }
}

final class TextBlockGrouperTests: XCTestCase {
    func testStackedCentredLinesFormOneBlock() {
        let lines = [
            TextLine(text: "I CAN'T BELIEVE", rect: CGRect(x: 100, y: 100, width: 160, height: 20)),
            TextLine(text: "YOU DID", rect: CGRect(x: 140, y: 124, width: 80, height: 20)),
            TextLine(text: "THAT!", rect: CGRect(x: 150, y: 148, width: 60, height: 20))
        ]
        let blocks = TextBlockGrouper.group(lines)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].text, "I CAN'T BELIEVE YOU DID THAT!")
        XCTAssertEqual(blocks[0].rect, CGRect(x: 100, y: 100, width: 160, height: 68))
    }

    func testDistantBalloonsStaySeparate() {
        let lines = [
            TextLine(text: "HELLO", rect: CGRect(x: 100, y: 100, width: 80, height: 20)),
            TextLine(text: "GOODBYE", rect: CGRect(x: 500, y: 100, width: 90, height: 20)),
            TextLine(text: "LATER", rect: CGRect(x: 100, y: 400, width: 80, height: 20))
        ]
        let blocks = TextBlockGrouper.group(lines)
        XCTAssertEqual(blocks.count, 3)
        // Same band: right one first (manga order), then the lower one.
        XCTAssertEqual(blocks.map(\.text), ["GOODBYE", "HELLO", "LATER"])
    }

    func testNoiseIsDropped() {
        let lines = [
            TextLine(text: "!!", rect: CGRect(x: 0, y: 0, width: 10, height: 10)),
            TextLine(text: "OK", rect: CGRect(x: 50, y: 50, width: 20, height: 10), confidence: 0.1)
        ]
        XCTAssertTrue(TextBlockGrouper.group(lines).isEmpty)
    }

    func testHyphenatedWordsAreMended() {
        XCTAssertEqual(TextBlockGrouper.joinLines(["THIS IS UNBELIEV-", "ABLE"]), "THIS IS UNBELIEVABLE")
        XCTAssertEqual(TextBlockGrouper.joinLines(["WAIT--", "STOP"]), "WAIT-- STOP")
    }
}

final class TranslationPromptTests: XCTestCase {
    func testUserPromptListsBlocksAndKeys() {
        let text = TranslationPrompt.user(blocks: ["HI", "BYE"], previous: [(source: "YES", translation: "Sì")])
        XCTAssertTrue(text.contains("1. HI"))
        XCTAssertTrue(text.contains("2. BYE"))
        XCTAssertTrue(text.contains("YES → Sì"))
        XCTAssertTrue(text.contains("\"1\", \"2\""))
    }

    func testParsesPlainObject() {
        let result = TranslationPrompt.parse(#"{"1": "Ciao", "2": " Addio "}"#, count: 2)
        XCTAssertEqual(result, ["Ciao", "Addio"])
    }

    func testParsesWrappedObjectAndThinking() {
        let content = "<think>hmm</think>Ecco: {\"translations\": {\"2\": \"B\", \"1\": \"A\"}}"
        XCTAssertEqual(TranslationPrompt.parse(content, count: 2), ["A", "B"])
    }

    func testParsesArray() {
        XCTAssertEqual(TranslationPrompt.parse(#"["A", {"text": "B"}]"#, count: 3), ["A", "B", nil])
    }

    func testGarbageGivesNils() {
        XCTAssertEqual(TranslationPrompt.parse("non so", count: 2), [nil, nil])
    }

    func testModelNames() {
        XCTAssertTrue(OllamaClient.sameModel("gemma3", "gemma3:latest"))
        XCTAssertFalse(OllamaClient.sameModel("qwen3:8b", "qwen3:14b"))
    }
}

final class ComicInfoTests: XCTestCase {
    func testXMLAndName() {
        let xml = ComicInfo.xml(title: "Tom & Jerry <1>", pageCount: 3, rightToLeft: true)
        XCTAssertTrue(xml.contains("<Title>Tom &amp; Jerry &lt;1&gt;</Title>"))
        XCTAssertTrue(xml.contains("<LanguageISO>it</LanguageISO>"))
        XCTAssertTrue(xml.contains("YesAndRightToLeft"))
        XCTAssertEqual(ComicInfo.outputName(for: "Vol 01.pdf"), "Vol 01 [ITA].cbz")
    }
}

final class RunningModelTests: XCTestCase {
    func testParsesPsResponse() {
        let json: [String: Any] = ["models": [
            ["name": "gemma4:12b-it-qat", "model": "gemma4:12b-it-qat", "size": 8_000_000_000,
             "size_vram": 7_500_000_000, "expires_at": "2026-12-20T19:10:05.123456789+01:00"],
            ["model": "qwen2.5vl:7b", "size": 6_000_000_000]
        ]]
        let models = OllamaClient.parseRunningModels(json)
        XCTAssertEqual(models.map(\.name), ["gemma4:12b-it-qat", "qwen2.5vl:7b"])
        XCTAssertEqual(models[0].size, 8_000_000_000)
        XCTAssertEqual(models[0].sizeVRAM, 7_500_000_000)
        XCTAssertNotNil(models[0].expiresAt)
        XCTAssertEqual(models[1].sizeVRAM, 0)
        XCTAssertNil(models[1].expiresAt)
    }

    func testEmptyOrInvalidPsResponse() {
        XCTAssertEqual(OllamaClient.parseRunningModels(["models": []] as [String: Any]), [])
        XCTAssertEqual(OllamaClient.parseRunningModels("nonsense"), [])
    }

    func testDates() {
        XCTAssertNotNil(OllamaClient.parseDate("2026-12-20T19:10:05Z"))
        XCTAssertNotNil(OllamaClient.parseDate("2026-12-20T19:10:05.5Z"))
        let nanos = OllamaClient.parseDate("2026-12-20T18:10:05.123456789Z")?.timeIntervalSince1970
        let millis = OllamaClient.parseDate("2026-12-20T19:10:05.123+01:00")?.timeIntervalSince1970
        XCTAssertNotNil(nanos)
        XCTAssertEqual(nanos ?? 0, millis ?? -1, accuracy: 0.001)
        XCTAssertNil(OllamaClient.parseDate("yesterday"))
    }
}

final class ProgressTests: XCTestCase {
    func testEstimatorAveragesRecentPages() {
        var estimator = ProgressEstimator(window: 3)
        XCTAssertNil(estimator.secondsPerPage)
        XCTAssertNil(estimator.remaining(pages: 10))
        for seconds in [100.0, 2, 4, 6] { estimator.record(seconds) }
        estimator.record(-1)
        estimator.record(.nan)
        XCTAssertEqual(estimator.samples, [2, 4, 6])
        XCTAssertEqual(estimator.secondsPerPage, 4)
        XCTAssertEqual(estimator.remaining(pages: 10), 40)
        XCTAssertEqual(estimator.remaining(pages: -3), 0)
    }

    func testDurationFormat() {
        XCTAssertEqual(ProgressEstimator.format(0), "0 s")
        XCTAssertEqual(ProgressEstimator.format(45.4), "45 s")
        XCTAssertEqual(ProgressEstimator.format(245), "4 min 5 s")
        XCTAssertEqual(ProgressEstimator.format(725), "12 min")
        XCTAssertEqual(ProgressEstimator.format(3900), "1 h 5 min")
    }

    func testStagesInOrder() {
        XCTAssertEqual(PipelineStage.allCases.map(\.title),
                       ["Rendering page", "Reading text", "Translating", "Lettering", "Saving"])
    }
}

final class ActivityLogTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!
    let date = Date(timeIntervalSince1970: 1_797_966_605) // 2026-12-22 19:10:05 UTC

    func testLine() {
        let entry = LogEntry(date: date, level: .warning, message: "Page 3: 1 balloon left in English")
        XCTAssertEqual(entry.line(timeZone: utc), "2026-12-22 19:10:05 [WARN] Page 3: 1 balloon left in English")
    }

    func testFileName() {
        XCTAssertEqual(LogFiles.fileName(title: "Vol 1: The/Start", date: date, timeZone: utc),
                       "Vol 1- The-Start 2026-12-22 19-10-05.log")
        XCTAssertEqual(LogFiles.fileName(title: "  ", date: date, timeZone: utc),
                       "Untitled 2026-12-22 19-10-05.log")
    }
}

final class TranslationScopeTests: XCTestCase {
    func testAllAndRange() {
        XCTAssertEqual(TranslationScope.all.pageIndices(pageCount: 3), [0, 1, 2])
        XCTAssertEqual(TranslationScope.range(first: 2, last: 4).pageIndices(pageCount: 10), [1, 2, 3])
        XCTAssertEqual(TranslationScope.range(first: 9, last: 30).pageIndices(pageCount: 10), [8, 9])
        XCTAssertEqual(TranslationScope.range(first: 5, last: 2).pageIndices(pageCount: 10), [1, 2, 3, 4])
        XCTAssertEqual(TranslationScope.range(first: 20, last: 30).pageIndices(pageCount: 10), [])
        XCTAssertEqual(TranslationScope.all.pageIndices(pageCount: 0), [])
    }

    func testSampleSpreadsThroughTheBook() {
        XCTAssertEqual(TranslationScope.sample(percent: 20).pageIndices(pageCount: 10), [2, 7])
        XCTAssertEqual(TranslationScope.sample(percent: 10).pageIndices(pageCount: 200).count, 20)
        XCTAssertEqual(TranslationScope.sample(percent: 10).pageIndices(pageCount: 200).first, 5)
        XCTAssertEqual(TranslationScope.sample(percent: 5).pageIndices(pageCount: 3), [1])
        XCTAssertEqual(TranslationScope.sample(percent: 100).pageIndices(pageCount: 4), [0, 1, 2, 3])
        XCTAssertEqual(TranslationScope.sample(percent: 500).pageIndices(pageCount: 4), [0, 1, 2, 3])
        let pages = TranslationScope.sample(percent: 33).pageIndices(pageCount: 7)
        XCTAssertEqual(pages, pages.sorted())
        XCTAssertEqual(Set(pages).count, pages.count)
    }

    func testLabelsAndNames() {
        XCTAssertFalse(TranslationScope.all.isPartial)
        XCTAssertTrue(TranslationScope.sample(percent: 10).isPartial)
        XCTAssertEqual(TranslationScope.sample(percent: 0).label, "Sample 1%")
        XCTAssertEqual(TranslationScope.range(first: 25, last: 10).label, "Pages 10–25")
        XCTAssertEqual(ComicInfo.partialName(for: "Vol 01.pdf", scope: .sample(percent: 10), model: "gemma4:12b-it-qat"),
                       "Vol 01 [ITA sample 10% gemma4-12b-it-qat].cbz")
        XCTAssertEqual(ComicInfo.partialName(for: "Vol 01.pdf", scope: .range(first: 10, last: 25), model: "user/model:q4"),
                       "Vol 01 [ITA p10-25 user-model-q4].cbz")
    }
}
