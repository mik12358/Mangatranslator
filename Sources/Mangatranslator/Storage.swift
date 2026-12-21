import CoreGraphics
import Foundation
import ImageIO
import MangaCore

enum OutputFormat: String, CaseIterable, Identifiable {
    case cbz
    case pdf
    case both

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cbz: return "CBZ"
        case .pdf: return "PDF"
        case .both: return "CBZ and PDF"
        }
    }

    var extensions: [String] {
        switch self {
        case .cbz: return ["cbz"]
        case .pdf: return ["pdf"]
        case .both: return ["cbz", "pdf"]
        }
    }
}

enum AppFolders {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Mangatranslator", isDirectory: true)
    }

    static var defaultExports: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        return documents.appendingPathComponent("Mangatranslator Exports", isDirectory: true)
    }
}

enum BookIdentity {
    /// Stable for the same PDF file: path, size and modification time.
    static func key(for pdf: URL) -> String {
        let values = try? pdf.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return StableHash.bookKey(path: pdf.standardizedFileURL.path,
                                  size: Int64(values?.fileSize ?? 0),
                                  modified: values?.contentModificationDate ?? .distantPast)
    }
}

/// Pages finished so far for one book, so that an interrupted book can
/// continue: JPEG files plus `state.json`.
struct WorkFolder {
    let url: URL

    static var root: URL { AppFolders.support.appendingPathComponent("Work", isDirectory: true) }

    init(bookKey: String, scope: TranslationScope, target: Language) {
        let name = StableHash.fingerprint([bookKey, scope.label, target.code])
        url = Self.root.appendingPathComponent(name, isDirectory: true)
    }

    private var stateURL: URL { url.appendingPathComponent("state.json") }

    func load() -> ResumeState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(ResumeState.self, from: data)
    }

    func save(_ state: ResumeState) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
    }

    func file(_ name: String) -> URL {
        url.appendingPathComponent(name)
    }

    /// Pages with their JPEG still on disk.
    func donePages() -> Int {
        guard let state = load() else { return 0 }
        return state.pages.filter { FileManager.default.fileExists(atPath: file($0.file).path) }.count
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}

/// The data kept for each exported book, to apply the external translation.
enum ExportStore {
    static var root: URL { AppFolders.support.appendingPathComponent("Exports", isDirectory: true) }

    static func url(bookKey: String) -> URL {
        root.appendingPathComponent(bookKey, isDirectory: true).appendingPathComponent("manifest.json")
    }

    static func save(_ manifest: ExportManifest) throws {
        let url = url(bookKey: manifest.bookKey)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: url, options: .atomic)
    }

    static func load(bookKey: String) -> ExportManifest? {
        guard let data = try? Data(contentsOf: url(bookKey: bookKey)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ExportManifest.self, from: data)
    }

    /// Reply lines received so far for a book, from all the files imported.
    static func replies(bookKey: String) -> [String: String] {
        let url = root.appendingPathComponent(bookKey, isDirectory: true).appendingPathComponent("replies.json")
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    static func saveReplies(_ lines: [String: String], bookKey: String) throws {
        let folder = root.appendingPathComponent(bookKey, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("replies.json")
        if lines.isEmpty {
            try? FileManager.default.removeItem(at: url)
        } else {
            try JSONEncoder().encode(lines).write(to: url, options: .atomic)
        }
    }

    /// The IDs a reply should translate (sounds excluded) and all the IDs.
    static func ids(_ manifest: ExportManifest) -> (wanted: Set<String>, all: Set<String>) {
        let balloons = manifest.pages.flatMap(\.balloons)
        return (Set(balloons.filter { $0.kind != .sound }.map(\.id)), Set(balloons.map(\.id)))
    }

    /// The newest export of the same PDF path, for a PDF changed since export.
    static func load(pdfPath: String) -> ExportManifest? {
        all().filter { $0.pdfPath == pdfPath }.max { $0.created < $1.created }
    }

    /// Every export kept on this Mac, newest first.
    static func all() -> [ExportManifest] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { load(bookKey: $0.lastPathComponent) }.sorted { $0.created > $1.created }
    }

    /// Forgets an export and the reply lines received for it. The Markdown
    /// files given to the LLM are left where they are.
    static func remove(bookKey: String) throws {
        try FileManager.default.removeItem(at: root.appendingPathComponent(bookKey, isDirectory: true))
    }
}

/// The book list, kept between launches.
enum ListStore {
    static var url: URL { AppFolders.support.appendingPathComponent("list.json") }

    static func load() -> SavedList? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SavedList.self, from: data)
    }

    static func save(_ list: SavedList) throws {
        try FileManager.default.createDirectory(at: AppFolders.support, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(list).write(to: url, options: .atomic)
    }
}

/// Translation notes (characters, forms of address, chosen terms) kept per
/// series, so that the next volume starts with the same choices. A series is
/// the folder that holds its PDFs.
enum SeriesNotes {
    static var root: URL { AppFolders.support.appendingPathComponent("Series", isDirectory: true) }

    static func url(forBookAt pdf: URL) -> URL {
        let folder = pdf.deletingLastPathComponent().standardizedFileURL.path
        return root.appendingPathComponent(StableHash.hex(folder) + ".md")
    }

    static func load(forBookAt pdf: URL) -> String? {
        try? String(contentsOf: url(forBookAt: pdf), encoding: .utf8)
    }

    /// Keeps the latest notes, labelled with the volume they came from.
    static func save(_ notes: String, from title: String, forBookAt pdf: URL) throws {
        let url = url(forBookAt: pdf)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "## From \(title)\n\n\(notes)\n".write(to: url, atomically: true, encoding: .utf8)
    }
}

enum OutputWriter {
    /// CBZ with the pages in order and a ComicInfo.xml.
    static func writeCBZ(pages: [URL], to output: URL, comicInfo: String) throws {
        try replacing(output) { temporary in
            let writer = try ZipWriter(url: temporary)
            for (index, page) in pages.enumerated() {
                try writer.add(name: String(format: "%04d.jpg", index + 1), contents: Data(contentsOf: page))
            }
            try writer.add(name: "ComicInfo.xml", contents: Data(comicInfo.utf8))
            try writer.finish()
        }
    }

    /// PDF with one JPEG page per page, at the original page size in points.
    static func writePDF(pages: [(jpeg: URL, size: CGSize)], to output: URL, title: String) throws {
        try replacing(output) { temporary in
            var box = CGRect(x: 0, y: 0, width: 612, height: 792)
            let info = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "Mangatranslator"]
            guard let context = CGContext(temporary as CFURL, mediaBox: &box, info as CFDictionary) else {
                throw ImagingError.cannotEncode
            }
            for page in pages {
                guard let source = CGImageSourceCreateWithURL(page.jpeg as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
                var media = CGRect(origin: .zero, size: page.size)
                context.beginPage(mediaBox: &media)
                context.draw(image, in: media)
                context.endPage()
            }
            context.closePDF()
        }
    }

    /// Writes to a hidden temporary file next to `output` and renames it
    /// at the end, so that the library never sees a half-written file.
    private static func replacing(_ output: URL, write: (URL) throws -> Void) throws {
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = output.deletingLastPathComponent().appendingPathComponent(".\(output.lastPathComponent).part")
        do {
            try write(temporary)
            if FileManager.default.fileExists(atPath: output.path) {
                try FileManager.default.removeItem(at: output)
            }
            try FileManager.default.moveItem(at: temporary, to: output)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}
