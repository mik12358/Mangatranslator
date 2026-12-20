import AppKit
import CoreGraphics
import Foundation
import MangaCore
import PDFKit

enum SettingsKey {
    static let ollamaURL = "ollamaURL"
    static let model = "model"
    static let fontName = "fontName"
    static let uppercase = "uppercase"
    static let longSide = "longSide"
    static let jpegQuality = "jpegQuality"
    static let useContext = "useContext"
    static let rightToLeft = "rightToLeft"
    static let overwrite = "overwrite"
    static let outputFolder = "outputFolder"

    static let defaults: [String: Any] = [
        ollamaURL: "http://localhost:11434",
        model: "qwen3:8b",
        fontName: "AvenirNextCondensed-DemiBold",
        uppercase: true,
        longSide: 2400,
        jpegQuality: 0.9,
        useContext: true,
        rightToLeft: true,
        overwrite: false,
        outputFolder: ""
    ]
}

struct PipelineSettings {
    var ollamaURL: URL
    var model: String
    var style: LetteringStyle
    var longSide: CGFloat
    var jpegQuality: Double
    var useContext: Bool
    var rightToLeft: Bool
    var overwrite: Bool
    var outputFolder: URL?

    static func current(_ defaults: UserDefaults = .standard) -> PipelineSettings {
        let folder = defaults.string(forKey: SettingsKey.outputFolder) ?? ""
        return PipelineSettings(
            ollamaURL: URL(string: defaults.string(forKey: SettingsKey.ollamaURL) ?? "")
                ?? URL(string: "http://localhost:11434")!,
            model: defaults.string(forKey: SettingsKey.model) ?? "qwen3:8b",
            style: LetteringStyle(fontName: defaults.string(forKey: SettingsKey.fontName)
                                    ?? "AvenirNextCondensed-DemiBold",
                                  uppercase: defaults.bool(forKey: SettingsKey.uppercase)),
            longSide: CGFloat(max(1000, min(4000, defaults.integer(forKey: SettingsKey.longSide)))),
            jpegQuality: max(0.5, min(1, defaults.double(forKey: SettingsKey.jpegQuality))),
            useContext: defaults.bool(forKey: SettingsKey.useContext),
            rightToLeft: defaults.bool(forKey: SettingsKey.rightToLeft),
            overwrite: defaults.bool(forKey: SettingsKey.overwrite),
            outputFolder: folder.isEmpty ? nil : URL(fileURLWithPath: folder, isDirectory: true)
        )
    }

    func outputURL(for pdf: URL) -> URL {
        let folder = outputFolder ?? pdf.deletingLastPathComponent()
        return folder.appendingPathComponent(ComicInfo.outputName(for: pdf.lastPathComponent))
    }
}

/// PDF in, translated CBZ out. Runs off the main actor.
final class TranslationPipeline: @unchecked Sendable {
    typealias Progress = @Sendable (_ page: Int, _ total: Int, _ original: CGImage?, _ translated: CGImage?) async -> Void

    private let settings: PipelineSettings
    private let client: OllamaClient
    private let disableThinking: Bool

    init(settings: PipelineSettings, client: OllamaClient, disableThinking: Bool) {
        self.settings = settings
        self.client = client
        self.disableThinking = disableThinking
    }

    func process(pdf: URL, output: URL, progress: Progress) async throws {
        guard let document = PDFDocument(url: pdf) else { throw ImagingError.cannotOpenPDF }
        let total = document.pageCount
        await progress(0, total, nil, nil)

        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let partial = output.deletingLastPathComponent()
            .appendingPathComponent(".\(output.lastPathComponent).part")
        let writer = try ZipWriter(url: partial)
        var finished = false
        defer {
            if !finished { try? FileManager.default.removeItem(at: partial) }
        }

        var context: [(source: String, translation: String)] = []
        var written = 0
        for index in 0..<total {
            try Task.checkCancellation()
            guard let page = document.page(at: index),
                  let original = PDFRasterizer.render(page, longSide: settings.longSide) else { continue }

            var result = original
            let lines = try TextRecognizer.recognize(original)
            let blocks = TextBlockGrouper.group(lines)
            if !blocks.isEmpty {
                let sources = blocks.map(\.text)
                let translations = try await translate(sources, context: context)
                context = Array(zip(sources, translations).map { (source: $0, translation: $1) }.suffix(10))
                if let editor = PageEditor(image: original, style: settings.style),
                   let edited = editor.apply(blocks: blocks, translations: translations) {
                    result = edited
                }
            }

            written += 1
            let jpeg = try ImageEncoding.jpeg(result, quality: settings.jpegQuality)
            try writer.add(name: String(format: "%04d.jpg", written), contents: jpeg)
            await progress(index + 1, total, original, result)
        }

        let title = pdf.deletingPathExtension().lastPathComponent
        let info = ComicInfo.xml(title: title, pageCount: written, rightToLeft: settings.rightToLeft)
        try writer.add(name: "ComicInfo.xml", contents: Data(info.utf8))
        try writer.finish()

        if FileManager.default.fileExists(atPath: output.path) {
            try FileManager.default.removeItem(at: output)
        }
        try FileManager.default.moveItem(at: partial, to: output)
        finished = true
    }

    /// Translates one page; retries once if some lines come back missing,
    /// then keeps the English text for whatever is still missing.
    private func translate(_ sources: [String], context: [(source: String, translation: String)]) async throws -> [String] {
        let prompt = TranslationPrompt.user(blocks: sources, previous: settings.useContext ? context : [])
        var best = [String?](repeating: nil, count: sources.count)
        for _ in 0..<2 {
            try Task.checkCancellation()
            let answer = try await client.chat(model: settings.model, system: TranslationPrompt.system,
                                               user: prompt, disableThinking: disableThinking)
            let parsed = TranslationPrompt.parse(answer, count: sources.count)
            if parsed.compactMap({ $0 }).count > best.compactMap({ $0 }).count { best = parsed }
            if !best.contains(where: { $0 == nil }) { break }
        }
        return zip(best, sources).map { $0 ?? $1 }
    }
}

enum OllamaLauncher {
    static func isLocal(_ url: URL) -> Bool {
        ["localhost", "127.0.0.1", "::1"].contains(url.host?.lowercased() ?? "")
    }

    /// Starts Ollama (the app, or `ollama serve` from Homebrew) if it is not
    /// answering, then waits up to 15 seconds for it.
    static func ensureRunning(_ client: OllamaClient) async -> Bool {
        if (try? await client.version()) != nil { return true }
        guard isLocal(client.baseURL), launch() else { return false }
        for _ in 0..<30 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if (try? await client.version()) != nil { return true }
        }
        return false
    }

    private static func launch() -> Bool {
        let app = URL(fileURLWithPath: "/Applications/Ollama.app")
        if FileManager.default.fileExists(atPath: app.path) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, _ in }
            return true
        }
        for path in ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]
        where FileManager.default.isExecutableFile(atPath: path) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ["serve"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            if (try? process.run()) != nil { return true }
        }
        return false
    }
}
