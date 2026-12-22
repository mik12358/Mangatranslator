import Foundation

/// Translations corrected by hand, by balloon ID. They are applied again
/// whenever the same book is translated or a reply is applied. An empty
/// text means "keep the original".
public struct Corrections: Codable, Equatable, Sendable {
    public var version = 1
    public var lines: [String: String] = [:]

    public init(lines: [String: String] = [:]) {
        self.lines = lines
    }

    public var isEmpty: Bool { lines.isEmpty }

    public var digest: String {
        StableHash.fingerprint(lines.keys.sorted().map { "\($0)=\(lines[$0] ?? "")" })
    }

    /// Applies the corrections to one page. Returns the new texts and kinds
    /// and how many balloons changed.
    public func apply(ids: [String], sources: [String], texts: [String], kinds: [BalloonRecord.Kind])
        -> (texts: [String], kinds: [BalloonRecord.Kind], changed: Int) {
        var texts = texts
        var kinds = kinds
        var changed = 0
        for index in ids.indices where index < texts.count && index < kinds.count {
            guard let line = lines[ids[index]] else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == sources[index] {
                texts[index] = sources[index]
                kinds[index] = .sound
            } else {
                texts[index] = trimmed
                kinds[index] = .translated
            }
            changed += 1
        }
        return (texts, kinds, changed)
    }
}

/// A translated book whose pages are kept so that its balloons can be
/// corrected by hand. Books are kept for the session, and across sessions
/// only when the user saves them.
public struct EditableBook: Codable, Equatable, Sendable, Identifiable {
    public var version = 1
    public var id: String
    public var bookKey: String
    public var title: String
    public var pdfPath: String
    public var scopeLabel: String
    /// The model, or "external".
    public var label: String
    public var sourceCode: String
    public var targetCode: String
    public var longSide: Double
    public var fontName: String
    public var uppercase: Bool
    public var jpegQuality: Double
    public var rightToLeft: Bool
    public var outputs: [String]
    public var saved: Bool
    public var finished: Date
    public var edited: Date?
    public var pages: [PageRecord]

    public init(id: String, bookKey: String, title: String, pdfPath: String, scopeLabel: String, label: String,
                sourceCode: String, targetCode: String, longSide: Double, fontName: String, uppercase: Bool,
                jpegQuality: Double, rightToLeft: Bool, outputs: [String], saved: Bool = false,
                finished: Date = Date(), pages: [PageRecord]) {
        self.id = id
        self.bookKey = bookKey
        self.title = title
        self.pdfPath = pdfPath
        self.scopeLabel = scopeLabel
        self.label = label
        self.sourceCode = sourceCode
        self.targetCode = targetCode
        self.longSide = longSide
        self.fontName = fontName
        self.uppercase = uppercase
        self.jpegQuality = jpegQuality
        self.rightToLeft = rightToLeft
        self.outputs = outputs
        self.saved = saved
        self.finished = finished
        self.pages = pages
    }

    /// The same book, scope, language and translator always get the same ID.
    public static func makeID(bookKey: String, scopeLabel: String, targetCode: String, label: String) -> String {
        StableHash.fingerprint([bookKey, scopeLabel, targetCode, label])
    }

    /// Where a balloon is: page index and balloon index.
    public func locate(_ balloonID: String) -> (page: Int, balloon: Int)? {
        for (pageIndex, page) in pages.enumerated() {
            if let index = page.balloons.firstIndex(where: { $0.id == balloonID }) { return (pageIndex, index) }
        }
        return nil
    }

    /// Sets a balloon's text; nil, empty or the original text keeps the
    /// original lettering. Returns the index of the page that changed.
    @discardableResult
    public mutating func setTranslation(_ text: String?, balloon balloonID: String) -> Int? {
        guard let (pageIndex, index) = locate(balloonID) else { return nil }
        var balloon = pages[pageIndex].balloons[index]
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || trimmed == balloon.source {
            balloon.translation = balloon.source
            balloon.kind = .sound
        } else {
            balloon.translation = trimmed
            balloon.kind = .translated
        }
        pages[pageIndex].balloons[index] = balloon
        edited = Date()
        return pageIndex
    }
}
