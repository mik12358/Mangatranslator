import Foundation

/// The book list as saved between launches.
public struct SavedBook: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case idle, done, skipped, exported, cancelled, failed
    }

    public var path: String
    public var scope: TranslationScope
    public var state: State
    /// The translated book (done, skipped) or the export folder (exported).
    public var outputPath: String?
    public var message: String?
    /// An external translation was being applied when it stopped.
    public var external: Bool?

    public init(path: String, scope: TranslationScope, state: State, outputPath: String? = nil, message: String? = nil,
                external: Bool? = nil) {
        self.path = path
        self.scope = scope
        self.state = state
        self.outputPath = outputPath
        self.message = message
        self.external = external
    }
}

/// Files on external disks and network shares, mounted under /Volumes.
public enum Volumes {
    /// The name of the disk that holds `path`, when it is not connected.
    public static func missing(for path: String, exists: (String) -> Bool) -> String? {
        let parts = path.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: true)
        guard path.hasPrefix("/"), parts.count >= 2, parts[0] == "Volumes" else { return nil }
        return exists("/Volumes/\(parts[1])") ? nil : String(parts[1])
    }
}

public struct SavedList: Codable, Equatable, Sendable {
    public var version = 1
    public var books: [SavedBook]

    public init(books: [SavedBook]) {
        self.books = books
    }
}

/// Finds which exported book a reply file belongs to.
public struct ExportCandidate: Equatable, Sendable {
    public var bookKey: String
    public var title: String
    public var target: Language
    public var ids: Set<String>

    public init(bookKey: String, title: String, target: Language, ids: Set<String>) {
        self.bookKey = bookKey
        self.title = title
        self.target = target
        self.ids = ids
    }
}

extension ExternalTranslation {
    /// The book of a reply: the key in its first line; otherwise the only
    /// book whose reply name the file name matches; otherwise the only book
    /// whose balloon IDs cover at least 90% of the reply's IDs.
    public static func matchBook(fileName: String, text: String, candidates: [ExportCandidate]) -> String? {
        if let key = replyInfo(text)?.bookKey, candidates.contains(where: { $0.bookKey == key }) {
            return key
        }
        let named = candidates.filter { fileNameMatches(fileName, title: $0.title, target: $0.target) }
        if named.count == 1 { return named[0].bookKey }
        let ids = Set(parseReply(text).keys)
        let pool = named.isEmpty ? candidates : named
        let covering = pool.filter { overlap(replyIDs: ids, bookIDs: $0.ids) >= 0.9 }
        if covering.count == 1 { return covering[0].bookKey }
        return nil
    }
}
