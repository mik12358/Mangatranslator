import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// "p012-b03": balloon 3 of page 12, the ID used in exports and replies.
public enum BalloonID {
    public static func make(page: Int, index: Int) -> String {
        "p" + pad(page, 3) + "-b" + pad(index, 2)
    }

    /// Accepts small variations ("P12-B3", "p012-b03") and returns the
    /// canonical form, or nil.
    public static func canonical(_ text: String) -> String? {
        let lower = text.trimmingCharacters(in: .whitespaces).lowercased()
        let parts = lower.split(separator: "-")
        guard parts.count == 2, parts[0].first == "p", parts[1].first == "b",
              let page = Int(parts[0].dropFirst()), let index = Int(parts[1].dropFirst()),
              page > 0, index > 0 else { return nil }
        return make(page: page, index: index)
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return text.count >= width ? text : String(repeating: "0", count: width - text.count) + text
    }
}

/// A balloon as stored on disk: in export manifests (no translation yet)
/// and in the records used to resume a book.
public struct BalloonRecord: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case translated
        case sound
        case untranslated
    }

    public var id: String
    /// Rect in pixels of the rendered page, origin top-left: x, y, width, height.
    public var rect: [Double]
    public var lines: [[Double]]
    public var lineHeight: Double
    public var vertical: Bool
    public var source: String
    public var translation: String?
    public var kind: Kind?
    /// Approximate maximum length of the translation, in characters.
    public var maxCharacters: Int?

    public init(id: String, block: TextBlock, translation: String? = nil, kind: Kind? = nil,
                maxCharacters: Int? = nil) {
        self.id = id
        self.rect = Self.numbers(block.rect)
        self.lines = block.lines.map { Self.numbers($0.rect) }
        self.lineHeight = Double(block.lineHeight)
        self.vertical = block.vertical
        self.source = block.text
        self.translation = translation
        self.kind = kind
        self.maxCharacters = maxCharacters
    }

    /// The block again, for erasing and lettering.
    public var block: TextBlock {
        let lineRects = lines.map(Self.rect)
        return TextBlock(lines: lineRects.map { TextLine(text: "", rect: $0) },
                         rect: Self.rect(rect), text: source,
                         lineHeight: CGFloat(lineHeight), vertical: vertical)
    }

    static func numbers(_ rect: CGRect) -> [Double] {
        [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)]
    }

    static func rect(_ values: [Double]) -> CGRect {
        guard values.count == 4 else { return .zero }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }
}

/// One page of an export: what the app found on it.
public struct ExportPage: Codable, Equatable, Sendable {
    public var pageNumber: Int
    /// Size in pixels of the rendered page.
    public var width: Double
    public var height: Double
    public var balloons: [BalloonRecord]

    public init(pageNumber: Int, width: Double, height: Double, balloons: [BalloonRecord]) {
        self.pageNumber = pageNumber
        self.width = width
        self.height = height
        self.balloons = balloons
    }
}

/// Everything needed to apply an external translation later. Kept by the
/// app, not next to the Markdown.
public struct ExportManifest: Codable, Equatable, Sendable {
    public var version = 1
    public var bookKey: String
    public var title: String
    public var pdfPath: String
    public var sourceCode: String
    public var targetCode: String
    public var scopeLabel: String
    /// Long side in pixels the pages were rendered at; the import renders
    /// them the same way so that the rects fit.
    public var longSide: Double
    public var pages: [ExportPage]
    public var created: Date
    /// The Markdown files written for the external LLM (absent in exports
    /// made before 0.0.6).
    public var exportFiles: [String]?

    public init(bookKey: String, title: String, pdfPath: String, sourceCode: String, targetCode: String,
                scopeLabel: String, longSide: Double, pages: [ExportPage], created: Date = Date()) {
        self.bookKey = bookKey
        self.title = title
        self.pdfPath = pdfPath
        self.sourceCode = sourceCode
        self.targetCode = targetCode
        self.scopeLabel = scopeLabel
        self.longSide = longSide
        self.pages = pages
        self.created = created
    }

    public var balloonCount: Int { pages.reduce(0) { $0 + $1.balloons.count } }

    /// The balloon IDs a reply should translate (sounds excluded).
    public var wantedIDs: Set<String> {
        Set(pages.flatMap(\.balloons).filter { $0.kind != .sound }.map(\.id))
    }

    /// The text read in each balloon, by ID.
    public var sourceTexts: [String: String] {
        Dictionary(pages.flatMap(\.balloons).map { ($0.id, $0.source) }, uniquingKeysWith: { first, _ in first })
    }

    public var allIDs: Set<String> { Set(pages.flatMap(\.balloons).map(\.id)) }

    /// What `ExternalTranslation.matchBook` needs to recognise a reply.
    public var candidate: ExportCandidate {
        ExportCandidate(bookKey: bookKey, title: title,
                        target: Language.with(code: targetCode) ?? .italian, ids: allIDs)
    }
}

/// A finished page of a book being translated, kept so that an interrupted
/// book can continue where it stopped.
public struct PageRecord: Codable, Equatable, Sendable {
    public var pageNumber: Int
    /// JPEG file name inside the work folder.
    public var file: String
    public var width: Double
    public var height: Double
    /// Size of the original PDF page in points, for PDF output.
    public var pointWidth: Double
    public var pointHeight: Double
    public var seconds: Double
    public var balloons: [BalloonRecord]

    public init(pageNumber: Int, file: String, width: Double, height: Double, pointWidth: Double,
                pointHeight: Double, seconds: Double, balloons: [BalloonRecord]) {
        self.pageNumber = pageNumber
        self.file = file
        self.width = width
        self.height = height
        self.pointWidth = pointWidth
        self.pointHeight = pointHeight
        self.seconds = seconds
        self.balloons = balloons
    }
}

public struct ResumeState: Codable, Equatable, Sendable {
    public var version = 1
    /// Settings the pages were made with; other settings start over.
    public var fingerprint: String
    public var pages: [PageRecord] = []
    /// The last translated lines, as context for the next page.
    public var context: [[String]] = []

    public init(fingerprint: String) {
        self.fingerprint = fingerprint
    }

    public func record(for pageNumber: Int) -> PageRecord? {
        pages.first { $0.pageNumber == pageNumber }
    }

    public mutating func add(_ record: PageRecord) {
        pages.removeAll { $0.pageNumber == record.pageNumber }
        pages.append(record)
        pages.sort { $0.pageNumber < $1.pageNumber }
    }
}

/// Stable short hashes (FNV-1a, 64 bit) for book keys and fingerprints.
public enum StableHash {
    public static func hex(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let digits = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }

    /// Identifies a PDF by path, size and modification time.
    public static func bookKey(path: String, size: Int64, modified: Date) -> String {
        hex("\(path)|\(size)|\(Int64(modified.timeIntervalSince1970))")
    }

    public static func fingerprint(_ parts: [String]) -> String {
        hex(parts.joined(separator: "\u{1F}"))
    }
}
