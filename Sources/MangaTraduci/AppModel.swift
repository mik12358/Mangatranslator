import AppKit
import Foundation
import MangaCore

@MainActor
final class AppModel: ObservableObject {
    enum JobStatus: Equatable {
        case waiting
        case running(page: Int, total: Int)
        case done
        case skipped
        case cancelled
        case failed(String)
    }

    struct Job: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        var status: JobStatus = .waiting
    }

    enum OllamaState: Equatable {
        case unknown
        case checking
        case ready(version: String)
        case unavailable
    }

    @Published var jobs: [Job] = []
    @Published var isRunning = false
    @Published var ollamaState: OllamaState = .unknown
    @Published var installedModels: [String] = []
    @Published var isPulling = false
    @Published var message: String?
    @Published var previewOriginal: CGImage?
    @Published var previewTranslated: CGImage?

    private var runTask: Task<Void, Never>?

    init() {
        UserDefaults.standard.register(defaults: SettingsKey.defaults)
    }

    // MARK: Queue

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
        jobs.append(contentsOf: fresh.map { Job(url: $0) })
        if found.isEmpty { message = "Nessun PDF trovato." }
    }

    func remove(_ id: Job.ID) {
        if let job = jobs.first(where: { $0.id == id }), case .running = job.status { return }
        jobs.removeAll { $0.id == id }
    }

    func clearFinished() {
        jobs.removeAll { job in
            switch job.status {
            case .done, .skipped, .failed, .cancelled: return true
            default: return false
            }
        }
    }

    func retryFailed() {
        for index in jobs.indices {
            switch jobs[index].status {
            case .failed, .cancelled: jobs[index].status = .waiting
            default: break
            }
        }
    }

    // MARK: Ollama

    var settings: PipelineSettings { PipelineSettings.current() }

    func refreshOllama(launchIfNeeded: Bool) async {
        ollamaState = .checking
        let client = OllamaClient(baseURL: settings.ollamaURL)
        let running = launchIfNeeded
            ? await OllamaLauncher.ensureRunning(client)
            : (try? await client.version()) != nil
        guard running, let version = try? await client.version() else {
            ollamaState = .unavailable
            installedModels = []
            return
        }
        ollamaState = .ready(version: version)
        installedModels = (try? await client.installedModels()) ?? []
    }

    func isInstalled(_ model: String) -> Bool {
        installedModels.contains { OllamaClient.sameModel($0, model) }
    }

    func pull(_ model: String) async {
        guard !isPulling else { return }
        isPulling = true
        defer { isPulling = false }
        do {
            try await OllamaClient(baseURL: settings.ollamaURL).pull(model: model)
            message = "Modello \(model) scaricato."
        } catch {
            message = "Download di \(model) non riuscito: \(error.localizedDescription)"
        }
        await refreshOllama(launchIfNeeded: false)
    }

    // MARK: Run

    func start() {
        guard !isRunning, jobs.contains(where: { $0.status == .waiting }) else { return }
        isRunning = true
        message = nil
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
            isRunning = false
            runTask = nil
        }
        let client = OllamaClient(baseURL: settings.ollamaURL)
        await refreshOllama(launchIfNeeded: true)
        guard case .ready = ollamaState else {
            message = "Ollama non risponde su \(settings.ollamaURL.absoluteString)."
            return
        }
        guard isInstalled(settings.model) else {
            message = "Il modello \(settings.model) non è installato in Ollama: scaricalo prima di iniziare."
            return
        }
        let disableThinking = await client.supportsThinking(model: settings.model)
        let pipeline = TranslationPipeline(settings: settings, client: client, disableThinking: disableThinking)

        while let job = jobs.first(where: { $0.status == .waiting }) {
            if Task.isCancelled { break }
            let output = settings.outputURL(for: job.url)
            if FileManager.default.fileExists(atPath: output.path), !settings.overwrite {
                setStatus(job.id, .skipped)
                continue
            }
            setStatus(job.id, .running(page: 0, total: 0))
            do {
                let id = job.id
                try await pipeline.process(pdf: job.url, output: output) { [weak self] page, total, original, translated in
                    await self?.report(id, page: page, total: total, original: original, translated: translated)
                }
                setStatus(job.id, .done)
            } catch is CancellationError {
                setStatus(job.id, .cancelled)
                break
            } catch let error as URLError where error.code == .cancelled {
                setStatus(job.id, .cancelled)
                break
            } catch {
                setStatus(job.id, .failed(error.localizedDescription))
            }
        }
    }

    private func report(_ id: Job.ID, page: Int, total: Int, original: CGImage?, translated: CGImage?) {
        setStatus(id, .running(page: page, total: total))
        if let original, let translated {
            previewOriginal = original
            previewTranslated = translated
        }
    }

    private func setStatus(_ id: Job.ID, _ status: JobStatus) {
        if let index = jobs.firstIndex(where: { $0.id == id }) {
            jobs[index].status = status
        }
    }
}
