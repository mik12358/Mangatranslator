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

final class LanguageTests: XCTestCase {
    func testTable() {
        XCTAssertEqual(Language.with(code: "IT"), .italian)
        XCTAssertEqual(Language.with(code: "zh-Hans")?.isoCode, "zh")
        XCTAssertNil(Language.with(code: "xx"))
        XCTAssertEqual(Set(Language.all.map(\.code)).count, Language.all.count)
        XCTAssertEqual(Set(Language.all.map(\.fileCode)).count, Language.all.count)
        XCTAssertFalse(Language.targets.contains { $0.rightToLeft })
        XCTAssertTrue(Language.targets.contains(.italian))
        XCTAssertTrue(Language.with(code: "ja")?.experimentalSource ?? false)
        XCTAssertFalse(Language.english.experimentalSource)
    }

    func testSourcesFollowWhatVisionReads() {
        let supported = ["en-US", "fr-FR", "it-IT", "zh-Hans", "ja-JP", "vi-VN", "ar-SA"]
        let codes = Language.sources(recognitionLanguages: supported).map(\.code)
        XCTAssertEqual(codes, ["en", "it", "fr", "vi", "ja", "zh-Hans"])
        XCTAssertEqual(Language.with(code: "vi")?.recognitionLanguages(supported: supported), ["vi-VN"])
        XCTAssertEqual(Language.english.recognitionLanguages(supported: supported), ["en-US"])
        XCTAssertEqual(Language.with(code: "zh-Hant")?.recognitionLanguages(supported: supported), [])
    }

    func testPromptNamesTheLanguages() {
        let french = Language.with(code: "fr")!
        let japanese = Language.with(code: "ja")!
        let enFr = TranslationPrompt.system(from: .english, to: french)
        XCTAssertTrue(enFr.contains("from English into French"))
        XCTAssertTrue(enFr.contains("all caps"))
        XCTAssertTrue(enFr.contains("French translation"))
        XCTAssertFalse(TranslationPrompt.system(from: japanese, to: .italian).contains("all caps"))
        XCTAssertEqual(TranslationPrompt.system, TranslationPrompt.system(from: .english, to: .italian))
    }

    func testNamesAndComicInfoUseTheTarget() {
        let french = Language.with(code: "fr")!
        XCTAssertEqual(ComicInfo.outputName(for: "Vol 01.pdf", target: french), "Vol 01 [FRA].cbz")
        XCTAssertEqual(ComicInfo.outputName(for: "Vol 01.pdf"), "Vol 01 [ITA].cbz")
        XCTAssertEqual(ComicInfo.partialName(for: "Vol 01.pdf", scope: .sample(percent: 5), model: "m", target: french),
                       "Vol 01 [FRA sample 5% m].cbz")
        XCTAssertTrue(ComicInfo.xml(title: "T", pageCount: 1, rightToLeft: false, language: french)
            .contains("<LanguageISO>fr</LanguageISO>"))
        XCTAssertFalse(ComicInfo.xml(title: "T", pageCount: 1, rightToLeft: false).contains("<Manga>"))
    }
}

final class VerticalTextTests: XCTestCase {
    func testColumnsSideBySideFormOneBlockReadRightToLeft() {
        let lines = [
            TextLine(text: "いい", rect: CGRect(x: 100, y: 100, width: 20, height: 80)),
            TextLine(text: "こんにちは", rect: CGRect(x: 126, y: 96, width: 20, height: 100)),
            TextLine(text: "遠い", rect: CGRect(x: 400, y: 100, width: 20, height: 80))
        ]
        let blocks = TextBlockGrouper.group(lines, joiner: "")
        XCTAssertEqual(blocks.count, 2)
        let pair = blocks.first { $0.lines.count == 2 }
        XCTAssertEqual(pair?.text, "こんにちはいい")
        XCTAssertEqual(pair?.vertical, true)
        XCTAssertEqual(pair?.lineHeight, 20)
    }

    func testVerticalAndHorizontalDoNotMix() {
        let lines = [
            TextLine(text: "縦書き", rect: CGRect(x: 100, y: 100, width: 20, height: 80)),
            TextLine(text: "HELLO", rect: CGRect(x: 60, y: 185, width: 100, height: 20))
        ]
        XCTAssertEqual(TextBlockGrouper.group(lines).count, 2)
    }

    func testJoinerWithoutSpaces() {
        XCTAssertEqual(TextBlockGrouper.joinLines(["ABC-", "DEF"], joiner: ""), "ABC-DEF")
    }
}

final class OllamaEndpointTests: XCTestCase {
    func testLoopbackVariants() {
        let urls = OllamaClient.loopbackVariants(of: URL(string: "http://localhost:11434")!)
        XCTAssertEqual(urls.map(\.absoluteString), ["http://127.0.0.1:11434", "http://[::1]:11434"])
        XCTAssertEqual(OllamaClient.loopbackVariants(of: URL(string: "http://127.0.0.1")!).count, 2)
        XCTAssertEqual(OllamaClient.loopbackVariants(of: URL(string: "http://192.168.1.5:11434")!), [])
    }

    func testLaunchdServices() {
        let output = """
        PID\tStatus\tLabel
        4067\t0\tcom.ollama.server
        -\t0\tcom.example.ollama.stopped
        7645\t0\tapplication.com.electron.ollama.30149197.30149225
        123\t0\tcom.apple.Finder
        """
        XCTAssertEqual(OllamaClient.launchdServices(fromLaunchctlList: output), ["com.ollama.server"])
    }
}

final class InterjectionTests: XCTestCase {
    func testSoundsAreRecognised() {
        for text in ["AUHH...", "HMM...", "UGH!", "HA HA HA", "HAHAHA!", "AAAHHH!!", "Huh?!", "Ngh...", "TSK",
                     "GAH!", "Hehehe", "AH... AH...", "OOF", "...WHA?"] {
            XCTAssertTrue(Interjection.isSoundOnly(text), text)
        }
    }

    func testWordsAreNot() {
        for text in ["NO!", "OH NO!", "OF COURSE", "HI!", "HE...", "WAIT!", "I SEE...", "AH, I GET IT",
                     "WHAT?!", "UNBELIEVABLE", "HEY", "OK", "ARE YOU OKAY?", "GAS"] {
            XCTAssertFalse(Interjection.isSoundOnly(text), text)
        }
    }

    func testOnlyEnglishIsChecked() {
        XCTAssertFalse(Interjection.isSoundOnly("AUHH...", sourceCode: "fr"))
        XCTAssertTrue(Interjection.isSoundOnly("AUHH...", sourceCode: "en"))
    }

    func testPromptMentionsSounds() {
        XCTAssertTrue(TranslationPrompt.system.contains("Sounds are not words"))
    }
}

final class PullProgressTests: XCTestCase {
    func testAddsUpLayers() {
        var progress = PullProgress()
        XCTAssertNil(progress.fraction)
        progress.apply(line: #"{"status":"pulling manifest"}"#)
        XCTAssertEqual(progress.status, "pulling manifest")
        progress.apply(line: #"{"status":"pulling aaa","digest":"sha256:aaa","total":3000000000,"completed":1000000000}"#)
        progress.apply(line: #"{"status":"pulling bbb","digest":"sha256:bbb","total":1000000000,"completed":0}"#)
        XCTAssertEqual(progress.totalBytes, 4_000_000_000)
        XCTAssertEqual(progress.fraction ?? 0, 0.25, accuracy: 0.0001)
        progress.apply(line: #"{"status":"pulling aaa","digest":"sha256:aaa","total":3000000000,"completed":500}"#)
        XCTAssertEqual(progress.completedBytes, 1_000_000_000, "progress never goes back")
        progress.apply(line: #"{"status":"pulling bbb","digest":"sha256:bbb","total":1000000000,"completed":1000000000}"#)
        progress.apply(line: #"{"status":"verifying sha256 digest"}"#)
        XCTAssertFalse(progress.isFinished)
        progress.apply(line: #"{"status":"success"}"#)
        XCTAssertTrue(progress.isFinished)
        XCTAssertNil(progress.error)
    }

    func testErrorsAndNoise() {
        var progress = PullProgress()
        XCTAssertFalse(progress.apply(line: "not json"))
        XCTAssertFalse(progress.apply(line: "   "))
        XCTAssertTrue(progress.apply(line: #"{"error":"pull model manifest: file does not exist"}"#))
        XCTAssertEqual(progress.error, "pull model manifest: file does not exist")
    }

    func testSizeText() {
        XCTAssertEqual(PullProgress.sizeText(completed: 3_100_000_000, total: 7_200_000_000), "3.1 of 7.2 GB")
        XCTAssertEqual(PullProgress.sizeText(completed: 120_000_000, total: 500_000_000), "120 of 500 MB")
    }
}

final class SystemStatsTests: XCTestCase {
    func testMemoryUsed() {
        XCTAssertEqual(SystemStats.memoryUsed(internalPages: 100, purgeablePages: 20, wiredPages: 30,
                                              compressedPages: 10, pageSize: 16384), 120 * 16384)
        XCTAssertEqual(SystemStats.memoryUsed(internalPages: 5, purgeablePages: 20, wiredPages: 0,
                                              compressedPages: 0, pageSize: 4096), 0)
    }

    func testCPUUsage() {
        let a = SystemStats.CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let b = SystemStats.CPUTicks(user: 160, system: 70, idle: 870, nice: 0)
        XCTAssertEqual(SystemStats.cpuUsage(from: a, to: b) ?? -1, 0.8, accuracy: 0.0001)
        XCTAssertNil(SystemStats.cpuUsage(from: b, to: a))
        XCTAssertNil(SystemStats.cpuUsage(from: a, to: a))
    }
}

final class ExternalTranslationTests: XCTestCase {
    let pages = [
        ExternalTranslation.Page(pageNumber: 12, balloons: [
            .init(id: BalloonID.make(page: 12, index: 1), text: "I CAN'T BELIEVE IT!", maxCharacters: 40),
            .init(id: BalloonID.make(page: 12, index: 2), text: "AUHH...", isSound: true)
        ]),
        ExternalTranslation.Page(pageNumber: 13, balloons: [
            .init(id: BalloonID.make(page: 13, index: 1), text: "KENJI, WAIT!")
        ])
    ]

    func testBalloonIDs() {
        XCTAssertEqual(BalloonID.make(page: 12, index: 3), "p012-b03")
        XCTAssertEqual(BalloonID.make(page: 1234, index: 105), "p1234-b105")
        XCTAssertEqual(BalloonID.canonical("P12-B3"), "p012-b03")
        XCTAssertEqual(BalloonID.canonical(" p012-b03 "), "p012-b03")
        XCTAssertNil(BalloonID.canonical("p0-b1"))
        XCTAssertNil(BalloonID.canonical("page12"))
        XCTAssertNil(BalloonID.canonical("p12b3"))
    }

    func testMarkdownHasInstructionsIDsAndMarks() {
        let text = ExternalTranslation.markdown(title: "Vol 1", bookKey: "abc", source: .english, target: .italian,
                                                pages: pages, glossary: ["KENJI"], part: 1, parts: 2)
        XCTAssertTrue(text.contains("# Translation request: Vol 1 (part 1 of 2)"))
        XCTAssertTrue(text.contains("book=abc part=1/2 source=en target=it"))
        XCTAssertTrue(text.contains("from English into Italian"))
        XCTAssertTrue(text.contains("[p012-b01] I CAN'T BELIEVE IT! {max 40}"))
        XCTAssertTrue(text.contains("[p012-b02] AUHH... {keep}"))
        XCTAssertTrue(text.contains("[p013-b01] KENJI, WAIT!\n"))
        XCTAssertTrue(text.contains("- KENJI → keep"))
        XCTAssertTrue(text.contains("### Page 13"))
        XCTAssertFalse(ExternalTranslation.markdown(title: "T", bookKey: "k", source: .english, target: .italian,
                                                    pages: pages, glossary: nil).contains("## Glossary"))
    }

    func testReplyParsingIsTolerant() {
        let reply = """
        Here is the translation:

        ```
        [p012-b01] Non ci posso credere! {max 40}
        [p012-b02] AUHH... {keep}
        - [P13-B1]: “Kenji, aspetta!”
        [p099-b01]
        [p014-b01] **Prima versione**
        [p014-b01] Seconda versione
        [not-an-id] ignored
        ```
        Let me know if you need anything else.
        """
        let parsed = ExternalTranslation.parseReply(reply)
        XCTAssertEqual(parsed["p012-b01"], "Non ci posso credere!")
        XCTAssertEqual(parsed["p012-b02"], "AUHH...")
        XCTAssertEqual(parsed["p013-b01"], "Kenji, aspetta!")
        XCTAssertEqual(parsed["p014-b01"], "Seconda versione")
        XCTAssertNil(parsed["p099-b01"])
        XCTAssertEqual(parsed.count, 4)
    }

    func testMarkdownRoundTrip() {
        let text = ExternalTranslation.markdown(title: "T", bookKey: "k", source: .english, target: .italian,
                                                pages: pages, glossary: nil)
        // The export itself parses back to its own source text, marks removed.
        let parsed = ExternalTranslation.parseReply(text)
        XCTAssertEqual(parsed["p012-b01"], "I CAN'T BELIEVE IT!")
        XCTAssertEqual(parsed["p012-b02"], "AUHH...")
        XCTAssertNil(parsed["p012-b03"], "the example line in the instructions must not count")
    }

    func testPartsAndLength() {
        XCTAssertEqual(ExternalTranslation.parts(Array(1...5), every: 2), [[1, 2], [3, 4], [5]])
        XCTAssertEqual(ExternalTranslation.parts(Array(1...5), every: nil), [[1, 2, 3, 4, 5]])
        XCTAssertEqual(ExternalTranslation.parts([Int](), every: 3), [])
        let small = ExternalTranslation.maxCharacters(width: 120, height: 40, lineHeight: 20)
        let large = ExternalTranslation.maxCharacters(width: 300, height: 120, lineHeight: 20)
        XCTAssertGreaterThanOrEqual(small, 10)
        XCTAssertGreaterThan(large, small)
        XCTAssertEqual(large % 5, 0)
    }

    func testGlossaryCandidates() {
        let texts = ["KENJI, WAIT!", "WHERE IS KENJI?", "THE MUSASHI SCHOOL", "MUSASHI WILL COME", "HUH?", "HUH!",
                     "I KNOW THAT", "THAT IS IT"]
        XCTAssertEqual(ExternalTranslation.glossaryCandidates(texts), ["KENJI", "MUSASHI"])
    }
}

final class RecordTests: XCTestCase {
    func testBalloonRecordRoundTrip() throws {
        let block = TextBlock(lines: [TextLine(text: "HI", rect: CGRect(x: 1, y: 2, width: 30, height: 10))],
                              rect: CGRect(x: 1, y: 2, width: 30, height: 10), text: "HI", lineHeight: 10)
        let record = BalloonRecord(id: "p001-b01", block: block, translation: "Ciao", kind: .translated, maxCharacters: 20)
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(BalloonRecord.self, from: data)
        XCTAssertEqual(decoded, record)
        XCTAssertEqual(decoded.block.rect, block.rect)
        XCTAssertEqual(decoded.block.lines.first?.rect, block.lines.first?.rect)
        XCTAssertEqual(decoded.block.text, "HI")
    }

    func testResumeState() throws {
        var state = ResumeState(fingerprint: StableHash.fingerprint(["gemma", "en", "it"]))
        let page = PageRecord(pageNumber: 3, file: "0003.jpg", width: 100, height: 140, pointWidth: 500,
                              pointHeight: 700, seconds: 4, balloons: [])
        state.add(page)
        state.add(PageRecord(pageNumber: 1, file: "0001.jpg", width: 100, height: 140, pointWidth: 500,
                             pointHeight: 700, seconds: 4, balloons: []))
        state.add(page)
        XCTAssertEqual(state.pages.map(\.pageNumber), [1, 3])
        XCTAssertEqual(state.record(for: 3)?.file, "0003.jpg")
        XCTAssertNil(state.record(for: 2))
        let decoded = try JSONDecoder().decode(ResumeState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded, state)
    }

    func testStableHashes() {
        XCTAssertEqual(StableHash.hex(""), "cbf29ce484222325")
        XCTAssertEqual(StableHash.hex("a"), "af63dc4c8601ec8c")
        let date = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(StableHash.bookKey(path: "/a.pdf", size: 10, modified: date),
                       StableHash.bookKey(path: "/a.pdf", size: 10, modified: date))
        XCTAssertNotEqual(StableHash.bookKey(path: "/a.pdf", size: 10, modified: date),
                          StableHash.bookKey(path: "/a.pdf", size: 11, modified: date))
        XCTAssertNotEqual(StableHash.fingerprint(["ab", "c"]), StableHash.fingerprint(["a", "bc"]))
    }

    func testPdfNames() {
        XCTAssertEqual(ComicInfo.outputName(for: "Vol 01.pdf", fileExtension: "pdf"), "Vol 01 [ITA].pdf")
        XCTAssertEqual(ComicInfo.partialName(for: "Vol 01.pdf", scope: .sample(percent: 10), model: "external",
                                             fileExtension: "pdf"), "Vol 01 [ITA sample 10% external].pdf")
    }
}

final class ReplyFileTests: XCTestCase {
    func testRequestAsksForAFileWithHeaderNotesAndConsistency() {
        let pages = [ExternalTranslation.Page(pageNumber: 1, balloons: [.init(id: "p001-b01", text: "HEY")])]
        let text = ExternalTranslation.markdown(title: "Vagabond 20", bookKey: "00ff", source: .english, target: .italian,
                                                pages: pages, glossary: nil, part: 2, parts: 3,
                                                seriesNotes: "## Characters\nMusashi: male, rough")
        XCTAssertTrue(text.contains("`Vagabond 20 [ITA reply] part 2 of 3.md`"))
        XCTAssertTrue(text.contains("<!-- mangatranslator reply book=00ff part=2/3 -->"))
        XCTAssertTrue(text.contains("## Consistency"))
        XCTAssertTrue(text.contains("Forms of address"))
        XCTAssertTrue(text.contains("This is part 2 of 3"))
        XCTAssertTrue(text.contains("## Notes from earlier volumes"))
        XCTAssertTrue(text.contains("### Characters"), "headings of the notes are demoted")
        XCTAssertTrue(text.contains("Musashi: male, rough"))
        XCTAssertEqual(ExternalTranslation.parseReply(text), ["p001-b01": "HEY"])
    }

    func testReplyInfo() {
        let reply = "<!-- mangatranslator reply book=00ff12 part=2/3 -->\n## Notes\n[p001-b01] Ehi"
        XCTAssertEqual(ExternalTranslation.replyInfo(reply),
                       ExternalTranslation.ReplyInfo(bookKey: "00ff12", part: 2, parts: 3))
        let copiedRequest = "<!-- mangatranslator book=abc part=1/1 source=en target=it -->"
        XCTAssertEqual(ExternalTranslation.replyInfo(copiedRequest)?.bookKey, "abc")
        XCTAssertNil(ExternalTranslation.replyInfo("[p001-b01] Ehi"))
    }

    func testNotesAreReadUntilTheTranslation() {
        let reply = """
        <!-- mangatranslator reply book=ab part=1/1 -->
        # Vagabond 20

        ## Notes
        - Musashi: male; gives "tu" to Kojiro.
        - Kojiro: male, deaf.

        ## Translation
        [p001-b01] Ehi
        """
        XCTAssertEqual(ExternalTranslation.notes(fromReply: reply),
                       "- Musashi: male; gives \"tu\" to Kojiro.\n- Kojiro: male, deaf.")
        XCTAssertNil(ExternalTranslation.notes(fromReply: "[p001-b01] Ehi"))
        let noHeading = "## Notes\n- A: male\n[p001-b01] Ciao"
        XCTAssertEqual(ExternalTranslation.notes(fromReply: noHeading), "- A: male")
    }

    func testReplyFileName() {
        XCTAssertEqual(ExternalTranslation.replyFileName(title: "Vol 1: Start", target: .italian),
                       "Vol 1- Start [ITA reply].md")
    }

    func testHufIsASound() {
        XCTAssertTrue(Interjection.isSoundOnly("HUF..."))
        XCTAssertTrue(Interjection.isSoundOnly("HUFF HUFF"))
        XCTAssertTrue(TranslationPrompt.system.contains("form of address"))
    }
}

final class SplitReplyTests: XCTestCase {
    func testMergeAddsAndReplaces() {
        let first = ["p001-b01": "Ciao", "p001-b02": "Vai"]
        let second = ["p001-b02": "Vai!", "p002-b01": "Fermo"]
        let merged = ExternalTranslation.merge(first, with: second)
        XCTAssertEqual(merged.lines, ["p001-b01": "Ciao", "p001-b02": "Vai!", "p002-b01": "Fermo"])
        XCTAssertEqual(merged.added, 1)
        XCTAssertEqual(merged.replaced, 1)
        XCTAssertEqual(ExternalTranslation.merge(first, with: first).replaced, 0)
    }

    func testCoverage() {
        let wanted: Set = ["a", "b", "c", "d"]
        let half = ExternalTranslation.coverage(wanted: wanted, replies: ["a": "1", "b": "2", "z": "9"])
        XCTAssertEqual(half.found, 2)
        XCTAssertEqual(half.missing, 2)
        XCTAssertFalse(half.isComplete)
        XCTAssertTrue(half.isNearlyComplete, "up to 3 missing balloons are accepted")
        let big = ExternalTranslation.Coverage(found: 760, wanted: 805)
        XCTAssertFalse(big.isNearlyComplete)
        XCTAssertTrue(ExternalTranslation.Coverage(found: 770, wanted: 805).isNearlyComplete)
        XCTAssertTrue(ExternalTranslation.Coverage(found: 805, wanted: 805).isComplete)
    }

    func testFileNames() {
        let title = "[Meganebuk] Vagabond Volume 20 (Eng)"
        XCTAssertTrue(ExternalTranslation.fileNameMatches("[Meganebuk] Vagabond Volume 20 (Eng) [ITA reply].md",
                                                          title: title, target: .italian))
        XCTAssertTrue(ExternalTranslation.fileNameMatches("Meganebuk_Vagabond_Volume_20_Eng_ITA_reply - continued 2.md",
                                                          title: title, target: .italian))
        XCTAssertFalse(ExternalTranslation.fileNameMatches("Vagabond Volume 21 [ITA reply].md",
                                                           title: title, target: .italian))
        XCTAssertFalse(ExternalTranslation.fileNameMatches("notes.md", title: "", target: .italian))
    }

    func testOverlapAndSplitInstructions() {
        XCTAssertEqual(ExternalTranslation.overlap(replyIDs: ["a", "b", "c", "d"], bookIDs: ["a", "b", "c"]), 0.75)
        XCTAssertEqual(ExternalTranslation.overlap(replyIDs: [], bookIDs: ["a"]), 0)
        let pages = [ExternalTranslation.Page(pageNumber: 1, balloons: [.init(id: "p001-b01", text: "HEY")])]
        let text = ExternalTranslation.markdown(title: "Vol 1", bookKey: "ab", source: .english, target: .italian,
                                                pages: pages, glossary: nil)
        XCTAssertTrue(text.contains("`Vol 1 [ITA reply] - continued 2.md`"))
        XCTAssertTrue(text.contains("Every file starts with the same first line"))
    }
}

final class SavedListTests: XCTestCase {
    func testRoundTrip() throws {
        let list = SavedList(books: [
            SavedBook(path: "/a.pdf", scope: .all, state: .done, outputPath: "/a [ITA].cbz"),
            SavedBook(path: "/b.pdf", scope: .range(first: 3, last: 9), state: .exported, outputPath: "/exports"),
            SavedBook(path: "/c.pdf", scope: .sample(percent: 10), state: .failed, message: "boom")
        ])
        let decoded = try JSONDecoder().decode(SavedList.self, from: JSONEncoder().encode(list))
        XCTAssertEqual(decoded, list)
    }

    func testMatchBook() {
        let vol20 = ExportCandidate(bookKey: "a20", title: "Vagabond 20", target: .italian,
                                    ids: ["p001-b01", "p001-b02", "p002-b01"])
        let vol21 = ExportCandidate(bookKey: "a21", title: "Vagabond 21", target: .italian,
                                    ids: ["p001-b01", "p005-b01"])
        let candidates = [vol20, vol21]
        // Header line.
        XCTAssertEqual(ExternalTranslation.matchBook(
            fileName: "x.md", text: "<!-- mangatranslator reply book=a21 part=1/1 -->\n[p001-b01] Ciao",
            candidates: candidates), "a21")
        // File name.
        XCTAssertEqual(ExternalTranslation.matchBook(
            fileName: "Vagabond_20_ITA_reply - continued 2.md", text: "[p001-b01] Ciao", candidates: candidates), "a20")
        // Balloon IDs only.
        XCTAssertEqual(ExternalTranslation.matchBook(
            fileName: "reply.md", text: "[p001-b02] A\n[p002-b01] B", candidates: candidates), "a20")
        // Ambiguous: both books have p001-b01.
        XCTAssertNil(ExternalTranslation.matchBook(fileName: "reply.md", text: "[p001-b01] A", candidates: candidates))
        // Unknown header falls back to the other rules.
        XCTAssertEqual(ExternalTranslation.matchBook(
            fileName: "reply.md", text: "<!-- mangatranslator reply book=ff -->\n[p005-b01] A", candidates: candidates), "a21")
    }
}

final class ExportManifestFilesTests: XCTestCase {
    private func manifest() -> ExportManifest {
        let block = TextBlock(lines: [TextLine(text: "HI", rect: CGRect(x: 1, y: 2, width: 30, height: 10))],
                              rect: CGRect(x: 1, y: 2, width: 30, height: 10), text: "HI", lineHeight: 10)
        let page = ExportPage(pageNumber: 1, width: 100, height: 150, balloons: [
            BalloonRecord(id: "p001-b01", block: block, kind: .translated),
            BalloonRecord(id: "p001-b02", block: block, kind: .sound)
        ])
        return ExportManifest(bookKey: "k", title: "Vagabond 20", pdfPath: "/v.pdf", sourceCode: "en",
                              targetCode: "it", scopeLabel: "All pages", longSide: 2000, pages: [page],
                              created: Date(timeIntervalSince1970: 0))
    }

    func testOldManifestsStillDecode() throws {
        let old = manifest()
        let data = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("exportFiles"))
        XCTAssertNil(try JSONDecoder().decode(ExportManifest.self, from: data).exportFiles)

        var new = old
        new.exportFiles = ["/Exports/Vagabond 20.md"]
        XCTAssertEqual(try JSONDecoder().decode(ExportManifest.self, from: JSONEncoder().encode(new)), new)
    }

    func testIDsAndCandidate() {
        let m = manifest()
        XCTAssertEqual(m.wantedIDs, ["p001-b01"])
        XCTAssertEqual(m.allIDs, ["p001-b01", "p001-b02"])
        XCTAssertEqual(m.candidate.target, .italian)
        XCTAssertEqual(m.candidate.ids, m.allIDs)
    }
}

final class KeepListTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(KeepList.normalize("Hah... hah!"), "HAH HAH")
        XCTAssertEqual(KeepList.normalize("Musashi-dono!"), "MUSASHI-DONO")
        XCTAssertEqual(KeepList.normalize("-san"), "-SAN")
        XCTAssertEqual(KeepList.normalize("WAIT-- WHAT?"), "WAIT WHAT")
        XCTAssertEqual(KeepList.normalize("I'M HERE"), "IM HERE")
        XCTAssertEqual(KeepList.normalize("...!"), "")
    }

    func testDecisionAndKeptWords() {
        var list = KeepList()
        list.add("HUF", kind: .sound)
        list.add("Musashi", kind: .name)
        list.add("-dono", kind: .honorific)
        list.add("OI", kind: .other, keep: false)
        XCTAssertEqual(list.decision(forBalloon: "Huf!"), true)
        XCTAssertEqual(list.decision(forBalloon: "OI!!"), false)
        XCTAssertNil(list.decision(forBalloon: "HELLO"))
        XCTAssertEqual(list.keptWords(in: ["WHERE IS MUSASHI?", "KOJIRO-DONO, WAIT!"]), ["Musashi", "-dono"])
        XCTAssertEqual(list.keptWords(in: ["MUSASHIS HOUSE"]), [])
        XCTAssertEqual(list.keptWords(in: ["HUF"]), [], "sounds are not words to keep inside sentences")
    }

    func testMergeKeepsUserDecisions() {
        var list = KeepList()
        list.add("Kojiro", kind: .name, keep: false)
        let found = [
            KeepTerm(term: "KOJIRO", kind: .name, keep: true, origin: .model, count: 7, example: "KOJIRO!"),
            KeepTerm(term: "HUF", kind: .sound, keep: true, origin: .rule, count: 3)
        ]
        XCTAssertEqual(list.merge(found), 1)
        XCTAssertEqual(list.term("KOJIRO")?.keep, false)
        XCTAssertEqual(list.term("KOJIRO")?.count, 7)
        XCTAssertEqual(list.term("KOJIRO")?.origin, .user)

        // The model's choice replaces the rule's, not the other way round.
        list.merge([KeepTerm(term: "HUF", kind: .other, keep: false, origin: .model, count: 3)])
        XCTAssertEqual(list.term("HUF")?.keep, false)
        list.merge([KeepTerm(term: "HUF", kind: .sound, keep: true, origin: .rule, count: 4)])
        XCTAssertEqual(list.term("HUF")?.keep, false)
        XCTAssertEqual(list.term("HUF")?.count, 4)
    }

    func testDigestChangesWithDecisions() {
        var list = KeepList()
        list.add("Musashi", kind: .name)
        let before = list.digest
        list.setKeep(false, for: "MUSASHI")
        XCTAssertNotEqual(list.digest, before)
    }

    func testRoundTrip() throws {
        var list = KeepList()
        list.add("Musashi", kind: .name)
        XCTAssertEqual(try JSONDecoder().decode(KeepList.self, from: JSONEncoder().encode(list)), list)
    }

    func testCandidates() {
        let texts = ["HUF!", "HUF", "MUSASHI-DONO, PLEASE.", "MUSASHI!", "WHERE IS MUSASHI?", "HA HA HA", "THE SEA."]
        let found = KeepCandidates.collect(texts, sourceCode: "en")
        let huf = found.first { $0.id == "HUF" }
        XCTAssertEqual(huf?.kind, .sound)
        XCTAssertEqual(huf?.count, 2)
        XCTAssertEqual(huf?.keep, true)
        XCTAssertEqual(found.first { $0.id == "-DONO" }?.kind, .honorific)
        let musashi = found.first { $0.id == "MUSASHI" }
        XCTAssertEqual(musashi?.kind, .name)
        XCTAssertEqual(musashi?.keep, false, "names wait for the model or the user")
        XCTAssertNil(found.first { $0.id == "SEA" })
        XCTAssertEqual(found.first?.kind, .sound)
    }

    func testPromptAndParse() {
        let terms = [
            KeepTerm(term: "MUSASHI", kind: .name, keep: false, origin: .rule, count: 3, example: "MUSASHI!"),
            KeepTerm(term: "SWORDSMAN", kind: .name, keep: false, origin: .rule, count: 2),
            KeepTerm(term: "HUF", kind: .sound, keep: true, origin: .rule, count: 2)
        ]
        let user = KeepPrompt.user(terms)
        XCTAssertTrue(user.contains("1. MUSASHI — in: \"MUSASHI!\""))
        XCTAssertTrue(user.contains("2. SWORDSMAN\n"))
        let answer = """
        <think>hmm</think>```json
        {"1": {"kind": "name", "keep": true}, "2": {"kind": "other", "keep": "no"}, "3": {"kind": "bogus"}, "9": {"kind": "name"}}
        ```
        """
        let verdicts = KeepPrompt.parse(answer, terms: terms)
        XCTAssertEqual(verdicts["MUSASHI"], KeepPrompt.Verdict(kind: .name, keep: true))
        XCTAssertEqual(verdicts["SWORDSMAN"], KeepPrompt.Verdict(kind: .other, keep: false))
        XCTAssertNil(verdicts["HUF"])
        let applied = KeepPrompt.apply(verdicts, to: terms)
        XCTAssertEqual(applied[0].keep, true)
        XCTAssertEqual(applied[0].origin, .model)
        XCTAssertEqual(applied[2].origin, .rule)
        XCTAssertTrue(KeepPrompt.system(from: .english, to: .italian).contains("Italian"))
    }

    func testPromptsMentionKeptWords() {
        XCTAssertTrue(TranslationPrompt.user(blocks: ["HI"], keep: ["Musashi", "-dono"])
            .contains("Leave these words exactly as they are: Musashi, -dono."))
        XCTAssertFalse(TranslationPrompt.user(blocks: ["HI"]).contains("Leave these words"))
        let markdown = ExternalTranslation.markdown(title: "T", bookKey: "ab", source: .english, target: .italian,
                                                    pages: [], glossary: nil, keepWords: ["Musashi"])
        XCTAssertTrue(markdown.contains("Leave these words exactly as they are: Musashi."))
    }
}

final class EditingTests: XCTestCase {
    private func record(_ id: String, _ text: String, _ translation: String, _ kind: BalloonRecord.Kind) -> BalloonRecord {
        let block = TextBlock(lines: [TextLine(text: text, rect: CGRect(x: 0, y: 0, width: 50, height: 10))],
                              rect: CGRect(x: 0, y: 0, width: 50, height: 10), text: text, lineHeight: 10)
        return BalloonRecord(id: id, block: block, translation: translation, kind: kind)
    }

    func testCorrections() {
        let corrections = Corrections(lines: ["p001-b01": "Ciao!", "p001-b03": ""])
        let result = corrections.apply(ids: ["p001-b01", "p001-b02", "p001-b03"],
                                       sources: ["HI!", "BYE", "HUF"],
                                       texts: ["Salve!", "Addio", "Uff"],
                                       kinds: [.translated, .translated, .translated])
        XCTAssertEqual(result.texts, ["Ciao!", "Addio", "HUF"])
        XCTAssertEqual(result.kinds, [.translated, .translated, .sound])
        XCTAssertEqual(result.changed, 2)
        XCTAssertNotEqual(corrections.digest, Corrections().digest)
    }

    func testEditableBook() throws {
        let page = PageRecord(pageNumber: 3, file: "0003.jpg", width: 100, height: 150, pointWidth: 50,
                              pointHeight: 75, seconds: 1,
                              balloons: [record("p003-b01", "HI!", "Salve!", .translated),
                                         record("p003-b02", "UGH", "UGH", .sound)])
        var book = EditableBook(id: EditableBook.makeID(bookKey: "ab", scopeLabel: "All pages", targetCode: "it",
                                                        label: "gemma"),
                                bookKey: "ab", title: "T", pdfPath: "/t.pdf", scopeLabel: "All pages",
                                label: "gemma", sourceCode: "en", targetCode: "it", longSide: 2400,
                                fontName: "Font", uppercase: true, jpegQuality: 0.9, rightToLeft: true,
                                outputs: ["/t [ITA].cbz"], pages: [page])
        XCTAssertEqual(book.locate("p003-b02")?.balloon, 1)
        XCTAssertEqual(book.setTranslation("Ciao!", balloon: "p003-b01"), 0)
        XCTAssertEqual(book.pages[0].balloons[0].translation, "Ciao!")
        XCTAssertEqual(book.setTranslation("Ugh...", balloon: "p003-b02"), 0)
        XCTAssertEqual(book.pages[0].balloons[1].kind, .translated)
        book.setTranslation(nil, balloon: "p003-b01")
        XCTAssertEqual(book.pages[0].balloons[0].kind, .sound)
        XCTAssertEqual(book.pages[0].balloons[0].translation, "HI!")
        XCTAssertNil(book.setTranslation("x", balloon: "p009-b01"))
        XCTAssertNotNil(book.edited)
        XCTAssertEqual(try JSONDecoder().decode(EditableBook.self, from: JSONEncoder().encode(book)), book)
        XCTAssertNotEqual(book.id, EditableBook.makeID(bookKey: "ab", scopeLabel: "All pages", targetCode: "it",
                                                       label: "external"))
    }
}

final class UpdateCheckTests: XCTestCase {
    private func v(_ text: String) throws -> AppVersion { try XCTUnwrap(AppVersion(text)) }

    func testParsing() throws {
        XCTAssertEqual(try v("v1.2.3").description, "1.2.3")
        XCTAssertEqual(try v("0.0.1-beta.2").description, "0.0.1-beta.2")
        XCTAssertEqual(try v("v1.0.0"), try v("1.0.0"))
        for bad in ["", "v", "1.0", "1.0.0.0", "1.x.0", "1.0.0-", "1.0.0-a..b", "1.0.0-a/b", "-1.0.0", "+1.0.0", "latest"] {
            XCTAssertNil(AppVersion(bad), bad)
        }
    }

    func testOrder() throws {
        let ordered = ["0.0.7", "0.0.10", "1.0.0-alpha", "1.0.0-beta.2", "1.0.0-beta.10", "1.0.0", "1.0.1", "1.10.0", "2.0.0"]
        for (a, b) in zip(ordered, ordered.dropFirst()) {
            XCTAssertLessThan(try v(a), try v(b))
            XCTAssertFalse(try v(b) < v(a))
        }
        XCTAssertFalse(try v("1.0.0") < v("1.0.0"))
    }

    func testReply() throws {
        let reply = Data(#"{"tag_name": "v1.1.0", "html_url": "https://example.com/evil", "assets": []}"#.utf8)
        let latest = try XCTUnwrap(UpdateCheck.latestVersion(from: reply))
        XCTAssertEqual(UpdateCheck.releasePage(for: latest).absoluteString,
                       "https://github.com/mik12358/Mangatranslator/releases/tag/v1.1.0")
        XCTAssertNil(UpdateCheck.latestVersion(from: Data(#"{"message": "Not Found"}"#.utf8)))
        XCTAssertNil(UpdateCheck.latestVersion(from: Data("<html>".utf8)))
    }

    func testDueOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(UpdateCheck.isDue(last: nil, now: now))
        XCTAssertFalse(UpdateCheck.isDue(last: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(UpdateCheck.isDue(last: now.addingTimeInterval(-86_400), now: now))
        XCTAssertTrue(UpdateCheck.isDue(last: now.addingTimeInterval(3600), now: now))
    }

    func testOffer() throws {
        let current = try v("1.0.0")
        XCTAssertTrue(UpdateCheck.shouldOffer(try v("1.1.0"), current: current, skipped: nil))
        XCTAssertFalse(UpdateCheck.shouldOffer(try v("1.1.0"), current: current, skipped: try v("1.1.0")))
        XCTAssertTrue(UpdateCheck.shouldOffer(try v("1.2.0"), current: current, skipped: try v("1.1.0")))
        XCTAssertFalse(UpdateCheck.shouldOffer(current, current: current, skipped: nil))
        XCTAssertFalse(UpdateCheck.shouldOffer(try v("0.0.7"), current: current, skipped: nil))
    }
}

final class RobustnessTests: XCTestCase {
    func testScopeFromLabel() {
        for scope in [TranslationScope.all, .range(first: 3, last: 9), .sample(percent: 10)] {
            XCTAssertEqual(TranslationScope(label: scope.label), scope)
        }
        for bad in ["", "Pages", "Pages 3", "Sample x%", "Chapter 1"] { XCTAssertNil(TranslationScope(label: bad), bad) }
    }

    func testGroupingDoesNotDependOnLineOrder() {
        var lines: [TextLine] = []
        for row in 0..<4 {
            for column in 0..<3 {
                for line in 0..<2 {
                    lines.append(TextLine(text: "B\(row)\(column) L\(line)",
                                          rect: CGRect(x: 100 + column * 400, y: 100 + row * 300 + line * 24,
                                                       width: 200, height: 20)))
                }
            }
        }
        let expected = TextBlockGrouper.group(lines).map(\.text)
        XCTAssertEqual(expected.count, 12)
        XCTAssertEqual(expected.first, "B02 L0 B02 L1")
        for _ in 0..<20 { XCTAssertEqual(TextBlockGrouper.group(lines.shuffled()).map(\.text), expected) }
    }

    func testOllamaAddress() {
        func address(_ text: String) -> String? { OllamaClient.address(from: text)?.absoluteString }
        XCTAssertEqual(address("http://127.0.0.1:11434"), "http://127.0.0.1:11434")
        XCTAssertEqual(address(" 192.168.1.5:11434/ "), "http://192.168.1.5:11434")
        XCTAssertEqual(address("localhost:11434"), "http://localhost:11434")
        XCTAssertEqual(address("https://ollama.example.com"), "https://ollama.example.com")
        for bad in ["", "   ", "ftp://server", "http://"] { XCTAssertNil(address(bad), bad) }
    }

    func testComicInfoDropsControlCharacters() {
        let xml = ComicInfo.xml(title: "A\u{1}B & C\u{7}", pageCount: 1, rightToLeft: false)
        XCTAssertTrue(xml.contains("<Title>AB &amp; C</Title>"))
    }

    func testTransientErrors() {
        XCTAssertTrue(OllamaClient.isTransient(OllamaError.server(500, "llama runner process has terminated")))
        XCTAssertTrue(OllamaClient.isTransient(URLError(.networkConnectionLost)))
        XCTAssertFalse(OllamaClient.isTransient(OllamaError.server(404, "model not found")))
        XCTAssertFalse(OllamaClient.isTransient(URLError(.cancelled)))
        XCTAssertFalse(OllamaClient.isTransient(CancellationError()))
    }
}

final class NextStepTests: XCTestCase {
    private func step(running: Bool = false, books: Int = 3, waiting: Int = 3, selected: Int = 0,
                      server: NextStep.Server = .ready, installed: Bool = true, downloading: Bool = false) -> NextStep {
        NextStep.decide(isRunning: running, books: books, waiting: waiting, selected: selected, server: server,
                        modelInstalled: installed, isDownloading: downloading)
    }

    func testOrderOfSteps() {
        XCTAssertEqual(step(running: true, server: .off), .stop)
        XCTAssertEqual(step(books: 0, waiting: 0, server: .off), .addBooks)
        XCTAssertEqual(step(server: .off, installed: false), .startOllama)
        XCTAssertEqual(step(server: .busy), .waitForOllama)
        XCTAssertEqual(step(installed: false), .downloadModel)
        XCTAssertEqual(step(installed: false, downloading: true), .waitForDownload)
        XCTAssertEqual(step(), .translateWaiting(3))
    }

    func testSelection() {
        XCTAssertEqual(step(selected: 1), .translateWaiting(3), "one selected book is only being looked at")
        XCTAssertEqual(step(selected: 2), .translateSelected(2))
        XCTAssertEqual(step(waiting: 0, selected: 1, server: .off), .nothing, "nothing to do: Ollama is not needed")
        XCTAssertEqual(step(waiting: 0, selected: 2), .translateSelected(2))
    }

    func testTitles() {
        XCTAssertEqual(NextStep.translateWaiting(1).title, "Translate Book")
        XCTAssertEqual(NextStep.translateWaiting(3).title, "Translate 3 Books")
        XCTAssertFalse(NextStep.nothing.isAction)
        XCTAssertTrue(NextStep.startOllama.isAction)
    }
}

final class HardeningTests: XCTestCase {
    func testSingleTallLetterIsNotAColumn() {
        let lines = [
            TextLine(text: "I", rect: CGRect(x: 145, y: 100, width: 10, height: 30)),
            TextLine(text: "HAVE NO REASON", rect: CGRect(x: 50, y: 135, width: 200, height: 30))
        ]
        let blocks = TextBlockGrouper.group(lines)
        XCTAssertEqual(blocks.map(\.text), ["I HAVE NO REASON"])
        XCTAssertFalse(blocks[0].vertical)
        // In a language without spaces it can be a column.
        XCTAssertTrue(TextBlockGrouper.group([lines[0]], joiner: "")[0].vertical)
    }

    func testAnswerCutOff() {
        let cut = "{\"1\": \"Ciao, \\\"amico\\\"!\", \"2\": \"Dove vai?\", \"3\": \"Non lo s"
        XCTAssertEqual(TranslationPrompt.parse(cut, count: 3), ["Ciao, \"amico\"!", "Dove vai?", nil])
        XCTAssertEqual(TranslationPrompt.parse("{\"1\": \"Due\nrighe\"}", count: 1), ["Due\nrighe"])
        XCTAssertEqual(TranslationPrompt.parse("no JSON here", count: 2), [nil, nil])
    }

    func testThinkingWithoutOpeningTag() {
        XCTAssertEqual(TranslationPrompt.parse("Maybe {\"1\": \"x\"}?</think>{\"1\": \"Ciao\"}", count: 1), ["Ciao"])
    }

    func testMergeAttempts() {
        XCTAssertEqual(TranslationPrompt.merge(["a", nil, nil], ["b", "c", nil]), ["a", "c", nil])
    }

    func testUnreachable() {
        XCTAssertTrue(OllamaClient.isUnreachable(URLError(.cannotConnectToHost)))
        XCTAssertFalse(OllamaClient.isUnreachable(URLError(.timedOut)))
        XCTAssertFalse(OllamaClient.isUnreachable(OllamaError.badResponse))
    }

    func testOwnTranslationsAreNotBooks() {
        let names: Set<String> = ["Vol 01.pdf", "Vol 01 [ITA].pdf", "Vol 02 [ITA].pdf"]
        XCTAssertTrue(ComicInfo.isTranslation("Vol 01 [ITA].pdf", among: names))
        XCTAssertFalse(ComicInfo.isTranslation("Vol 01.pdf", among: names))
        XCTAssertFalse(ComicInfo.isTranslation("Vol 02 [ITA].pdf", among: names), "no original: it is a book")
    }

    func testMissingVolume() {
        let exists: (String) -> Bool = { $0 == "/Volumes/Komga" }
        XCTAssertNil(Volumes.missing(for: "/Volumes/Komga/Manga/a.cbz", exists: exists))
        XCTAssertEqual(Volumes.missing(for: "/Volumes/USB Disk/a.pdf", exists: exists), "USB Disk")
        XCTAssertNil(Volumes.missing(for: "/Users/me/a.pdf", exists: exists))
        XCTAssertNil(Volumes.missing(for: "/Volumes", exists: exists))
    }

    func testSavedBookReadsOlderLists() throws {
        let old = #"{"path": "/a.pdf", "scope": {"type": "all"}, "state": "cancelled"}"#
        let book = try JSONDecoder().decode(SavedBook.self, from: Data(old.utf8))
        XCTAssertNil(book.external)
    }

    func testCorrectionsFollowTheirBalloon() throws {
        var corrections = Corrections()
        corrections.set("Dove vai?", for: "p001-b01", source: "WHERE ARE YOU GOING?")
        corrections.set("Aspetta!", for: "p001-b03", source: "WAIT FOR ME!")
        corrections.set("Sparita", for: "p001-b04", source: "THIS ONE IS GONE")
        let kinds = [BalloonRecord.Kind](repeating: .translated, count: 3)
        // One balloon more at the top, and one letter read differently.
        let result = corrections.apply(ids: ["p001-b01", "p001-b02", "p001-b03"],
                                       sources: ["HEY!", "WHERE ARE YOU G0ING?", "WAIT FOR ME!"],
                                       texts: ["a", "b", "c"], kinds: kinds)
        XCTAssertEqual(result.texts, ["a", "Dove vai?", "Aspetta!"])
        XCTAssertEqual(result.changed, 2)
        XCTAssertEqual(result.unmatched, ["p001-b04"])
        // Corrections of other pages are not reported here.
        XCTAssertEqual(corrections.apply(ids: ["p002-b01"], sources: ["X"], texts: ["x"], kinds: [.translated]).unmatched, [])
        // Older corrections know only the ID.
        let old = try JSONDecoder().decode(Corrections.self, from: Data(#"{"version":1,"lines":{"p001-b01":"Ehi"}}"#.utf8))
        XCTAssertEqual(old.apply(ids: ["p001-b01"], sources: ["HEY!"], texts: ["a"], kinds: [.translated]).texts, ["Ehi"])
        XCTAssertFalse(Corrections.isSimilar("NO", "GO"))
    }

    func testRequestIsNotAReply() {
        let sources = ["p001-b01": "HELLO THERE", "p001-b02": "WAIT!"]
        let pages = [ExternalTranslation.Page(pageNumber: 1, balloons: [
            .init(id: "p001-b01", text: "HELLO THERE", maxCharacters: 40), .init(id: "p001-b02", text: "WAIT!")
        ])]
        let request = ExternalTranslation.markdown(title: "Vol", bookKey: "abc123", source: .english, target: .italian,
                                                   pages: pages, glossary: nil)
        XCTAssertTrue(ExternalTranslation.isUntranslatedRequest(
            request, lines: ExternalTranslation.parseReply(request), sources: sources))
        // The same document with the lines translated in place is a reply.
        let filled = request.replacingOccurrences(of: "HELLO THERE", with: "Ciao")
            .replacingOccurrences(of: "] WAIT!", with: "] Aspetta!")
        XCTAssertFalse(ExternalTranslation.isUntranslatedRequest(
            filled, lines: ExternalTranslation.parseReply(filled), sources: sources))
        let reply = ExternalTranslation.replyHeader(bookKey: "abc123") + "\n[p001-b01] HELLO THERE\n"
        XCTAssertFalse(ExternalTranslation.isUntranslatedRequest(
            reply, lines: ExternalTranslation.parseReply(reply), sources: sources))
    }

    func testDashesBeforeASound() {
        XCTAssertEqual(KeepList.normalize("--HUF"), "HUF")
        XCTAssertEqual(KeepList.normalize("-san"), "-SAN")
    }
}
