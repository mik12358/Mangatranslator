import AppKit
import Foundation
import MangaCore
import PDFKit

@MainActor
final class AppModel: ObservableObject {
    enum JobStatus: Equatable {
        case idle
        case queued
        case running
        case done(URL)
        case skipped(URL)
        case cancelled
        case failed(String)

        var isFinished: Bool {
            switch self {
            case .done, .skipped, .failed, .cancelled: return true
            default: return false
            }
        }
    }

    struct Job: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let pageCount: Int
        var scope: TranslationScope = .all
        var status: JobStatus = .idle

        var title: String { url.deletingPathExtension().lastPathComponent }
        var plannedPages: Int { scope.pageIndices(pageCount: pageCount).count }
    }

    enum OllamaState: Equatable {
        case unknown
        case checking
        case starting
        case stopping
        case ready(version: String)
        case unavailable
    }

    /// What the current run is doing, for the progress panel.
    struct RunProgress {
        var bookIndex = 0
        var bookCount = 0
        var bookTitle = ""
        var page = 0
        var pages = 0
        var stage: PipelineStage?
        var stageDetail = ""
        var pagesDone = 0
        var pagesPlanned = 0
        var bookPagesDone = 0
        var estimator = ProgressEstimator()

        var bookTimeLeft: TimeInterval? { estimator.remaining(pages: pages - bookPagesDone) }
        var totalTimeLeft: TimeInterval? { estimator.remaining(pages: pagesPlanned - pagesDone) }
    }

    /// A translated page kept for review: the JPEG saved in the CBZ, a
    /// thumbnail and the balloons. The original is rendered again from the
    /// PDF when shown, to keep memory low.
    struct ReviewPage: Identifiable {
        let id = UUID()
        let ordinal: Int
        let pageNumber: Int
        let jpeg: Data
        let thumbnail: CGImage?
        let imageSize: CGSize
        let balloons: [BalloonInfo]
        let seconds: TimeInterval
    }

    struct ReviewBook: Identifiable {
        let id: Job.ID
        let title: String
        let pdf: URL
        let scopeLabel: String
        let model: String
        var pages: [ReviewPage] = []
    }

    /// Pages kept for review across all books; older books are dropped first.
    static let reviewPageLimit = 400

    @Published var jobs: [Job] = []
    @Published var reviewBooks: [ReviewBook] = []
    @Published var reviewBookID: Job.ID?
    @Published var reviewPageIndex = 0
    /// Jump to each new page while translating; turned off when browsing.
    @Published var followProgress = true
    @Published var pullProgress: PullProgress?
    @Published var selection = Set<Job.ID>()
    @Published var isRunning = false
    @Published var progress: RunProgress?

    @Published var ollamaState: OllamaState = .unknown
    @Published var ollamaMessage: String?
    /// Set when two different Ollama servers answer on the same port.
    @Published var ollamaWarning: String?
    /// "127.0.0.1:11434"
    @Published var ollamaAddress = ""
    @Published var installedModels: [String] = []
    @Published var runningModels: [RunningModel] = []
    @Published var isPulling = false

    private var pullTask: Task<Void, Never>?
    let log: ActivityLog
    /// Source languages Apple Vision can read on this Mac.
    let sourceLanguages: [Language]
    private var runTask: Task<Void, Never>?
    private var warnedAbout: String?

    init(log: ActivityLog) {
        self.log = log
        UserDefaults.standard.register(defaults: SettingsKey.defaults)
        sourceLanguages = Language.sources(recognitionLanguages: TextRecognizer.supportedLanguages())
    }

    var settings: PipelineSettings { PipelineSettings.current() }
    private var client: OllamaClient { OllamaClient(baseURL: settings.ollamaURL) }

    // MARK: - List

    func add(_ urls: [URL]) {
        var found: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
                                                                options: [.skipsHiddenFiles])
                while let item = enumerator?.nextObject() as? URL {
                    if item.pathExtension.lowercased() == "pdf" { found.append(item) }
                }
            } else if url.pathExtension.lowercased() == "pdf" {
                found.append(url)
            }
        }
        let known = Set(jobs.map { $0.url.standardizedFileURL })
        let fresh = found
            .map(\.standardizedFileURL)
            .filter { !known.contains($0) }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        for url in fresh {
            guard let document = PDFDocument(url: url) else {
                log.add(.error, "“\(url.lastPathComponent)” could not be opened as a PDF.")
                continue
            }
            jobs.append(Job(url: url, pageCount: document.pageCount))
        }
        if found.isEmpty { log.add(.warning, "No PDF files found in what was added.") }
    }

    func remove(_ ids: Set<Job.ID>) {
        jobs.removeAll { ids.contains($0.id) && $0.status != .running }
        selection.subtract(ids)
    }

    func clearFinished() {
        jobs.removeAll { $0.status.isFinished }
        selection = selection.filter { id in jobs.contains { $0.id == id } }
    }

    func setScope(_ scope: TranslationScope, for ids: Set<Job.ID>) {
        for index in jobs.indices where ids.contains(jobs[index].id) && jobs[index].status != .running {
            jobs[index].scope = scope
        }
    }

    /// The selection, or the clicked row when it is not part of the selection.
    func targets(clicked: Job.ID?) -> Set<Job.ID> {
        guard let clicked else { return selection }
        return selection.contains(clicked) ? selection : [clicked]
    }

    // MARK: - Ollama

    func refreshOllama(autoStart: Bool) async {
        if autoStart {
            await startOllama()
        } else {
            ollamaState = .checking
            await refreshStatus()
        }
    }

    func refreshStatus() async {
        let url = settings.ollamaURL
        ollamaAddress = "\(url.host ?? "?"):\(url.port ?? 11434)"
        await checkForDuplicateServers(url)
        guard let version = try? await client.version() else {
            ollamaState = .unavailable
            installedModels = []
            runningModels = []
            return
        }
        ollamaState = .ready(version: version)
        installedModels = (try? await client.installedModels()) ?? installedModels
        runningModels = (try? await client.runningModels()) ?? []
    }

    /// Two servers can listen on the same port, one on 127.0.0.1 and one on
    /// [::1]; then "localhost" reaches either. Warn when their versions differ.
    private func checkForDuplicateServers(_ url: URL) async {
        var answers: [(URL, String)] = []
        for variant in OllamaClient.loopbackVariants(of: url) {
            if let version = try? await OllamaClient(baseURL: variant).version() { answers.append((variant, version)) }
        }
        guard answers.count == 2, answers[0].1 != answers[1].1 else {
            ollamaWarning = nil
            return
        }
        let detail = answers.map { "\($0.0.host ?? "") answers \($0.1)" }.joined(separator: ", ")
        let warning = "Two different Ollama servers are running on this Mac (\(detail)). Keep only one: "
            + "run “sudo lsof -nP -iTCP:\(url.port ?? 11434) -sTCP:LISTEN” in Terminal to see them."
        ollamaWarning = warning
        if warnedAbout != warning {
            warnedAbout = warning
            log.add(.warning, warning)
        }
    }

    func startOllama() async {
        ollamaState = .starting
        ollamaMessage = "Starting Ollama…"
        switch await OllamaController.shared.start(client) {
        case .running:
            ollamaMessage = nil
        case .notInstalled:
            ollamaMessage = "Ollama is not installed. Install it from ollama.com."
            log.add(.error, "Ollama is not installed.")
        case .remote:
            ollamaMessage = "Ollama at \(settings.ollamaURL.absoluteString) is not responding. "
                + "It runs on another computer, so the app cannot start it."
        case .timedOut:
            ollamaMessage = "Ollama did not start within 15 seconds."
            log.add(.error, "Ollama did not start within 15 seconds.")
        }
        await refreshStatus()
    }

    func stopOllama() async {
        ollamaState = .stopping
        ollamaMessage = "Stopping Ollama…"
        switch await OllamaController.shared.stop(client) {
        case .stopped, .notRunning:
            ollamaMessage = nil
            log.add(.info, "Ollama stopped.")
        case let .managedByLaunchd(labels):
            let commands = labels.map { "launchctl bootout gui/\(getuid())/\($0)" }.joined(separator: "; ")
            ollamaMessage = "Ollama is run by the macOS service \(labels.joined(separator: ", ")), which restarts it. "
                + "To stop it, run in Terminal: \(commands)"
            log.add(.warning, ollamaMessage ?? "")
        case .stillRunning:
            ollamaMessage = "Ollama is still running. It was not started by the app or by Ollama.app "
                + "(for example it runs in a Terminal window or under Homebrew services); stop it there."
            log.add(.warning, "Ollama could not be stopped from the app.")
        }
        await refreshStatus()
    }

    func unload(_ model: String) async {
        do {
            try await client.unload(model: model)
            log.add(.info, "Unloaded \(model) from memory.")
        } catch {
            log.add(.error, "Could not unload \(model): \(error.localizedDescription)")
        }
        runningModels = (try? await client.runningModels()) ?? runningModels
    }

    func isInstalled(_ model: String) -> Bool {
        installedModels.contains { OllamaClient.sameModel($0, model) }
    }

    func pull(_ model: String) {
        guard !isPulling else { return }
        isPulling = true
        pullProgress = PullProgress()
        let client = self.client
        pullTask = Task { [weak self] in
            await self?.runPull(model, client: client)
        }
    }

    func cancelPull() {
        pullTask?.cancel()
    }

    private func runPull(_ model: String, client: OllamaClient) async {
        defer {
            isPulling = false
            pullProgress = nil
            pullTask = nil
        }
        log.add(.info, "Downloading \(model)…")
        let start = Date()
        do {
            let final = try await ModelPuller.pull(model, from: client.baseURL) { [weak self] progress in
                self?.pullProgress = progress
            }
            if let error = final.error { throw OllamaError.server(0, error) }
            let size = final.totalBytes > 0 ? " (\(ByteCountFormatter.string(fromByteCount: final.totalBytes, countStyle: .file)))" : ""
            log.add(.info, "Downloaded \(model)\(size) in \(ProgressEstimator.format(Date().timeIntervalSince(start))).")
        } catch is CancellationError {
            log.add(.warning, "Download of \(model) cancelled. Ollama keeps the parts already downloaded and resumes next time.")
        } catch let error as URLError where error.code == .cancelled {
            log.add(.warning, "Download of \(model) cancelled. Ollama keeps the parts already downloaded and resumes next time.")
        } catch {
            log.add(.error, "Could not download \(model): \(error.localizedDescription)")
        }
        await refreshStatus()
    }

    // MARK: - Review

    var reviewBook: ReviewBook? {
        reviewBooks.first { $0.id == reviewBookID } ?? reviewBooks.last
    }

    var reviewPage: ReviewPage? {
        guard let book = reviewBook, !book.pages.isEmpty else { return nil }
        return book.pages[min(max(0, reviewPageIndex), book.pages.count - 1)]
    }

    func showReview(of id: Job.ID) {
        guard reviewBooks.contains(where: { $0.id == id }) else { return }
        reviewBookID = id
        reviewPageIndex = 0
        followProgress = false
    }

    func showPage(_ index: Int) {
        guard let book = reviewBook, !book.pages.isEmpty else { return }
        reviewBookID = book.id
        reviewPageIndex = min(max(0, index), book.pages.count - 1)
        followProgress = isRunning && reviewPageIndex == book.pages.count - 1 && followProgress
    }

    func stepPage(_ delta: Int) {
        followProgress = false
        showPage(reviewPageIndex + delta)
    }

    func hasReview(_ id: Job.ID) -> Bool {
        reviewBooks.contains { $0.id == id && !$0.pages.isEmpty }
    }

    private func beginReview(for job: Job, model: String) {
        reviewBooks.removeAll { $0.id == job.id }
        reviewBooks.append(ReviewBook(id: job.id, title: job.title, pdf: job.url,
                                      scopeLabel: job.scope.label, model: model))
        if followProgress {
            reviewBookID = job.id
            reviewPageIndex = 0
        }
    }

    private func addReviewPage(_ result: PageResult, for id: Job.ID) {
        guard let index = reviewBooks.firstIndex(where: { $0.id == id }) else { return }
        reviewBooks[index].pages.append(ReviewPage(
            ordinal: result.ordinal, pageNumber: result.pageNumber, jpeg: result.jpeg,
            thumbnail: result.thumbnail, imageSize: result.imageSize,
            balloons: result.balloons, seconds: result.seconds))
        // Keep memory bounded: drop whole books, oldest first.
        while reviewBooks.reduce(0, { $0 + $1.pages.count }) > Self.reviewPageLimit, reviewBooks.count > 1 {
            let dropped = reviewBooks.removeFirst()
            if reviewBookID == dropped.id { reviewBookID = nil }
        }
        if followProgress, reviewBookID == id {
            reviewPageIndex = reviewBooks.first(where: { $0.id == id }).map { $0.pages.count - 1 } ?? 0
        }
    }

    // MARK: - Translating

    /// Queues the given books (all the waiting ones when nil) and starts.
    func translate(_ ids: Set<Job.ID>? = nil) {
        guard !isRunning else { return }
        for index in jobs.indices {
            let job = jobs[index]
            if let ids {
                if ids.contains(job.id) { jobs[index].status = .queued }
            } else if job.status == .idle || job.status == .cancelled {
                jobs[index].status = .queued
            } else if case .failed = job.status {
                jobs[index].status = .queued
            }
        }
        guard jobs.contains(where: { $0.status == .queued }) else { return }
        isRunning = true
        let settings = self.settings
        runTask = Task { [weak self] in
            await self?.run(settings)
        }
    }

    func stop() {
        runTask?.cancel()
    }

    private func run(_ settings: PipelineSettings) async {
        defer {
            for index in jobs.indices where jobs[index].status == .queued { jobs[index].status = .idle }
            isRunning = false
            runTask = nil
            progress?.stage = nil
        }
        await startOllama()
        guard case .ready = ollamaState else {
            log.add(.error, "Ollama is not responding at \(settings.ollamaURL.absoluteString); nothing was translated.")
            return
        }
        guard settings.source != settings.target else {
            log.add(.error, "The source and target languages are the same (\(settings.source.name)); nothing was translated.")
            return
        }
        guard isInstalled(settings.model) else {
            log.add(.error, "The model \(settings.model) is not installed in Ollama. Download it before starting.")
            return
        }

        let queued = jobs.filter { $0.status == .queued }
        var state = RunProgress()
        state.bookCount = queued.count
        state.pagesPlanned = queued.reduce(0) { $0 + $1.plannedPages }
        progress = state

        let client = OllamaClient(baseURL: settings.ollamaURL)
        let pipeline = TranslationPipeline(settings: settings, client: client)
        while let job = jobs.first(where: { $0.status == .queued }) {
            if Task.isCancelled { break }
            progress?.bookIndex += 1
            progress?.bookTitle = job.title
            progress?.page = 0
            progress?.pages = job.plannedPages
            progress?.bookPagesDone = 0

            let output = settings.outputURL(for: job.url, scope: job.scope)
            if FileManager.default.fileExists(atPath: output.path), !settings.overwrite {
                setStatus(job.id, .skipped(output))
                progress?.pagesPlanned -= job.plannedPages
                log.add(.info, "Skipped “\(job.title)”: \(output.lastPathComponent) already exists.")
                continue
            }
            setStatus(job.id, .running)
            beginReview(for: job, model: settings.model)
            log.beginFile(title: job.title)
            do {
                let id = job.id
                try await pipeline.process(pdf: job.url, scope: job.scope, output: output) { [weak self] event in
                    await self?.handle(event, for: id)
                }
                setStatus(job.id, .done(output))
            } catch is CancellationError {
                setStatus(job.id, .cancelled)
                log.add(.warning, "Stopped “\(job.title)”. Nothing was saved for this book.")
                log.endFile()
                break
            } catch let error as URLError where error.code == .cancelled {
                setStatus(job.id, .cancelled)
                log.add(.warning, "Stopped “\(job.title)”. Nothing was saved for this book.")
                log.endFile()
                break
            } catch {
                setStatus(job.id, .failed(error.localizedDescription))
                log.add(.error, "“\(job.title)” failed: \(error.localizedDescription)")
                // Pages not done will not be done: take them out of the estimate.
                if let state = progress { progress?.pagesPlanned -= state.pages - state.bookPagesDone }
            }
            log.endFile()
        }
        runningModels = (try? await client.runningModels()) ?? runningModels
    }

    private func handle(_ event: PipelineEvent, for id: Job.ID) {
        switch event {
        case let .started(pages):
            if let state = progress, pages != state.pages {
                progress?.pagesPlanned += pages - state.pages
                progress?.pages = pages
            }
        case let .stage(page, total, stage, detail):
            progress?.page = page
            progress?.pages = total
            progress?.stage = stage
            progress?.stageDetail = detail
        case let .pageFinished(result):
            progress?.estimator.record(result.seconds)
            progress?.pagesDone += 1
            progress?.bookPagesDone += 1
            addReviewPage(result, for: id)
        case let .log(level, message):
            log.add(level, message)
        }
    }

    private func setStatus(_ id: Job.ID, _ status: JobStatus) {
        if let index = jobs.firstIndex(where: { $0.id == id }) {
            jobs[index].status = status
        }
    }
}
