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
