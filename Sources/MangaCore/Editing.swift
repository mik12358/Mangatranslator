import Foundation

/// Translations corrected by hand, by balloon ID. They are applied again
/// whenever the same book is translated or a reply is applied. An empty
/// text means "keep the original".
public struct Corrections: Codable, Equatable, Sendable {
    public var version = 1
    public var lines: [String: String] = [:]
    /// The text read in each corrected balloon (absent in corrections made
    /// before 1.2.1). Balloons are numbered in the order they are found: if
    /// that changes, the text still tells which one was meant.
    public var sources: [String: String]?

    public init(lines: [String: String] = [:], sources: [String: String]? = nil) {
        self.lines = lines
        self.sources = sources
    }

    public var isEmpty: Bool { lines.isEmpty }

    public var digest: String {
        StableHash.fingerprint(lines.keys.sorted().map { "\($0)=\(lines[$0] ?? "")" })
    }

    public mutating func set(_ text: String, for id: String, source: String) {
        lines[id] = text
        sources = (sources ?? [:]).merging([id: source]) { _, new in new }
    }

    /// Applies the corrections to one page. Returns the new texts and kinds,
    /// how many balloons changed, and the corrections of this page that no
    /// longer match any balloon.
    public func apply(ids: [String], sources: [String], texts: [String], kinds: [BalloonRecord.Kind])
        -> (texts: [String], kinds: [BalloonRecord.Kind], changed: Int, unmatched: [String]) {
        var texts = texts
        var kinds = kinds
        var changed = 0
        var unmatched: [String] = []
        let known = self.sources ?? [:]
        var taken = Set<Int>()
        var chosen: [(index: Int, line: String)] = []
        var moved: [String] = []
        for index in ids.indices where index < sources.count && index < texts.count && index < kinds.count {
            guard let line = lines[ids[index]] else { continue }
            if let source = known[ids[index]], !Self.isSimilar(source, sources[index]) {
                moved.append(ids[index])
            } else {
                chosen.append((index, line))
                taken.insert(index)
            }
        }
        // Corrections beyond the last balloon of the page moved as well.
        if let page = ids.first?.split(separator: "-").first {
            moved += lines.keys.filter { $0.hasPrefix(page + "-") && !ids.contains($0) && known[$0] != nil }
        }
        for id in moved.sorted() {
            let matches = ids.indices.filter { index in
                index < sources.count && index < texts.count && index < kinds.count && !taken.contains(index)
                    && Self.isSimilar(known[id] ?? "", sources[index])
            }
            if matches.count == 1, let line = lines[id] {
                chosen.append((matches[0], line))
                taken.insert(matches[0])
            } else {
                unmatched.append(id)
            }
        }
        for (index, line) in chosen {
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
        return (texts, kinds, changed, unmatched)
    }

    /// The same text, allowing for a few letters read differently.
    static func isSimilar(_ a: String, _ b: String) -> Bool {
        let x = Array(KeepList.normalize(a)), y = Array(KeepList.normalize(b))
        if x == y { return x.isEmpty ? a == b : true }
        let longest = max(x.count, y.count)
        // Short texts must be equal: "NO" and "GO" are different balloons.
        guard longest >= 5, !x.isEmpty, !y.isEmpty else { return false }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...y.count {
                let above = row[j]
                row[j] = min(above + 1, row[j - 1] + 1, diagonal + (x[i - 1] == y[j - 1] ? 0 : 1))
                diagonal = above
            }
        }
        return Double(row[y.count]) <= Double(longest) * 0.25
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
