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
        /// Exported for an external LLM; the Markdown files are in this folder.
        case exported(URL)
        case cancelled
        case failed(String)

        var isFinished: Bool {
            switch self {
            case .done, .skipped, .exported: return true
            default: return false
            }
        }
    }

    struct ExportOptions: Equatable {
        var split: Bool
        var splitPages: Int
        var glossary: Bool
        var folder: URL
        /// Add the notes saved from earlier volumes of the same series.
        var seriesNotes: Bool = true
    }

    /// What a queued book is waiting for.
    enum JobTask: Equatable {
        case translate
        case export(ExportOptions)
        /// Apply an external translation: the export and the reply lines.
        case apply(ExportManifest, [String: String])
    }

    struct Job: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let pageCount: Int
        /// Identifies this PDF on disk, for resuming and exports.
        let bookKey: String
        var scope: TranslationScope = .all
        var status: JobStatus = .idle
        var task: JobTask = .translate
        /// Pages done in an interrupted run, reused when translating again.
        var resumablePages = 0
        /// An export exists, so a reply can be imported.
        var hasExport = false
        /// Reply lines received so far, against the balloons to translate.
        var received: ExternalTranslation.Coverage?

        var title: String { url.deletingPathExtension().lastPathComponent }
        var plannedPages: Int {
            if case let .apply(manifest, _) = task { return manifest.pages.count }
            return scope.pageIndices(pageCount: pageCount).count
        }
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
        /// The kept copy that can be corrected by hand; nil while translating.
        var editableID: String?
        /// Saved to be opened again in later sessions.
        var saved = false
    }

    /// Pages kept for review across all books; older books are dropped first.
    static let reviewPageLimit = 400

    @Published var jobs: [Job] = [] {
        didSet { if !restoring { scheduleListSave() } }
    }
    private var listSave: Task<Void, Never>?
    private var restoring = false
    /// Books of the last session on disks that are not connected now.
    private var offline: [SavedBook] = []
    private let runAwake = KeepAwake()
    private let pullAwake = KeepAwake()
    @Published var reviewBooks: [ReviewBook] = []
    @Published var reviewBookID: Job.ID?
    @Published var reviewPageIndex = 0
    /// Jump to each new page while translating; turned off when browsing.
    @Published var followProgress = true
    @Published var pullProgress: PullProgress?

    /// A reply that arrived incomplete: apply now or wait for the rest.
    struct PendingImport: Identifiable {
        let id = UUID()
        let jobID: Job.ID
        let title: String
        let coverage: ExternalTranslation.Coverage
    }
    @Published var pendingImport: PendingImport?
    @Published var selection = Set<Job.ID>()
    @Published var isRunning = false {
        didSet { runAwake.set(isRunning, reason: "Translating") }
    }
    @Published var progress: RunProgress?

    @Published var ollamaState: OllamaState = .unknown
    @Published var ollamaMessage: String?
    /// Set when two different Ollama servers answer on the same port.
    @Published var ollamaWarning: String?
    /// "127.0.0.1:11434"
    @Published var ollamaAddress = ""
    @Published var installedModels: [String] = []
    @Published var runningModels: [RunningModel] = []
    @Published var isPulling = false {
        didSet { pullAwake.set(isPulling, reason: "Downloading a model") }
    }

    /// The global list of words not to translate.
    @Published var keepList = KeepList() {
        didSet { if keepList != oldValue { saveKeepList() } }
    }
    /// Books saved for corrections, for the Saved Books window.
    @Published var savedBooks: [EditableBook] = []
    /// A balloon correction is being lettered.
    @Published var isEditing = false

    private var pullTask: Task<Void, Never>?
    let log: ActivityLog
    /// Source languages Apple Vision can read on this Mac.
    let sourceLanguages: [Language]
    var runTask: Task<Void, Never>?
    private var warnedAbout: String?

    init(log: ActivityLog) {
        self.log = log
        UserDefaults.standard.register(defaults: SettingsKey.defaults)
        sourceLanguages = Language.sources(recognitionLanguages: TextRecognizer.supportedLanguages())
        EditableStore.removeUnsaved()
        keepList = KeepStore.load()
        restoreList()
        refreshExports()
        refreshSavedBooks()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveList() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil,
                                                          queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restoreOffline() }
        }
        let listed = Set(jobs.map { workFolder(for: $0).url.lastPathComponent })
        let old = offline.isEmpty ? WorkFolder.removeOld(days: 60, keeping: listed) : 0
        if old > 0 {
            log.add(.info, "Deleted the unfinished pages of \(old) book\(old == 1 ? "" : "s") not in the list, "
                    + "interrupted more than 60 days ago.")
        }
    }

    // MARK: - Saved list

    /// Saves once after a burst of changes instead of at each one.
    private func scheduleListSave() {
        guard listSave == nil else { return }
        listSave = Task { [weak self] in
            self?.listSave = nil
            self?.saveList()
        }
    }

    private func saveList() {
        let books = jobs.map { job -> SavedBook in
            switch job.status {
            case .idle, .queued:
                return SavedBook(path: job.url.path, scope: job.scope, state: .idle, external: job.isApplying ? true : nil)
            case .running, .cancelled:
                return SavedBook(path: job.url.path, scope: job.scope, state: .cancelled, external: job.isApplying ? true : nil)
            case let .done(url):
                return SavedBook(path: job.url.path, scope: job.scope, state: .done, outputPath: url.path)
            case let .skipped(url):
                return SavedBook(path: job.url.path, scope: job.scope, state: .skipped, outputPath: url.path)
            case let .exported(url):
                return SavedBook(path: job.url.path, scope: job.scope, state: .exported, outputPath: url.path)
            case let .failed(message):
                return SavedBook(path: job.url.path, scope: job.scope, state: .failed, message: message,
                                 external: job.isApplying ? true : nil)
            }
        }
        let listed = Set(books.map(\.path))
        offline.removeAll { listed.contains($0.path) }
        do {
            try ListStore.save(SavedList(books: books + offline))
        } catch {
            log.add(.warning, "The book list could not be saved: \(error.localizedDescription)")
        }
    }

    /// Puts back the books of the last session, with their pages and state.
    private func restoreList() {
        guard let saved = ListStore.load(), !saved.books.isEmpty else { return }
        restoring = true
        defer {
            restoring = false
            saveList()
        }
        var missing: [String] = []
        for book in saved.books where !restore(book) {
            if Self.missingDisk(book.path) != nil {
                offline.append(book)
            } else {
                missing.append(URL(fileURLWithPath: book.path).lastPathComponent)
            }
        }
        log.add(.info, "Restored \(jobs.count) book\(jobs.count == 1 ? "" : "s") from the last session.")
        if !missing.isEmpty {
            log.add(.warning, "No longer found, removed from the list: "
                    + missing.map { "“\($0)”" }.joined(separator: ", ") + ".")
        }
        if !offline.isEmpty {
            let disks = Set(offline.compactMap { Self.missingDisk($0.path) }).sorted().map { "“\($0)”" }
            log.add(.warning, "\(offline.count) book\(offline.count == 1 ? " is" : "s are") on a disk that is not connected ("
                    + disks.joined(separator: ", ") + "). They come back to the list when it is.")
        }
    }

    /// Puts one saved book back in the list; false when its PDF is not there.
    private func restore(_ book: SavedBook) -> Bool {
        let url = URL(fileURLWithPath: book.path)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        add([url])
        guard let index = jobs.firstIndex(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else { return true }
        jobs[index].scope = book.scope
        let output = book.outputPath.map { URL(fileURLWithPath: $0) }
        switch book.state {
        case .idle:
            break
        case .cancelled:
            jobs[index].status = .cancelled
        case .done, .skipped:
            // On a disk not connected now, the translation is taken as still there.
            if let output, FileManager.default.fileExists(atPath: output.path) || Self.missingDisk(output.path) != nil {
                jobs[index].status = book.state == .done ? .done(output) : .skipped(output)
            }
        case .exported:
            if jobs[index].hasExport { jobs[index].status = .exported(output ?? AppFolders.defaultExports) }
        case .failed:
            jobs[index].status = .failed(book.message ?? "Failed")
        }
        if book.external == true, let manifest = ExportStore.load(bookKey: jobs[index].bookKey) {
            let replies = ExportStore.replies(bookKey: manifest.bookKey)
            if !replies.isEmpty { jobs[index].task = .apply(manifest, replies) }
        }
        jobs[index].resumablePages = workFolder(for: jobs[index]).donePages()
        return true
    }

    /// A disk was connected: its books come back.
    private func restoreOffline() {
        guard !offline.isEmpty else { return }
        let waiting = offline
        offline = waiting.filter { book in
            !jobs.contains { $0.url.path == book.path } && !restore(book) && Self.missingDisk(book.path) != nil
        }
        let back = waiting.count - offline.count
        if back > 0 { log.add(.info, "\(back) book\(back == 1 ? "" : "s") of the last session came back to the list.") }
    }

    static func missingDisk(_ path: String) -> String? {
        Volumes.missing(for: path) { FileManager.default.fileExists(atPath: $0) }
    }

    var settings: PipelineSettings { PipelineSettings.current() }
    private var client: OllamaClient { OllamaClient(baseURL: settings.ollamaURL) }

    // MARK: - List

    func add(_ urls: [URL]) {
        var found: [URL] = []
        var ownTranslations = 0
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
                                                                options: [.skipsHiddenFiles])
                var inside: [URL] = []
                while let item = enumerator?.nextObject() as? URL {
                    if item.pathExtension.lowercased() == "pdf" { inside.append(item) }
                }
                // PDFs written by the app next to their originals are not books to translate.
                for (_, items) in Dictionary(grouping: inside, by: { $0.deletingLastPathComponent().path }) {
                    let names = Set(items.map(\.lastPathComponent))
                    let books = items.filter { !ComicInfo.isTranslation($0.lastPathComponent, among: names) }
                    ownTranslations += items.count - books.count
                    found += books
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
            let key = BookIdentity.key(for: url)
            var job = Job(url: url, pageCount: document.pageCount, bookKey: key)
            if let manifest = ExportStore.load(bookKey: key) {
                job.hasExport = true
                let replies = ExportStore.replies(bookKey: key)
                if !replies.isEmpty {
                    job.received = ExternalTranslation.coverage(wanted: ExportStore.ids(manifest).wanted, replies: replies)
                }
            }
            job.resumablePages = workFolder(for: job).donePages()
            jobs.append(job)
        }
        if ownTranslations > 0 {
            log.add(.info, "Left out \(ownTranslations) PDF\(ownTranslations == 1 ? "" : "s") already translated by the app.")
        }
        if found.isEmpty { log.add(.warning, "No PDF files found in what was added.") }
    }

    func remove(_ ids: Set<Job.ID>) {
        // Books still waiting in this run leave its estimate too.
        for job in jobs where ids.contains(job.id) && job.status == .queued {
            progress?.pagesPlanned -= job.plannedPages
            progress?.bookCount -= 1
        }
        jobs.removeAll { ids.contains($0.id) && $0.status != .running }
        selection.subtract(ids)
    }

    func clearFinished() {
        jobs.removeAll { $0.status.isFinished }
        selection = selection.filter { id in jobs.contains { $0.id == id } }
    }

    func setScope(_ scope: TranslationScope, for ids: Set<Job.ID>) {
        // A queued book keeps the pages it was queued with: a reply applied to
        // a sample would otherwise be saved as the whole book.
        for index in jobs.indices where ids.contains(jobs[index].id)
            && jobs[index].status != .running && jobs[index].status != .queued {
            jobs[index].scope = scope
            if jobs[index].isApplying { jobs[index].task = .translate }
            jobs[index].resumablePages = workFolder(for: jobs[index]).donePages()
        }
    }

    private func workFolder(for job: Job) -> WorkFolder {
        var target = settings.target
        if case let .apply(manifest, _) = job.task { target = Language.with(code: manifest.targetCode) ?? target }
        return WorkFolder(bookKey: job.bookKey, scope: job.scope, target: target)
    }

    /// Discards the pages kept from an interrupted run.
    func startOver(_ ids: Set<Job.ID>) {
        for index in jobs.indices where ids.contains(jobs[index].id) && jobs[index].status != .running {
            workFolder(for: jobs[index]).remove()
            jobs[index].resumablePages = 0
            if jobs[index].isApplying, jobs[index].status != .queued { jobs[index].task = .translate }
            log.add(.info, "Discarded the pages kept for “\(jobs[index].title)”.")
        }
    }

    /// Recomputes what can be resumed, for example after the target language changed.
    func refreshResumable() {
        for index in jobs.indices where jobs[index].status != .running {
            jobs[index].resumablePages = workFolder(for: jobs[index]).donePages()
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

    /// The periodic check (`polling`) never overwrites a start or stop that
    /// began while it was waiting for an answer.
    ///
    /// It runs to the end even when asked by work that was just stopped:
    /// otherwise the stop would look like Ollama not answering.
    func refreshStatus(polling: Bool = false) async {
        await Task { await readStatus(polling: polling) }.value
    }

    private func readStatus(polling: Bool) async {
        let url = settings.ollamaURL
        ollamaAddress = "\(url.host ?? "?"):\(url.port ?? 11434)"
        await checkForDuplicateServers(url)
        let version = try? await client.version()
        if polling && isChangingOllama { return }
        guard let version else {
            ollamaState = .unavailable
            installedModels = []
            runningModels = []
            return
        }
        if ollamaState == .unavailable { ollamaMessage = nil }
        let installed = (try? await client.installedModels()) ?? installedModels
        let running = (try? await client.runningModels()) ?? []
        if polling && isChangingOllama { return }
        // Together, so that the main button never offers to download a model that is there.
        installedModels = installed
        runningModels = running
        ollamaState = .ready(version: version)
    }

    private var isChangingOllama: Bool {
        ollamaState == .starting || ollamaState == .stopping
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

    /// Before work that needs the model: starts Ollama only if the user
    /// allowed it in Settings; otherwise just checks whether it is running.
    func prepareOllama() async {
        if UserDefaults.standard.bool(forKey: SettingsKey.autoStartOllama) {
            await startOllama()
        } else {
            await refreshStatus()
            if !ollamaStateIsReady {
                ollamaMessage = "Ollama is not running. Click Start Ollama, then try again."
            }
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
        case .timedOut where Task.isCancelled:
            ollamaMessage = nil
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
        // Keep the list in step, so that no other book's cover hides the review.
        let inList: Set<Job.ID> = jobs.contains { $0.id == id } ? [id] : []
        if selection != inList { selection = inList }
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

    /// Keeps memory bounded: drops whole books, oldest first.
    func trimReviews() {
        let running = jobs.first { $0.status == .running }?.id
        while reviewBooks.reduce(0, { $0 + $1.pages.count }) > Self.reviewPageLimit,
              // Never the book being translated nor the one on screen.
              let oldest = reviewBooks.dropLast().firstIndex(where: { $0.id != running && $0.id != reviewBookID }) {
            reviewBooks.remove(at: oldest)
        }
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
        trimReviews()
        if followProgress, reviewBookID == id {
            reviewPageIndex = reviewBooks.first(where: { $0.id == id }).map { $0.pages.count - 1 } ?? 0
        }
    }

    // MARK: - Translating

    /// Queues the given books (all the waiting ones when nil) and starts.
    /// Books already translated are skipped, unless `replacing` (or the setting)
    /// says to write them again.
    func translate(_ ids: Set<Job.ID>? = nil, replacing: Bool = false) {
        guard !isRunning else { return }
        for index in jobs.indices {
            let job = jobs[index]
            var pick = false
            if let ids {
                pick = ids.contains(job.id)
            } else {
                switch job.status {
                case .idle, .cancelled, .failed: pick = true
                default: pick = false
                }
            }
            if pick {
                // An external translation that was stopped goes on from its
                // reply; Start Over or Clear Imported Lines give it up.
                let continues = job.isApplying && !job.status.isFinished
                jobs[index].status = .queued
                if !continues { jobs[index].task = .translate }
            }
        }
        startRun(replacing: replacing)
    }

    /// Reads the text of the books and writes Markdown files for an external LLM.
    func export(_ ids: Set<Job.ID>, options: ExportOptions) {
        guard !isRunning else { return }
        for index in jobs.indices where ids.contains(jobs[index].id) {
            jobs[index].status = .queued
            jobs[index].task = .export(options)
        }
        startRun()
    }

    /// Reads the external LLM's reply (one or more files) and applies it.
    func importTranslation(for id: Job.ID, files: [URL]) {
        receive(files, for: id)
        startRun()
    }

    /// Reads the reply files of one book. When (nearly) everything is there
    /// the book is queued; otherwise the user is asked what to do.
    private func receive(_ files: [URL], for id: Job.ID) {
        guard !isRunning, let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        let job = jobs[index]
        guard let manifest = manifest(for: job) else {
            log.add(.error, "No export was found for “\(job.title)”. Export it first, then import the reply.")
            return
        }
        var replies: [String: String] = [:]
        var notes: [String] = []
        var used: [URL] = []
        for file in files {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                log.add(.error, "“\(file.lastPathComponent)” could not be read as text.")
                continue
            }
            if let info = ExternalTranslation.replyInfo(text), info.bookKey != manifest.bookKey {
                let other = ExportStore.load(bookKey: info.bookKey)
                if let other, other.pdfPath != job.url.standardizedFileURL.path {
                    log.add(.error, "“\(file.lastPathComponent)” is the reply for “\(other.title)”, not for "
                            + "“\(job.title)”; it was not imported.")
                    continue
                }
                if other == nil {
                    log.add(.warning, "“\(file.lastPathComponent)” names a book this Mac did not export; "
                            + "importing it into “\(job.title)” anyway.")
                }
            }
            let lines = ExternalTranslation.parseReply(text)
            if ExternalTranslation.isUntranslatedRequest(text, lines: lines, sources: manifest.sourceTexts) {
                log.add(.error, "“\(file.lastPathComponent)” is the file exported for the external LLM, still in the original "
                        + "language, not its reply; it was not imported.")
                continue
            }
            if lines.isEmpty {
                log.add(.warning, "“\(file.lastPathComponent)” has no translated lines (each line must start with "
                        + "an ID such as [p012-b03]); skipped.")
                continue
            }
            replies.merge(lines) { _, new in new }
            used.append(file)
            if let found = ExternalTranslation.notes(fromReply: text) { notes.append(found) }
        }
        if !notes.isEmpty {
            do {
                try SeriesNotes.save(notes.joined(separator: "\n\n"), from: job.title, forBookAt: job.url)
                log.add(.info, "Saved the translation notes of “\(job.title)” for the next volumes in its folder.")
            } catch {
                log.add(.warning, "The translation notes could not be saved: \(error.localizedDescription)")
            }
        }
        guard !replies.isEmpty else { return }

        // Add to what earlier files brought, and keep it for later imports.
        let earlier = ExportStore.replies(bookKey: manifest.bookKey)
        let merged = ExternalTranslation.merge(earlier, with: replies)
        do {
            try ExportStore.saveReplies(merged.lines, bookKey: manifest.bookKey)
        } catch {
            log.add(.warning, "The received lines could not be saved: \(error.localizedDescription)")
        }
        let ids = ExportStore.ids(manifest)
        let coverage = ExternalTranslation.coverage(wanted: ids.wanted, replies: merged.lines)
        let unknown = Set(replies.keys).subtracting(ids.all).count
        var line = "Read \(used.count) reply file\(used.count == 1 ? "" : "s") for “\(job.title)”: "
            + "\(merged.added) new lines"
        if merged.replaced > 0 { line += ", \(merged.replaced) replaced" }
        if !earlier.isEmpty { line += ", added to \(earlier.count) lines from earlier files" }
        line += ". \(coverage.found) of \(coverage.wanted) balloons are now translated."
        if unknown > 0 { line += " \(unknown) lines had IDs that are not in this book and were ignored." }
        log.add(coverage.isComplete ? .info : .warning, line)
        jobs[index].received = coverage
        refreshExports()

        if coverage.isNearlyComplete {
            queueReceived(id)
        } else {
            jobs[index].status = .exported(Self.exportFolder(of: manifest))
            pendingImport = PendingImport(jobID: id, title: job.title, coverage: coverage)
        }
    }

    /// Applies the lines received so far; missing balloons are translated
    /// locally (if enabled) or keep their original text.
    func applyReceived(_ id: Job.ID) {
        queueReceived(id)
        startRun()
    }

    private func queueReceived(_ id: Job.ID) {
        guard !isRunning, let index = jobs.firstIndex(where: { $0.id == id }),
              let manifest = manifest(for: jobs[index]) else { return }
        let replies = ExportStore.replies(bookKey: manifest.bookKey)
        guard !replies.isEmpty else {
            log.add(.error, "No translated lines have been imported for “\(jobs[index].title)” yet.")
            return
        }
        let coverage = ExternalTranslation.coverage(wanted: ExportStore.ids(manifest).wanted, replies: replies)
        if coverage.missing > 0 {
            log.add(.info, "Applying the translation of “\(jobs[index].title)”: "
                    + (settings.recoverWithLocalModel
                       ? "the \(coverage.missing) missing balloons will be translated with the local model."
                       : "the \(coverage.missing) missing balloons keep their original text."))
        }
        jobs[index].received = coverage
        // The pages exported, not those chosen now: a book added back to the
        // list would otherwise name a sample as if it were the whole book.
        if let scope = TranslationScope(label: manifest.scopeLabel) { jobs[index].scope = scope }
        jobs[index].status = .queued
        jobs[index].task = .apply(manifest, replies)
    }

    /// Forgets the reply lines received for the books.
    func clearReceived(_ ids: Set<Job.ID>) {
        for index in jobs.indices where ids.contains(jobs[index].id) {
            guard let manifest = manifest(for: jobs[index]) else { continue }
            try? ExportStore.saveReplies([:], bookKey: manifest.bookKey)
            jobs[index].received = nil
            if jobs[index].isApplying { jobs[index].task = .translate }
            log.add(.info, "Cleared the imported lines of “\(jobs[index].title)”.")
        }
        refreshExports()
    }

    private func manifest(for job: Job) -> ExportManifest? {
        if let manifest = ExportStore.load(bookKey: job.bookKey) { return manifest }
        if let older = ExportStore.load(pdfPath: job.url.standardizedFileURL.path) {
            log.add(.warning, "“\(job.title)” changed after it was exported; using the export of \(older.created.formatted()).")
            return older
        }
        return nil
    }

    /// Reply files (dropped on the window or chosen from File › Import
    /// Translation) go to the book they belong to, among all the books
    /// exported on this Mac: the book named in their first line; otherwise a
    /// book whose reply name the file name matches, or the book whose balloon
    /// IDs the file uses; otherwise the book of the other files chosen with
    /// it. A book that is not in the list is added back.
    @discardableResult
    func importReplies(_ files: [URL]) -> [URL] {
        let manifests = ExportStore.all()
        // One candidate per PDF: the newest export.
        var seen = Set<String>()
        let candidates = manifests.filter { seen.insert($0.pdfPath).inserted }.map(\.candidate)

        var byKey: [String: [URL]] = [:]
        var unclear: [URL] = []
        var unmatched: [URL] = []
        let sorted = files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for file in sorted {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                log.add(.error, "“\(file.lastPathComponent)” could not be read as text.")
                continue
            }
            if let key = ExternalTranslation.replyInfo(text)?.bookKey, ExportStore.load(bookKey: key) != nil {
                byKey[key, default: []].append(file)
            } else if let key = ExternalTranslation.matchBook(fileName: file.lastPathComponent, text: text,
                                                              candidates: candidates) {
                byKey[key, default: []].append(file)
            } else {
                unclear.append(file)
            }
        }
        if byKey.count == 1, let key = byKey.keys.first {
            byKey[key, default: []] += unclear
        } else {
            unmatched = unclear
        }
        if !unmatched.isEmpty {
            log.add(.warning, unmatched.map { "“\($0.lastPathComponent)”" }.joined(separator: ", ")
                    + ": could not tell which book this reply belongs to. Select the book and use Import Reply…, "
                    + "or do it in Tools › External LLM.")
        }
        if manifests.isEmpty && !files.isEmpty {
            log.add(.error, "No book has been exported on this Mac, so there is nothing to import the reply into.")
        }
        // All the replies first, then one run for all their books.
        for (key, files) in byKey.sorted(by: { $0.key < $1.key }) {
            receive(files, forBookKey: key)
        }
        startRun()
        return unmatched
    }

    /// Imports reply files into an exported book, adding it back to the list if needed.
    func importReplies(_ files: [URL], forBookKey key: String) {
        receive(files, forBookKey: key)
        startRun()
    }

    private func receive(_ files: [URL], forBookKey key: String) {
        guard let manifest = ExportStore.load(bookKey: key) else { return }
        guard !isRunning else {
            log.add(.warning, "A run is in progress: import the reply for “\(manifest.title)” when it has finished.")
            return
        }
        guard let job = job(for: manifest) else { return }
        receive(files, for: job.id)
    }

    /// The list entry of an exported book; the book is added back when missing.
    @discardableResult
    func job(for manifest: ExportManifest) -> Job? {
        if let job = jobs.first(where: { $0.bookKey == manifest.bookKey || $0.url.standardizedFileURL.path == manifest.pdfPath }) {
            return job
        }
        let url = URL(fileURLWithPath: manifest.pdfPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            log.add(.error, "The PDF of “\(manifest.title)” is no longer at \(manifest.pdfPath). "
                    + "Put it back there to apply the translation.")
            return nil
        }
        add([url])
        guard let index = jobs.firstIndex(where: { $0.url.standardizedFileURL.path == manifest.pdfPath }) else { return nil }
        if jobs[index].status == .idle { jobs[index].status = .exported(Self.exportFolder(of: manifest)) }
        log.add(.info, "Added “\(manifest.title)” back to the list.")
        return jobs[index]
    }

    static func exportFolder(of manifest: ExportManifest) -> URL {
        guard let first = manifest.exportFiles?.first else { return AppFolders.defaultExports }
        return URL(fileURLWithPath: first).deletingLastPathComponent()
    }

    // MARK: - Exports

    /// An export kept on this Mac, for the External LLM window.
    struct ExportSummary: Identifiable, Equatable {
        var id: String { bookKey }
        let bookKey: String
        let title: String
        let created: Date
        let pdfPath: String
        let pdfExists: Bool
        let scopeLabel: String
        let target: String
        let balloons: Int
        let coverage: ExternalTranslation.Coverage
        let files: [URL]
        /// A newer export of the same PDF exists.
        let superseded: Bool
    }

    @Published var exports: [ExportSummary] = []

    func refreshExports() {
        var seen = Set<String>()
        exports = ExportStore.all().map { manifest in
            let replies = ExportStore.replies(bookKey: manifest.bookKey)
            let files = (manifest.exportFiles ?? []).map { URL(fileURLWithPath: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            return ExportSummary(
                bookKey: manifest.bookKey, title: manifest.title, created: manifest.created,
                pdfPath: manifest.pdfPath, pdfExists: FileManager.default.fileExists(atPath: manifest.pdfPath),
                scopeLabel: manifest.scopeLabel,
                target: Language.with(code: manifest.targetCode)?.name ?? manifest.targetCode,
                balloons: manifest.wantedIDs.count,
                coverage: ExternalTranslation.coverage(wanted: manifest.wantedIDs, replies: replies),
                files: files, superseded: !seen.insert(manifest.pdfPath).inserted)
        }
    }

    /// Shows the Markdown files of an export in the Finder.
    func showFiles(of summary: ExportSummary) {
        if summary.files.isEmpty {
            let folder = ExportStore.load(bookKey: summary.bookKey).map(Self.exportFolder(of:)) ?? AppFolders.defaultExports
            if FileManager.default.fileExists(atPath: folder.path) {
                NSWorkspace.shared.open(folder)
            } else {
                log.add(.warning, "The exported files of “\(summary.title)” are no longer on disk.")
            }
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(summary.files)
        }
    }

    func addToList(_ summary: ExportSummary) {
        guard let manifest = ExportStore.load(bookKey: summary.bookKey) else { return }
        if let job = job(for: manifest) { selection = [job.id] }
    }

    /// Forgets exports and the lines received for them.
    func deleteExports(_ keys: Set<String>) {
        for key in keys {
            let title = ExportStore.load(bookKey: key)?.title ?? key
            do {
                try ExportStore.remove(bookKey: key)
                log.add(.info, "Deleted the export of “\(title)”. The Markdown files were left where they are.")
            } catch {
                log.add(.error, "The export of “\(title)” could not be deleted: \(error.localizedDescription)")
            }
        }
        for index in jobs.indices where keys.contains(jobs[index].bookKey) {
            jobs[index].hasExport = ExportStore.load(bookKey: jobs[index].bookKey) != nil
                || ExportStore.load(pdfPath: jobs[index].url.standardizedFileURL.path) != nil
            if !jobs[index].hasExport {
                jobs[index].received = nil
                if jobs[index].isApplying { jobs[index].task = .translate }
                if case .exported = jobs[index].status { jobs[index].status = .idle }
            }
        }
        refreshExports()
    }

    private func startRun(replacing: Bool = false) {
        guard !isRunning, jobs.contains(where: { $0.status == .queued }) else { return }
        isRunning = true
        followProgress = true
        var settings = self.settings
        if replacing { settings.overwrite = true }
        let chosen = settings
        runTask = Task { [weak self] in
            await self?.run(chosen)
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
        // Replies are applied in the languages of their export.
        let needsLanguages = jobs.contains { job in
            guard job.status == .queued else { return false }
            if case .apply = job.task { return false }
            return true
        }
        guard !needsLanguages || settings.source != settings.target else {
            log.add(.error, "The source and target languages are the same (\(settings.source.name)); nothing was done.")
            return
        }

        // Ollama is needed to translate locally, and to recover balloons an
        // external reply skipped; reading text for an export does not need it.
        let queued = jobs.filter { $0.status == .queued }
        let needsModel = queued.contains { job in
            switch job.task {
            case .translate: return true
            case .export: return false
            case .apply: return settings.recoverWithLocalModel
            }
        }
        var modelReady = false
        if needsModel {
            await prepareOllama()
            if Task.isCancelled { return }
            if case .ready = ollamaState, isInstalled(settings.model) { modelReady = true }
            if !modelReady {
                let reason = ollamaStateIsReady
                    ? "The model \(settings.model) is not installed in Ollama. Download it before starting."
                    : "Ollama is not running at \(settings.ollamaURL.absoluteString): click Start Ollama, then try again."
                if queued.contains(where: { $0.task == .translate }) {
                    log.add(.error, reason + " Nothing was translated.")
                    return
                }
                log.add(.warning, reason + " Balloons missing from external replies will keep their original text.")
            }
        }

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
            let id = job.id
            let events: TranslationPipeline.Events = { [weak self] event in
                await self?.handle(event, for: id)
            }

            if case let .export(options) = job.task {
                setStatus(id, .running)
                do {
                    var manifest = try await pipeline.export(pdf: job.url, bookKey: job.bookKey, scope: job.scope,
                                                             events: events)
                    let files = try writeExport(manifest, options: options, settings: settings)
                    manifest.exportFiles = files.map(\.path)
                    try ExportStore.save(manifest)
                    refreshExports()
                    setStatus(id, .exported(options.folder))
                    if let index = jobs.firstIndex(where: { $0.id == id }) {
                        jobs[index].hasExport = true
                        // A new export starts a new reply.
                        try? ExportStore.saveReplies([:], bookKey: manifest.bookKey)
                        jobs[index].received = nil
                    }
                    log.add(.info, "Exported “\(job.title)”: \(manifest.balloonCount) balloons on \(manifest.pages.count) pages, "
                            + "in " + files.map { "“\($0.lastPathComponent)”" }.joined(separator: ", ")
                            + ". Give the file to the external LLM, save its reply, then use Import Reply.")
                } catch {
                    if finishCancelled(job, error) { break }
                    setStatus(id, .failed(error.localizedDescription))
                    log.add(.error, "Export of “\(job.title)” failed: \(error.localizedDescription)")
                }
                continue
            }

            let source: TranslationSource
            let label: String
            var bookSettings = settings
            if case let .apply(manifest, replies) = job.task {
                bookSettings = settings.using(source: Language.with(code: manifest.sourceCode) ?? settings.source,
                                              target: Language.with(code: manifest.targetCode) ?? settings.target)
                source = .external(manifest: manifest, replies: replies,
                                   recoverLocally: settings.recoverWithLocalModel && modelReady)
                label = "external"
            } else {
                source = .local
                label = settings.model
            }
            let outputs = bookSettings.outputURLs(for: job.url, scope: job.scope, label: label)
            if let problem = problem(with: outputs, for: job) {
                setStatus(id, .failed(problem))
                progress?.pagesPlanned -= job.plannedPages
                log.add(.error, "“\(job.title)” was not translated: \(problem)")
                continue
            }
            let existing = outputs.filter { FileManager.default.fileExists(atPath: $0.path) }
            if case .translate = job.task, !settings.overwrite, existing.count == outputs.count {
                setStatus(id, .skipped(outputs[0]))
                progress?.pagesPlanned -= job.plannedPages
                log.add(.info, "Skipped “\(job.title)”: "
                        + existing.map(\.lastPathComponent).joined(separator: ", ") + " already exists.")
                continue
            }
            setStatus(id, .running)
            beginReview(for: job, model: label)
            log.beginFile(title: job.title)
            do {
                let editableID = try await TranslationPipeline(settings: bookSettings, client: client).process(pdf: job.url, bookKey: job.bookKey, scope: job.scope,
                                                            outputs: outputs, source: source, events: events)
                attachEditable(editableID, toReview: id)
                setStatus(id, .done(outputs[0]))
                if let index = jobs.firstIndex(where: { $0.id == id }) {
                    jobs[index].resumablePages = 0
                    jobs[index].task = .translate
                }
            } catch {
                if finishCancelled(job, error) {
                    log.endFile()
                    break
                }
                setStatus(id, .failed(error.localizedDescription))
                log.add(.error, "“\(job.title)” failed: \(error.localizedDescription)")
                rememberResumable(job)
                if OllamaClient.isUnreachable(error) {
                    log.add(.error, "Ollama stopped answering, so the run ends here. The pages done are kept: start Ollama, "
                            + "then translate again to continue.")
                    log.endFile()
                    await refreshStatus()
                    break
                }
                // Pages not done will not be done: take them out of the estimate.
                if let state = progress { progress?.pagesPlanned -= state.pages - state.bookPagesDone }
            }
            log.endFile()
        }
        runningModels = (try? await client.runningModels()) ?? runningModels
    }

    /// Why the translation of a book cannot be saved where it should go.
    private func problem(with outputs: [URL], for job: Job) -> String? {
        if let disk = outputs.compactMap({ Self.missingDisk($0.path) }).first {
            return "The disk “\(disk)”, where the translation is saved, is not connected. Connect it, then translate again."
        }
        // Two books with the same name and one folder would share a file.
        let paths = Set(outputs.map { $0.standardizedFileURL.path.lowercased() })
        let pdf = job.url.standardizedFileURL.path
        var owners: [(pdf: String, outputs: [String])] = EditableStore.all().map { ($0.pdfPath, $0.outputs) }
        for other in jobs where other.id != job.id {
            if case let .done(url) = other.status { owners.append((other.url.standardizedFileURL.path, [url.path])) }
        }
        for owner in owners where owner.pdf != pdf {
            guard let shared = owner.outputs.first(where: { paths.contains(URL(fileURLWithPath: $0).standardizedFileURL.path.lowercased()) }),
                  FileManager.default.fileExists(atPath: shared), FileManager.default.fileExists(atPath: owner.pdf) else { continue }
            return "“\((shared as NSString).lastPathComponent)” is already the translation of another book with the same name "
                + "(\(owner.pdf)). Rename one of the PDFs, or choose another folder."
        }
        return nil
    }

    var ollamaStateIsReady: Bool {
        if case .ready = ollamaState { return true }
        return false
    }

    /// Handles a stop; returns true if the error was one.
    private func finishCancelled(_ job: Job, _ error: Error) -> Bool {
        let cancelled = Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
        guard cancelled else { return false }
        setStatus(job.id, .cancelled)
        rememberResumable(job)
        let kept = jobs.first(where: { $0.id == job.id })?.resumablePages ?? 0
        log.add(.warning, "Stopped “\(job.title)”."
                + (kept > 0 ? " \(kept) pages are kept: translating it again continues from there." : ""))
        return true
    }

    private func rememberResumable(_ job: Job) {
        if let index = jobs.firstIndex(where: { $0.id == job.id }) {
            jobs[index].resumablePages = workFolder(for: jobs[index]).donePages()
        }
    }

    /// Writes the Markdown for the external LLM, split into parts if asked.
    private func writeExport(_ manifest: ExportManifest, options: ExportOptions,
                             settings: PipelineSettings) throws -> [URL] {
        let source = Language.with(code: manifest.sourceCode) ?? settings.source
        let target = Language.with(code: manifest.targetCode) ?? settings.target
        let pages = manifest.pages.filter { !$0.balloons.isEmpty }.map { page in
            ExternalTranslation.Page(pageNumber: page.pageNumber, balloons: page.balloons.map {
                .init(id: $0.id, text: $0.source, isSound: $0.kind == .sound, maxCharacters: $0.maxCharacters)
            })
        }
        let texts = manifest.pages.flatMap(\.balloons).filter { $0.kind != .sound }.map(\.source)
        let keepWords = settings.keepList.keptWords(in: texts)
        let keptIDs = Set(keepWords.map(KeepList.normalize))
        let glossary = options.glossary
            ? ExternalTranslation.glossaryCandidates(texts).filter { !keptIDs.contains(KeepList.normalize($0)) }
            : nil
        let pdf = URL(fileURLWithPath: manifest.pdfPath)
        let notes = options.seriesNotes ? SeriesNotes.load(forBookAt: pdf) : nil
        if notes != nil {
            log.add(.info, "Added the translation notes of earlier volumes of the series to the export.")
        }
        let parts = ExternalTranslation.parts(pages, every: options.split ? options.splitPages : nil)
        try FileManager.default.createDirectory(at: options.folder, withIntermediateDirectories: true)
        var base = "\(manifest.title) [\(source.fileCode) to \(target.fileCode)]"
        // Another book with the same name keeps its own file.
        for name in ["\(base).md", "\(base) part 1 of \(parts.count).md"] {
            guard let text = try? String(contentsOf: options.folder.appendingPathComponent(name), encoding: .utf8),
                  let key = ExternalTranslation.replyInfo(text)?.bookKey, key != manifest.bookKey,
                  let other = ExportStore.load(bookKey: key), other.pdfPath != manifest.pdfPath else { continue }
            base += " \(manifest.bookKey.prefix(6))"
            break
        }
        var files: [URL] = []
        for (index, part) in parts.enumerated() {
            let name = parts.count > 1 ? "\(base) part \(index + 1) of \(parts.count).md" : "\(base).md"
            let url = options.folder.appendingPathComponent(name)
            let text = ExternalTranslation.markdown(title: manifest.title, bookKey: manifest.bookKey, source: source,
                                                    target: target, pages: part, glossary: glossary,
                                                    part: index + 1, parts: parts.count, seriesNotes: notes,
                                                    keepWords: keepWords)
            try text.write(to: url, atomically: true, encoding: .utf8)
            files.append(url)
        }
        if files.isEmpty {
            log.add(.warning, "“\(manifest.title)”: no text was found on the chosen pages, so no file was written.")
        }
        return files
    }

    func handle(_ event: PipelineEvent, for id: Job.ID) {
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
        case let .pageAnalysed(seconds):
            progress?.estimator.record(seconds)
            progress?.pagesDone += 1
            progress?.bookPagesDone += 1
        case let .pageFinished(result):
            if !result.reused { progress?.estimator.record(result.seconds) }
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
