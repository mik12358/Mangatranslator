import AppKit
import Foundation
import MangaCore
import PDFKit

/// Translates one page with two models, one after the other, to compare them.
@MainActor
final class CompareModel: ObservableObject {
    struct Result {
        let model: String
        let image: CGImage
        let texts: [String]
        let missing: Int
        let seconds: TimeInterval
    }

    @Published private(set) var pdf: URL?
    @Published private(set) var pageCount = 0
    @Published var pageNumber = 1
    @Published private(set) var preview: CGImage?
    @Published var modelA = ""
    @Published var modelB = ""
    @Published private(set) var sources: [String] = []
    @Published private(set) var original: CGImage?
    @Published private(set) var resultA: Result?
    @Published private(set) var resultB: Result?
    @Published private(set) var status: String?
    @Published private(set) var isRunning = false {
        didSet { awake.set(isRunning, reason: "Comparing models") }
    }
    private let awake = KeepAwake()

    private var document: PDFDocument?
    private var task: Task<Void, Never>?

    func choose(_ url: URL) {
        guard !isRunning else { return }
        guard let document = PDFDocument(url: url) else {
            status = "“\(url.lastPathComponent)” could not be opened as a PDF."
            return
        }
        self.document = document
        pdf = url
        pageCount = document.pageCount
        pageNumber = min(max(1, pageNumber), max(1, pageCount))
        clearResults()
        updatePreview()
    }

    func updatePreview() {
        guard let document, let page = document.page(at: pageNumber - 1) else {
            preview = nil
            return
        }
        preview = PDFRasterizer.render(page, longSide: 900)
    }

    func clearResults() {
        sources = []
        original = nil
        resultA = nil
        resultB = nil
        status = nil
    }

    func stop() {
        task?.cancel()
    }

    func run(app: AppModel) {
        guard !isRunning, let document, let page = document.page(at: pageNumber - 1) else { return }
        let models = [modelA, modelB]
        guard models.allSatisfy({ !$0.isEmpty }) else {
            status = "Choose two models."
            return
        }
        clearResults()
        isRunning = true
        let settings = PipelineSettings.current()
        let pageNumber = self.pageNumber
        let title = pdf?.deletingPathExtension().lastPathComponent ?? ""
        task = Task { [weak self] in
            await self?.compare(page: page, pageNumber: pageNumber, title: title,
                                models: models, settings: settings, app: app)
        }
    }

    private func compare(page: PDFPage, pageNumber: Int, title: String, models: [String],
                         settings: PipelineSettings, app: AppModel) async {
        defer { isRunning = false }
        let client = OllamaClient(baseURL: settings.ollamaURL)
        let processor = PageProcessor(settings: settings, client: client)

        status = "Checking Ollama…"
        await app.prepareOllama()
        guard case .ready = app.ollamaState else {
            status = "Ollama is not running. Click Start Ollama in the main window, then compare again."
            return
        }
        if let missing = models.first(where: { !app.isInstalled($0) }) {
            status = "\(missing) is not installed in Ollama."
            return
        }

        status = "Reading text…"
        // Rendering, OCR and lettering run off the main thread to keep the window responsive.
        guard let image = await Task.detached(operation: { processor.render(page) }).value else {
            status = "The page could not be rendered."
            return
        }
        original = image
        let blocks: [TextBlock]
        do {
            blocks = try await Task.detached(operation: { try processor.readBlocks(image) }).value
        } catch {
            status = "The text could not be read: \(error.localizedDescription)"
            return
        }
        guard !blocks.isEmpty else {
            status = "No text found on this page. Choose another page."
            return
        }
        sources = blocks.map(\.text)
        app.log.add(.info, "Comparing \(models[0]) and \(models[1]) on “\(title)”, page \(pageNumber) "
                    + "(\(blocks.count) balloons).")

        for (index, model) in models.enumerated() {
            if Task.isCancelled { status = "Stopped."; return }
            // Free memory first: two 7–8 GB models do not fit together in 16 GB.
            for loaded in (try? await client.runningModels()) ?? [] where !OllamaClient.sameModel(loaded.name, model) {
                status = "Unloading \(loaded.name)…"
                try? await client.unload(model: loaded.name)
            }
            status = "Translating with \(model)… (the first request also loads the model)"
            let start = Date()
            do {
                let translation = try await processor.translatePage(blocks, context: [], model: model)
                let seconds = Date().timeIntervalSince(start)
                let lettered = await Task.detached(operation: {
                    processor.letter(image, blocks: blocks, translation: translation)
                }).value
                let result = Result(model: model, image: lettered, texts: translation.texts,
                                    missing: translation.missing, seconds: seconds)
                if index == 0 { resultA = result } else { resultB = result }
                app.log.add(.info, "\(model): \(String(format: "%.1f", seconds)) s, "
                            + "\(translation.missing) balloons left untranslated, \(translation.sounds) sounds left as they are.")
            } catch {
                if Task.isCancelled {
                    status = "Stopped."
                    return
                }
                status = "\(model) failed: \(error.localizedDescription)"
                app.log.add(.error, "Comparison with \(model) failed: \(error.localizedDescription)")
                return
            }
        }
        status = "Done. The times include loading each model into memory."
        await app.refreshStatus()
    }
}
