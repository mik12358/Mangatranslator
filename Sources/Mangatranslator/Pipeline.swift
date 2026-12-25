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
    static let outputFormat = "outputFormat"
    static let recoverWithLocalModel = "recoverWithLocalModel"
    static let exportsFolder = "exportsFolder"
    static let exportSplit = "exportSplit"
    static let exportSplitPages = "exportSplitPages"
    static let exportGlossary = "exportGlossary"
    static let exportSeriesNotes = "exportSeriesNotes"

    static let checkForUpdates = "checkForUpdates"
    static let lastUpdateCheck = "lastUpdateCheck"
    static let latestVersion = "latestVersion"
    static let skippedVersion = "skippedVersion"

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
        autoStartOllama: false,
        sourceLanguage: "en",
        targetLanguage: "it",
        keepSounds: true,
        outputFormat: "cbz",
        recoverWithLocalModel: true,
        exportsFolder: "",
        exportSplit: false,
        exportSplitPages: 50,
        exportGlossary: true,
        exportSeriesNotes: true,
        checkForUpdates: true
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
    var outputFormat: OutputFormat
    /// Translate the balloons an external LLM skipped with the local model.
    var recoverWithLocalModel: Bool
    /// Words and sounds not to translate (global list).
    var keepList = KeepList()

    /// Whether a balloon is left as it is: the keep list decides first,
    /// then the sound rule.
    func keepsBalloon(_ text: String) -> Bool {
        keepList.decision(forBalloon: text) ?? (keepSounds && Interjection.isSoundOnly(text, sourceCode: source.code))
    }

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
            ollamaURL: OllamaClient.address(from: defaults.string(forKey: SettingsKey.ollamaURL) ?? "")
                ?? OllamaClient.defaultURL,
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
            keepSounds: defaults.bool(forKey: SettingsKey.keepSounds),
            outputFormat: OutputFormat(rawValue: defaults.string(forKey: SettingsKey.outputFormat) ?? "") ?? .cbz,
            recoverWithLocalModel: defaults.bool(forKey: SettingsKey.recoverWithLocalModel),
            keepList: KeepStore.load()
        )
    }

    /// The same settings for the languages of an export, which may differ
    /// from those chosen now.
    func using(source: Language, target: Language, defaults: UserDefaults = .standard) -> PipelineSettings {
        var copy = self
        copy.source = source
        copy.target = target
        copy.style = LetteringStyle(fontName: style.fontName,
                                    uppercase: defaults.bool(forKey: SettingsKey.uppercase) && target.hasLetterCase,
                                    localeCode: target.code, wordsUseSpaces: target.usesSpaces)
        return copy
    }

    /// Full books go to the library (or next to the PDF); partial ones to
    /// the samples folder, named after the scope and `label` (the model, or
    /// "external"). One URL per output format.
    func outputURLs(for pdf: URL, scope: TranslationScope, label: String) -> [URL] {
        outputFormat.extensions.map { ext in
            if scope.isPartial {
                return samplesFolder.appendingPathComponent(
                    ComicInfo.partialName(for: pdf.lastPathComponent, scope: scope, model: label,
                                          target: target, fileExtension: ext))
            }
            let folder = outputFolder ?? pdf.deletingLastPathComponent()
            return folder.appendingPathComponent(
                ComicInfo.outputName(for: pdf.lastPathComponent, target: target, fileExtension: ext))
        }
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
    /// Done in an earlier run and reused.
    var reused = false
}

enum PipelineEvent {
    case started(pages: Int)
    case stage(page: Int, total: Int, PipelineStage, detail: String)
    case pageFinished(PageResult)
    /// A page read for an export (no translation).
    case pageAnalysed(seconds: TimeInterval)
    case log(LogEntry.Level, String)
}

enum PipelineError: LocalizedError {
    case noPages
    case nothingRendered

    var errorDescription: String? {
        switch self {
        case .noPages: return "The chosen pages are not in this PDF."
        case .nothingRendered: return "None of the pages could be rendered, so no file was written."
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
            let answer = await client.supportsThinking(model: model)
            disableThinking = answer ?? false
            thinkingModels[model] = answer
        }
        let prompt = TranslationPrompt.user(blocks: sources, previous: settings.useContext ? context : [],
                                            keep: settings.keepList.keptWords(in: sources))
        var best = [String?](repeating: nil, count: sources.count)
        var attempts = 0
        while attempts < 2 {
            try Task.checkCancellation()
            attempts += 1
            let answer = try await ask(model, system: TranslationPrompt.system(from: settings.source, to: settings.target),
                                       user: prompt, disableThinking: disableThinking)
            let parsed = TranslationPrompt.parse(answer, count: sources.count)
            best = TranslationPrompt.merge(best, parsed)
            if !best.contains(where: { $0 == nil }) { break }
        }
        let missing = best.filter { $0 == nil }.count
        return Translation(texts: zip(best, sources).map { $0 ?? $1 }, missing: missing, attempts: attempts)
    }

    /// One request; tried again once when the failure looks temporary, so
    /// that a hiccup does not stop a whole book.
    private func ask(_ model: String, system: String, user: String, disableThinking: Bool) async throws -> String {
        do {
            return try await client.chat(model: model, system: system, user: user, disableThinking: disableThinking)
        } catch where OllamaClient.isTransient(error) {
            try await Task.sleep(for: .seconds(3))
            return try await client.chat(model: model, system: system, user: user, disableThinking: disableThinking)
        }
    }

    /// Leaves sounds out (when enabled), translates the rest, and marks
    /// what the model did not translate.
    func translatePage(_ blocks: [TextBlock], context: [(source: String, translation: String)],
                       model: String) async throws -> PageTranslation {
        let sources = blocks.map(\.text)
        let isSound = sources.map { settings.keepsBalloon($0) }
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

/// Where the translations come from.
enum TranslationSource {
    /// The local Ollama model.
    case local
    /// A reply from an external LLM for an exported book. Balloons it
    /// skipped are translated with the local model when `recoverLocally`.
    case external(manifest: ExportManifest, replies: [String: String], recoverLocally: Bool)

    var isExternal: Bool {
        if case .external = self { return true }
        return false
    }
}

/// PDF in, translated CBZ and/or PDF out. Runs off the main actor.
///
/// Every finished page is saved in a work folder; translating the same book
/// again with the same settings reuses those pages and continues.
final class TranslationPipeline: @unchecked Sendable {
    typealias Events = @Sendable (PipelineEvent) async -> Void

    private let settings: PipelineSettings
    private let processor: PageProcessor

    init(settings: PipelineSettings, client: OllamaClient) {
        self.settings = settings
        self.processor = PageProcessor(settings: settings, client: client)
    }

    // MARK: - Translating

    /// Returns the ID of the editable copy of the finished book.
    @discardableResult
    func process(pdf: URL, bookKey: String, scope: TranslationScope, outputs: [URL],
                 source: TranslationSource, events: Events) async throws -> String? {
        guard let document = PDFDocument(url: pdf) else { throw ImagingError.cannotOpenPDF }
        guard !document.isLocked else { throw ImagingError.locked }
        let title = pdf.deletingPathExtension().lastPathComponent
        let bookStart = Date()

        // Pages, render size and the label used in logs and names.
        let pageNumbers: [Int]
        let longSide: CGFloat
        let label: String
        var manifestPages: [Int: ExportPage] = [:]
        var replyDigest = ""
        switch source {
        case .local:
            pageNumbers = scope.pageIndices(pageCount: document.pageCount).map { $0 + 1 }
            longSide = settings.longSide
            label = settings.model
        case let .external(manifest, replies, _):
            pageNumbers = manifest.pages.map(\.pageNumber).filter { $0 <= document.pageCount }
            longSide = CGFloat(manifest.longSide)
            label = "external"
            for page in manifest.pages { manifestPages[page.pageNumber] = page }
            replyDigest = StableHash.fingerprint(replies.keys.sorted().map { "\($0)=\(replies[$0] ?? "")" })
        }
        guard !pageNumbers.isEmpty else { throw PipelineError.noPages }
        // A folder that cannot be created is found now, not after hours of work.
        for output in outputs {
            try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        }

        let corrections = CorrectionStore.load(bookKey: bookKey, target: settings.target.code)
        if !corrections.isEmpty {
            await events(.log(.info, "“\(title)” has \(corrections.lines.count) hand corrections: they replace "
                              + "the translation of those balloons."))
        }

        // Resume what was done with the same settings; otherwise start over.
        let fingerprint = StableHash.fingerprint([
            label, replyDigest, settings.source.code, settings.target.code, "\(Int(longSide))",
            "\(settings.jpegQuality)", "\(settings.keepSounds)", settings.style.fontName,
            "\(settings.style.uppercase)", scope.label, "\(settings.useContext)", settings.keepList.digest,
            corrections.digest
        ])
        let work = WorkFolder(bookKey: bookKey, scope: scope, target: settings.target)
        var state = work.load() ?? ResumeState(fingerprint: fingerprint)
        if state.fingerprint != fingerprint {
            if !state.pages.isEmpty {
                await events(.log(.info, "The settings changed since “\(title)” was interrupted: starting over."))
            }
            work.remove()
            state = ResumeState(fingerprint: fingerprint)
        }
        let reusable = pageNumbers.filter { number in
            state.record(for: number).map { FileManager.default.fileExists(atPath: work.file($0.file).path) } ?? false
        }

        await events(.started(pages: pageNumbers.count))
        var startLine = "Started “\(title)”: \(pageNumbers.count) of \(document.pageCount) pages "
            + "(\(scope.label.lowercased())), \(settings.source.name) → \(settings.target.name), "
        if case let .external(manifest, replies, _) = source {
            startLine += "external translation: \(replies.count) lines read for \(manifest.balloonCount) balloons"
        } else {
            startLine += "model \(settings.model)"
        }
        await events(.log(.info, startLine))
        if !reusable.isEmpty {
            await events(.log(.info, "Resuming: \(reusable.count) pages were done in an earlier run and are reused."))
        }

        var context: [(source: String, translation: String)] = state.context.compactMap {
            $0.count == 2 ? (source: $0[0], translation: $0[1]) : nil
        }
        var untranslatedTotal = 0
        var recoveredTotal = 0
        var noTextPages = 0
        var soundsTotal = 0
        for (offset, pageNumber) in pageNumbers.enumerated() {
            try Task.checkCancellation()
            let ordinal = offset + 1
            let pageStart = Date()

            if let record = state.record(for: pageNumber),
               let jpeg = PageFile.read(work.file(record.file)) {
                await events(.pageFinished(PageResult(
                    ordinal: ordinal, total: pageNumbers.count, pageNumber: pageNumber, seconds: record.seconds,
                    jpeg: jpeg, thumbnail: ImageEncoding.decode(jpeg).flatMap { ImageEncoding.thumbnail($0, maxSide: 240) },
                    imageSize: CGSize(width: record.width, height: record.height),
                    balloons: record.balloons.map(BalloonInfo.init(record:)), reused: true)))
                continue
            }

            await events(.stage(page: ordinal, total: pageNumbers.count, .rendering, detail: "Page \(pageNumber)"))
            guard let page = document.page(at: pageNumber - 1),
                  let original = autoreleasepool(invoking: { PDFRasterizer.render(page, longSide: longSide) }) else {
                await events(.log(.warning, "Page \(pageNumber) could not be rendered and was skipped."))
                continue
            }

            let blocks: [TextBlock]
            if source.isExternal {
                if let page = manifestPages[pageNumber], abs(page.width - Double(original.width)) > 2
                    || abs(page.height - Double(original.height)) > 2 {
                    await events(.log(.warning, "Page \(pageNumber): its size changed since the export, so the text may "
                                      + "be out of place. Export the book again if it is."))
                }
                blocks = manifestPages[pageNumber]?.balloons.map(\.block) ?? []
            } else {
                await events(.stage(page: ordinal, total: pageNumbers.count, .readingText, detail: "Page \(pageNumber)"))
                blocks = try autoreleasepool { try processor.readBlocks(original) }
            }

            var result = original
            var records: [BalloonRecord] = []
            if blocks.isEmpty {
                noTextPages += 1
                await events(.log(.info, "Page \(pageNumber): no text found; kept as it is, without asking the model."))
            } else {
                let count = blocks.count == 1 ? "1 balloon" : "\(blocks.count) balloons"
                await events(.stage(page: ordinal, total: pageNumbers.count, .translating,
                                    detail: source.isExternal ? "\(count) from the external translation" : "\(count) with \(settings.model)"))
                var translation: PageProcessor.PageTranslation
                switch source {
                case .local:
                    translation = try await processor.translatePage(blocks, context: context, model: settings.model)
                    if translation.attempts > 1 {
                        await events(.log(.warning, "Page \(pageNumber): the model's reply was incomplete; asked again."))
                    }
                case let .external(_, replies, recoverLocally):
                    let stored = manifestPages[pageNumber]?.balloons ?? []
                    let (external, recovered) = try await externalTranslation(
                        stored: stored, blocks: blocks, replies: replies, recoverLocally: recoverLocally, context: context)
                    translation = external
                    if !recovered.isEmpty {
                        recoveredTotal += recovered.count
                        await events(.log(.info, "Page \(pageNumber): \(recovered.count) balloons missing from the "
                                          + "external reply were translated locally (\(recovered.joined(separator: ", ")))."))
                    }
                }
                if !corrections.isEmpty {
                    let ids = blocks.indices.map { BalloonID.make(page: pageNumber, index: $0 + 1) }
                    let fixed = corrections.apply(ids: ids, sources: blocks.map(\.text), texts: translation.texts,
                                                  kinds: translation.kinds.map(\.record))
                    if !fixed.unmatched.isEmpty {
                        await events(.log(.warning, "Page \(pageNumber): \(fixed.unmatched.count) hand "
                                          + (fixed.unmatched.count == 1 ? "correction no longer matches" : "corrections no longer match")
                                          + " a balloon and could not be applied."))
                    }
                    if fixed.changed > 0 {
                        translation = PageProcessor.PageTranslation(
                            texts: fixed.texts, kinds: fixed.kinds.map(BalloonInfo.Kind.init(record:)),
                            attempts: translation.attempts)
                    }
                }
                if translation.sounds > 0 {
                    soundsTotal += translation.sounds
                    let kept = blocks.indices.filter { translation.kinds[$0] == .sound }
                        .map { "“\(blocks[$0].text)”" }.joined(separator: ", ")
                    await events(.log(.info, "Page \(pageNumber): left \(translation.sounds) "
                                      + (translation.sounds == 1 ? "sound as it is" : "sounds as they are") + ": \(kept)."))
                }
                if translation.missing > 0 {
                    untranslatedTotal += translation.missing
                    await events(.log(.warning, "Page \(pageNumber): \(translation.missing) of \(blocks.count) "
                                      + (blocks.count == 1 ? "balloon" : "balloons") + " left untranslated."))
                }
                let translatedPairs = blocks.indices
                    .filter { translation.kinds[$0] == .translated }
                    .map { (source: blocks[$0].text, translation: translation.texts[$0]) }
                context = Array((context + translatedPairs).suffix(10))

                await events(.stage(page: ordinal, total: pageNumbers.count, .lettering, detail: count))
                result = autoreleasepool { [translation] in
                    processor.letter(original, blocks: blocks, translation: translation)
                }
                records = blocks.indices.map { index in
                    BalloonRecord(id: BalloonID.make(page: pageNumber, index: index + 1), block: blocks[index],
                                  translation: translation.texts[index], kind: translation.kinds[index].record)
                }
            }

            await events(.stage(page: ordinal, total: pageNumbers.count, .saving, detail: "Page \(pageNumber)"))
            let jpeg = try autoreleasepool { [result] in try ImageEncoding.jpeg(result, quality: settings.jpegQuality) }
            let fileName = String(format: "%04d.jpg", pageNumber)
            try FileManager.default.createDirectory(at: work.url, withIntermediateDirectories: true)
            try jpeg.write(to: work.file(fileName), options: .atomic)
            let points = PDFRasterizer.pointSize(page)
            let seconds = Date().timeIntervalSince(pageStart)
            state.add(PageRecord(pageNumber: pageNumber, file: fileName,
                                 width: Double(result.width), height: Double(result.height),
                                 pointWidth: Double(points.width), pointHeight: Double(points.height),
                                 seconds: seconds, balloons: records))
            state.context = context.map { [$0.source, $0.translation] }
            try work.save(state)

            await events(.pageFinished(PageResult(
                ordinal: ordinal, total: pageNumbers.count, pageNumber: pageNumber, seconds: seconds,
                jpeg: PageFile.read(work.file(fileName)) ?? jpeg, thumbnail: ImageEncoding.thumbnail(result, maxSide: 240),
                imageSize: CGSize(width: result.width, height: result.height),
                balloons: records.map(BalloonInfo.init(record:)), reused: false)))
        }

        // Assemble the outputs from the work folder, in page order.
        let done = pageNumbers.compactMap { state.record(for: $0) }
            .filter { FileManager.default.fileExists(atPath: work.file($0.file).path) }
        guard !done.isEmpty else { throw PipelineError.nothingRendered }
        for output in outputs {
            await events(.stage(page: pageNumbers.count, total: pageNumbers.count, .saving,
                                detail: "Writing \(output.lastPathComponent)"))
            if output.pathExtension.lowercased() == "pdf" {
                try OutputWriter.writePDF(pages: done.map { (jpeg: work.file($0.file), size: CGSize(width: $0.pointWidth, height: $0.pointHeight)) },
                                          to: output, title: title)
            } else {
                let info = ComicInfo.xml(title: title, pageCount: done.count, rightToLeft: settings.rightToLeft,
                                         language: settings.target)
                try OutputWriter.writeCBZ(pages: done.map { work.file($0.file) }, to: output, comicInfo: info)
            }
        }
        // Keep the pages for hand corrections in this session (and later, if saved).
        let editableID = EditableBook.makeID(bookKey: bookKey, scopeLabel: scope.label,
                                             targetCode: settings.target.code, label: label)
        let book = EditableBook(id: editableID, bookKey: bookKey, title: title, pdfPath: pdf.standardizedFileURL.path,
                                scopeLabel: scope.label, label: label, sourceCode: settings.source.code,
                                targetCode: settings.target.code, longSide: Double(longSide),
                                fontName: settings.style.fontName, uppercase: settings.style.uppercase,
                                jpegQuality: settings.jpegQuality, rightToLeft: settings.rightToLeft,
                                outputs: outputs.map(\.path), pages: done)
        var kept: String?
        do {
            try EditableStore.keep(work: work, book: book)
            kept = editableID
        } catch {
            work.remove()
            await events(.log(.warning, "The pages of “\(title)” could not be kept for corrections: "
                              + error.localizedDescription))
        }

        let elapsed = Date().timeIntervalSince(bookStart)
        let fresh = max(1, done.count - reusable.count)
        var summary = "Finished “\(title)” in \(ProgressEstimator.format(elapsed)) "
            + "(\(String(format: "%.1f", elapsed / Double(fresh))) s per page): "
            + outputs.map(\.lastPathComponent).joined(separator: ", ") + "."
        func were(_ count: Int, _ noun: String, _ rest: String) -> String {
            count == 1 ? " 1 \(noun) was" + rest : " \(count) \(noun)s were" + rest
        }
        if noTextPages == 1 { summary += " 1 page without text was kept without asking the model." }
        if noTextPages > 1 { summary += " \(noTextPages) pages without text were kept without asking the model." }
        if soundsTotal > 0 { summary += were(soundsTotal, "sound", " left unchanged.") }
        if recoveredTotal > 0 { summary += were(recoveredTotal, "balloon", " translated locally.") }
        if untranslatedTotal > 0 { summary += were(untranslatedTotal, "balloon", " left untranslated.") }
        let lost = pageNumbers.count - done.count
        if lost > 0 { summary += " " + (lost == 1 ? "1 page is missing" : "\(lost) pages are missing") + ": it could not be rendered." }
        await events(.log(lost > 0 ? .warning : .info, summary))
        return kept
    }

    /// Takes the external translation for each balloon; balloons it skipped
    /// are translated with the local model when allowed, with the page's
    /// external lines as context.
    private func externalTranslation(stored: [BalloonRecord], blocks: [TextBlock], replies: [String: String],
                                     recoverLocally: Bool, context: [(source: String, translation: String)])
        async throws -> (PageProcessor.PageTranslation, [String]) {
        var texts = blocks.map(\.text)
        var kinds = [BalloonInfo.Kind](repeating: .untranslated, count: blocks.count)
        var missing: [Int] = []
        for index in blocks.indices {
            let record = index < stored.count ? stored[index] : nil
            if record?.kind == .sound {
                kinds[index] = .sound
            } else if let id = record?.id, let text = replies[id] {
                texts[index] = text
                kinds[index] = .translated
            } else {
                missing.append(index)
            }
        }
        var recovered: [String] = []
        if recoverLocally, !missing.isEmpty {
            let pagePairs = blocks.indices.filter { kinds[$0] == .translated }
                .map { (source: blocks[$0].text, translation: texts[$0]) }
            let local = try await processor.translate(missing.map { blocks[$0].text },
                                                      context: Array((context + pagePairs).suffix(12)),
                                                      model: settings.model)
            for (offset, index) in missing.enumerated() where local.texts[offset] != blocks[index].text {
                texts[index] = local.texts[offset]
                kinds[index] = .translated
                recovered.append(index < stored.count ? stored[index].id : "#\(index + 1)")
            }
        }
        return (PageProcessor.PageTranslation(texts: texts, kinds: kinds, attempts: 1), recovered)
    }

    // MARK: - Exporting

    /// Reads the text of the chosen pages (render, OCR, balloons) and returns
    /// the manifest for an external translation. Nothing is translated.
    func export(pdf: URL, bookKey: String, scope: TranslationScope, events: Events) async throws -> ExportManifest {
        guard let document = PDFDocument(url: pdf) else { throw ImagingError.cannotOpenPDF }
        guard !document.isLocked else { throw ImagingError.locked }
        let indices = scope.pageIndices(pageCount: document.pageCount)
        guard !indices.isEmpty else { throw PipelineError.noPages }
        let title = pdf.deletingPathExtension().lastPathComponent
        await events(.started(pages: indices.count))
        await events(.log(.info, "Reading the text of “\(title)” for an external translation: \(indices.count) pages."))

        var pages: [ExportPage] = []
        for (offset, index) in indices.enumerated() {
            try Task.checkCancellation()
            let start = Date()
            let pageNumber = index + 1
            await events(.stage(page: offset + 1, total: indices.count, .rendering, detail: "Page \(pageNumber)"))
            guard let page = document.page(at: index), let image = autoreleasepool(invoking: { PDFRasterizer.render(page, longSide: settings.longSide) }) else {
                await events(.log(.warning, "Page \(pageNumber) could not be rendered and was skipped."))
                continue
            }
            await events(.stage(page: offset + 1, total: indices.count, .readingText, detail: "Page \(pageNumber)"))
            let blocks = try autoreleasepool { try processor.readBlocks(image) }
            let balloons = blocks.enumerated().map { position, block -> BalloonRecord in
                let sound = settings.keepsBalloon(block.text)
                let limit = sound ? nil : ExternalTranslation.maxCharacters(
                    width: Double(block.rect.width), height: Double(block.rect.height), lineHeight: Double(block.lineHeight))
                return BalloonRecord(id: BalloonID.make(page: pageNumber, index: position + 1), block: block,
                                     kind: sound ? .sound : nil, maxCharacters: limit)
            }
            pages.append(ExportPage(pageNumber: pageNumber, width: Double(image.width), height: Double(image.height),
                                    balloons: balloons))
            await events(.pageAnalysed(seconds: Date().timeIntervalSince(start)))
        }
        return ExportManifest(bookKey: bookKey, title: title, pdfPath: pdf.standardizedFileURL.path,
                              sourceCode: settings.source.code, targetCode: settings.target.code,
                              scopeLabel: scope.label, longSide: Double(settings.longSide), pages: pages)
    }
}

extension BalloonInfo.Kind {
    init(record: BalloonRecord.Kind?) {
        switch record {
        case .translated: self = .translated
        case .sound: self = .sound
        default: self = .untranslated
        }
    }

    var record: BalloonRecord.Kind {
        switch self {
        case .translated: return .translated
        case .sound: return .sound
        case .untranslated: return .untranslated
        }
    }
}

extension BalloonInfo {
    init(record: BalloonRecord) {
        let kind: Kind
        switch record.kind {
        case .translated: kind = .translated
        case .sound: kind = .sound
        default: kind = .untranslated
        }
        self.init(rect: record.block.rect, source: record.source,
                  translation: record.translation ?? record.source, kind: kind)
    }
}
