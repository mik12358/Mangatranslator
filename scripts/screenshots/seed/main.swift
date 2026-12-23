// Compiled together with MangaCore: seeds an export of a sample of a book, as
// if it had been made earlier, and writes a reply for it.
// seed PDF SUPPORT-FOLDER REPLY.md
import Foundation

let pdf = URL(fileURLWithPath: CommandLine.arguments[1])
let support = URL(fileURLWithPath: CommandLine.arguments[2])
let values = try pdf.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
let key = StableHash.bookKey(path: pdf.standardizedFileURL.path, size: Int64(values.fileSize ?? 0),
                             modified: values.contentModificationDate ?? .distantPast)
let rect = CGRect(x: 270, y: 200, width: 418, height: 120)
let block = TextBlock(lines: [TextLine(text: "WHERE ARE YOU GOING, KENJI?", rect: rect)], rect: rect,
                      text: "WHERE ARE YOU GOING, KENJI?", lineHeight: 50)
let manifest = ExportManifest(
    bookKey: key, title: pdf.deletingPathExtension().lastPathComponent, pdfPath: pdf.standardizedFileURL.path,
    sourceCode: "en", targetCode: "it", scopeLabel: TranslationScope.sample(percent: 20).label, longSide: 2400,
    pages: [ExportPage(pageNumber: 2, width: 1674, height: 2400,
                       balloons: [BalloonRecord(id: "p002-b01", block: block, kind: nil)])])
let folder = support.appendingPathComponent("Exports/\(key)", isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let encoder = JSONEncoder()
encoder.dateEncodingStrategy = .iso8601
try encoder.encode(manifest).write(to: folder.appendingPathComponent("manifest.json"))
try "\(ExternalTranslation.replyHeader(bookKey: key))\n\n[p002-b01] Dove vai di bello, Kenji?\n"
    .write(to: URL(fileURLWithPath: CommandLine.arguments[3]), atomically: true, encoding: .utf8)
