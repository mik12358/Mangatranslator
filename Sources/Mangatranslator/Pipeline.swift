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
    static let samplesFolder = "samplesFolder"
    static let autoStartOllama = "autoStartOllama"
    static let sourceLanguage = "sourceLanguage"
    static let targetLanguage = "targetLanguage"
    static let keepSounds = "keepSounds"

    static let defaultModel = "gemma4:12b-it-qat"

    static let defaults: [String: Any] = [
        ollamaURL: "http://127.0.0.1:11434",
        model: defaultModel,
        fontName: "AvenirNextCondensed-DemiBold",
        uppercase: true,
        longSide: 2400,
        jpegQuality: 0.9,
        useContext: true,
        rightToLeft: true,
        overwrite: false,
        outputFolder: "",
        samplesFolder: "",
        autoStartOllama: true,
        sourceLanguage: "en",
        targetLanguage: "it",
        keepSounds: true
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
    var samplesFolder: URL
    var source: Language
    var target: Language
    /// Leave balloons that hold only a sound (grunts, sighs, laughs) untouched.
    var keepSounds: Bool

    /// Vision codes for the source language, among those this Mac can read.
    var recognitionLanguages: [String] {
        source.recognitionLanguages(supported: TextRecognizer.supportedLanguages())
    }

    static var defaultSamplesFolder: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        return documents.appendingPathComponent("Mangatranslator Samples", isDirectory: true)
    }

    static func current(_ defaults: UserDefaults = .standard) -> PipelineSettings {
        let folder = defaults.string(forKey: SettingsKey.outputFolder) ?? ""
        let samples = defaults.string(forKey: SettingsKey.samplesFolder) ?? ""
        let source = Language.with(code: defaults.string(forKey: SettingsKey.sourceLanguage) ?? "") ?? .english
        let target = Language.with(code: defaults.string(forKey: SettingsKey.targetLanguage) ?? "") ?? .italian
        return PipelineSettings(
            ollamaURL: URL(string: defaults.string(forKey: SettingsKey.ollamaURL) ?? "")
                ?? URL(string: "http://127.0.0.1:11434")!,
            model: defaults.string(forKey: SettingsKey.model) ?? SettingsKey.defaultModel,
            style: LetteringStyle(fontName: defaults.string(forKey: SettingsKey.fontName)
                                    ?? "AvenirNextCondensed-DemiBold",
                                  uppercase: defaults.bool(forKey: SettingsKey.uppercase) && target.hasLetterCase,
                                  localeCode: target.code,
                                  wordsUseSpaces: target.usesSpaces),
            longSide: CGFloat(max(1000, min(4000, defaults.integer(forKey: SettingsKey.longSide)))),
            jpegQuality: max(0.5, min(1, defaults.double(forKey: SettingsKey.jpegQuality))),
            useContext: defaults.bool(forKey: SettingsKey.useContext),
            rightToLeft: defaults.bool(forKey: SettingsKey.rightToLeft),
            overwrite: defaults.bool(forKey: SettingsKey.overwrite),
            outputFolder: folder.isEmpty ? nil : URL(fileURLWithPath: folder, isDirectory: true),
            samplesFolder: samples.isEmpty ? defaultSamplesFolder : URL(fileURLWithPath: samples, isDirectory: true),
            source: source,
            target: target,
            keepSounds: defaults.bool(forKey: SettingsKey.keepSounds)
        )
    }

    /// Full books go to the library (or next to the PDF); partial ones to
    /// the samples folder, named after the scope and the model.
    func outputURL(for pdf: URL, scope: TranslationScope) -> URL {
        if scope.isPartial {
            return samplesFolder.appendingPathComponent(
                ComicInfo.partialName(for: pdf.lastPathComponent, scope: scope, model: model, target: target))
        }
        let folder = outputFolder ?? pdf.deletingLastPathComponent()
        return folder.appendingPathComponent(ComicInfo.outputName(for: pdf.lastPathComponent, target: target))
    }
}

/// One balloon as found and translated, for the preview inspector.
struct BalloonInfo: Identifiable {
    enum Kind {
        case translated
        /// Only a sound (grunt, sigh, laugh): left as it was.
        case sound
        /// The model gave no translation: left as it was.
        case untranslated
    }

    let id = UUID()
    /// Pixels of the full-size page, origin top-left.
    let rect: CGRect
    let source: String
    let translation: String
    let kind: Kind
}

struct PageResult {
    /// Position within the pages being translated (1-based) and their count.
    let ordinal: Int
    let total: Int
    /// Page number in the PDF (1-based).
    let pageNumber: Int
    let seconds: TimeInterval
    /// The translated page as saved in the CBZ.
    let jpeg: Data
    let thumbnail: CGImage?
    /// Size in pixels of the full-size page; balloon rects refer to it.
    let imageSize: CGSize
    let balloons: [BalloonInfo]
}

enum PipelineEvent {
    case started(pages: Int)
    case stage(page: Int, total: Int, PipelineStage, detail: String)
    case pageFinished(PageResult)
    case log(LogEntry.Level, String)
}

enum PipelineError: LocalizedError {
    case noPages

    var errorDescription: String? {
        switch self {
        case .noPages: return "The chosen pages are not in this PDF."
        }
    }
}

/// The work done on one page, shared by the pipeline and the model comparison.
final class PageProcessor: @unchecked Sendable {
    struct Translation {
        let texts: [String]
        let missing: Int
        let attempts: Int
    }

    /// The whole page: what each balloon becomes.
    struct PageTranslation {
        let texts: [String]
        let kinds: [BalloonInfo.Kind]
        let attempts: Int

        var missing: Int { kinds.filter { $0 == .untranslated }.count }
        var sounds: Int { kinds.filter { $0 == .sound }.count }
    }

    let settings: PipelineSettings
    let client: OllamaClient
    private let recognitionLanguages: [String]
    private var thinkingModels: [String: Bool] = [:]

    init(settings: PipelineSettings, client: OllamaClient) {
        self.settings = settings
        self.client = client
        self.recognitionLanguages = settings.recognitionLanguages
    }

    func render(_ page: PDFPage) -> CGImage? {
        PDFRasterizer.render(page, longSide: settings.longSide)
    }

    func readBlocks(_ image: CGImage) throws -> [TextBlock] {
        let lines = try TextRecognizer.recognize(image, languages: recognitionLanguages)
        return TextBlockGrouper.group(lines, joiner: settings.source.usesSpaces ? " " : "")
    }

    /// Translates one page; asks once more if some lines come back missing,
    /// then keeps the English text for whatever is still missing.
    func translate(_ sources: [String], context: [(source: String, translation: String)],
                   model: String) async throws -> Translation {
        let disableThinking: Bool
        if let known = thinkingModels[model] {
            disableThinking = known
        } else {
            disableThinking = await client.supportsThinking(model: model)
            thinkingModels[model] = disableThinking
        }
        let prompt = TranslationPrompt.user(blocks: sources, previous: settings.useContext ? context : [])
        var best = [String?](repeating: nil, count: sources.count)
        var attempts = 0
        while attempts < 2 {
            try Task.checkCancellation()
            attempts += 1
            let answer = try await client.chat(model: model,
                                               system: TranslationPrompt.system(from: settings.source, to: settings.target),
                                               user: prompt, disableThinking: disableThinking)
            let parsed = TranslationPrompt.parse(answer, count: sources.count)
            if parsed.compactMap({ $0 }).count > best.compactMap({ $0 }).count { best = parsed }
            if !best.contains(where: { $0 == nil }) { break }
        }
        let missing = best.filter { $0 == nil }.count
        return Translation(texts: zip(best, sources).map { $0 ?? $1 }, missing: missing, attempts: attempts)
    }

    /// Leaves sounds out (when enabled), translates the rest, and marks
    /// what the model did not translate.
    func translatePage(_ blocks: [TextBlock], context: [(source: String, translation: String)],
                       model: String) async throws -> PageTranslation {
        let sources = blocks.map(\.text)
        let isSound = sources.map { settings.keepSounds && Interjection.isSoundOnly($0, sourceCode: settings.source.code) }
        let wanted = sources.indices.filter { !isSound[$0] }
        var texts = sources
        var kinds = isSound.map { $0 ? BalloonInfo.Kind.sound : .translated }
        var attempts = 0
        if !wanted.isEmpty {
            let translation = try await translate(wanted.map { sources[$0] }, context: context, model: model)
            attempts = translation.attempts
            for (offset, index) in wanted.enumerated() {
                texts[index] = translation.texts[offset]
                if translation.texts[offset] == sources[index] { kinds[index] = .untranslated }
            }
        }
        return PageTranslation(texts: texts, kinds: kinds, attempts: attempts)
    }

    /// Letters only the translated balloons; sounds and untranslated
    /// balloons keep their original lettering.
    func letter(_ image: CGImage, blocks: [TextBlock], translation: PageTranslation) -> CGImage {
        let chosen = blocks.indices.filter { translation.kinds[$0] == .translated }
        guard !chosen.isEmpty,
              let editor = PageEditor(image: image, style: settings.style),
              let edited = editor.apply(blocks: chosen.map { blocks[$0] },
                                        translations: chosen.map { translation.texts[$0] }) else { return image }
        return edited
    }

    static func balloons(_ blocks: [TextBlock], _ translation: PageTranslation) -> [BalloonInfo] {
        blocks.indices.map { index in
            BalloonInfo(rect: blocks[index].rect, source: blocks[index].text,
                        translation: translation.texts[index], kind: translation.kinds[index])
        }
    }
}

/// PDF in, translated CBZ out. Runs off the main actor.
final class TranslationPipeline: @unchecked Sendable {
    typealias Events = @Sendable (PipelineEvent) async -> Void

    private let settings: PipelineSettings
    private let processor: PageProcessor

    init(settings: PipelineSettings, client: OllamaClient) {
        self.settings = settings
        self.processor = PageProcessor(settings: settings, client: client)
    }

    func process(pdf: URL, scope: TranslationScope, output: URL, events: Events) async throws {
        guard let document = PDFDocument(url: pdf) else { throw ImagingError.cannotOpenPDF }
        let indices = scope.pageIndices(pageCount: document.pageCount)
        guard !indices.isEmpty else { throw PipelineError.noPages }
        let title = pdf.deletingPathExtension().lastPathComponent
        let bookStart = Date()

        await events(.started(pages: indices.count))
        await events(.log(.info, "Started “\(title)”: \(indices.count) of \(document.pageCount) pages "
                          + "(\(scope.label.lowercased())), \(settings.source.name) → \(settings.target.name), "
                          + "model \(settings.model)"))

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
        var keptTotal = 0
        for (offset, index) in indices.enumerated() {
            try Task.checkCancellation()
            let ordinal = offset + 1
            let pageNumber = index + 1
            let pageStart = Date()

            await events(.stage(page: ordinal, total: indices.count, .rendering, detail: "Page \(pageNumber)"))
            guard let page = document.page(at: index), let original = processor.render(page) else {
                await events(.log(.warning, "Page \(pageNumber) could not be rendered and was skipped."))
                continue
            }

            await events(.stage(page: ordinal, total: indices.count, .readingText, detail: "Page \(pageNumber)"))
            let blocks = try processor.readBlocks(original)
            var result = original
            var balloons: [BalloonInfo] = []
            if blocks.isEmpty {
                await events(.log(.info, "Page \(pageNumber): no text found."))
            } else {
                let count = blocks.count == 1 ? "1 balloon" : "\(blocks.count) balloons"
                await events(.stage(page: ordinal, total: indices.count, .translating,
                                    detail: "\(count) with \(settings.model)"))
                let translation = try await processor.translatePage(blocks, context: context, model: settings.model)
                if translation.sounds > 0 {
                    let kept = blocks.indices.filter { translation.kinds[$0] == .sound }
                        .map { "“\(blocks[$0].text)”" }.joined(separator: ", ")
                    await events(.log(.info, "Page \(pageNumber): left \(translation.sounds) sound"
                                      + (translation.sounds == 1 ? "" : "s") + " as \(translation.sounds == 1 ? "it is" : "they are"): \(kept)."))
                }
                if translation.attempts > 1 {
                    await events(.log(.warning, "Page \(pageNumber): the model's reply was incomplete; asked again."))
                }
                if translation.missing > 0 {
                    keptTotal += translation.missing
                    await events(.log(.warning, "Page \(pageNumber): \(translation.missing) of \(blocks.count) "
                                      + "balloons left untranslated."))
                }
                let translatedPairs = blocks.indices
                    .filter { translation.kinds[$0] == .translated }
                    .map { (source: blocks[$0].text, translation: translation.texts[$0]) }
                context = Array((context + translatedPairs).suffix(10))

                await events(.stage(page: ordinal, total: indices.count, .lettering, detail: count))
                result = processor.letter(original, blocks: blocks, translation: translation)
                balloons = PageProcessor.balloons(blocks, translation)
            }

            await events(.stage(page: ordinal, total: indices.count, .saving, detail: "Page \(pageNumber)"))
            written += 1
            let jpeg = try ImageEncoding.jpeg(result, quality: settings.jpegQuality)
            try writer.add(name: String(format: "%04d.jpg", written), contents: jpeg)

            await events(.pageFinished(PageResult(
                ordinal: ordinal, total: indices.count, pageNumber: pageNumber,
                seconds: Date().timeIntervalSince(pageStart),
                jpeg: jpeg, thumbnail: ImageEncoding.thumbnail(result, maxSide: 240),
                imageSize: CGSize(width: result.width, height: result.height), balloons: balloons)))
        }

        let info = ComicInfo.xml(title: title, pageCount: written, rightToLeft: settings.rightToLeft,
                                 language: settings.target)
        try writer.add(name: "ComicInfo.xml", contents: Data(info.utf8))
        try writer.finish()

        if FileManager.default.fileExists(atPath: output.path) {
            try FileManager.default.removeItem(at: output)
        }
        try FileManager.default.moveItem(at: partial, to: output)
        finished = true

        let elapsed = Date().timeIntervalSince(bookStart)
        let perPage = written > 0 ? elapsed / Double(written) : 0
        var summary = "Finished “\(title)” in \(ProgressEstimator.format(elapsed)) "
            + "(\(String(format: "%.1f", perPage)) s per page): \(output.lastPathComponent)"
        if keptTotal > 0 { summary += ". \(keptTotal) balloons left untranslated." }
        await events(.log(.info, summary))
    }
}
