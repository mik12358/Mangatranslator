import Foundation
import MangaCore

/// The global list of words not to translate, and the search that suggests them.
extension AppModel {
    func saveKeepList() {
        do {
            try KeepStore.save(keepList)
        } catch {
            log.add(.warning, "The list of words to keep could not be saved: \(error.localizedDescription)")
        }
    }

    /// Reads the balloons of the books and suggests words to keep: first by
    /// rules, then sorted by the local model when Ollama is running.
    func findKeepWords(in ids: Set<Job.ID>) {
        guard !isRunning else { return }
        let books = jobs.filter { ids.contains($0.id) }
        guard !books.isEmpty else {
            log.add(.warning, "Choose one or more books in the list first.")
            return
        }
        isRunning = true
        let settings = self.settings
        runTask = Task { [weak self] in
            await self?.scanForKeepWords(books, settings: settings)
        }
    }

    private func scanForKeepWords(_ books: [Job], settings: PipelineSettings) async {
        defer {
            isRunning = false
            runTask = nil
            progress?.stage = nil
        }
        var state = RunProgress()
        state.bookCount = books.count
        state.pagesPlanned = books.reduce(0) { $0 + $1.plannedPages }
        progress = state
        log.add(.info, "Looking for words to keep in \(books.count) book\(books.count == 1 ? "" : "s").")

        let pipeline = TranslationPipeline(settings: settings, client: OllamaClient(baseURL: settings.ollamaURL))
        var texts: [String] = []
        for book in books {
            if Task.isCancelled { break }
            progress?.bookIndex += 1
            progress?.bookTitle = book.title
            progress?.page = 0
            progress?.pages = book.plannedPages
            progress?.bookPagesDone = 0
            if let manifest = ExportStore.load(bookKey: book.bookKey) {
                texts += manifest.pages.flatMap(\.balloons).map(\.source)
                progress?.pagesDone += book.plannedPages
                log.add(.info, "“\(book.title)”: used the text already read for its export.")
                continue
            }
            let id = book.id
            do {
                let manifest = try await pipeline.export(pdf: book.url, bookKey: book.bookKey, scope: book.scope) {
                    [weak self] event in await self?.handle(event, for: id)
                }
                texts += manifest.pages.flatMap(\.balloons).map(\.source)
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled {
                    log.add(.warning, "Stopped looking for words to keep.")
                    return
                }
                log.add(.error, "“\(book.title)” could not be read: \(error.localizedDescription)")
            }
        }
        guard !Task.isCancelled else {
            log.add(.warning, "Stopped looking for words to keep.")
            return
        }

        var found = KeepCandidates.collect(texts, sourceCode: settings.source.code)
        guard !found.isEmpty else {
            log.add(.info, "No sounds, honorifics or recurring names were found.")
            return
        }
        progress?.stage = .translating
        progress?.stageDetail = "Sorting \(found.count) words with \(settings.model)"
        await prepareOllama()
        if ollamaStateIsReady && isInstalled(settings.model) {
            do {
                found = try await classify(found, settings: settings)
                log.add(.info, "\(settings.model) sorted the \(found.count) words found.")
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled {
                    log.add(.warning, "Stopped looking for words to keep.")
                    return
                }
                log.add(.warning, "The model could not sort the words (\(error.localizedDescription)); "
                        + "the suggestions come from the rules only.")
            }
        } else {
            log.add(.warning, "Ollama is not running or \(settings.model) is not installed: the suggestions come from "
                    + "the rules only. Start Ollama and search again to have the model sort them.")
        }
        let added = keepList.merge(found)
        let kept = found.filter(\.keep).count
        log.add(.info, "Found \(found.count) words (\(kept) suggested to keep), \(added) new in the list. "
                + "Check them in Tools › Words to Keep; your own choices were not changed.")
    }

    private func classify(_ terms: [KeepTerm], settings: PipelineSettings) async throws -> [KeepTerm] {
        let client = OllamaClient(baseURL: settings.ollamaURL)
        let disableThinking = await client.supportsThinking(model: settings.model) ?? false
        let system = KeepPrompt.system(from: settings.source, to: settings.target)
        var result: [KeepTerm] = []
        for start in stride(from: 0, to: terms.count, by: 40) {
            try Task.checkCancellation()
            let batch = Array(terms[start..<min(start + 40, terms.count)])
            let answer = try await client.chat(model: settings.model, system: system, user: KeepPrompt.user(batch),
                                               disableThinking: disableThinking)
            result += KeepPrompt.apply(KeepPrompt.parse(answer, terms: batch), to: batch)
        }
        return result
    }
}
