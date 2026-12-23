import AppKit
import MangaCore
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: UpdateChecker
    @AppStorage(SettingsKey.autoStartOllama) private var autoStartOllama = false
    @State private var isTargeted = false

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 10) {
                UpdateBanner()
                OllamaPanel()
                LanguageBar()
                OutputFolderRow()
                JobList(isTargeted: isTargeted)
                    .frame(minHeight: 110)
                ListButtons()
                ProgressPanel()
                ActivityPanel()
            }
            .padding()
            .frame(minWidth: 460, idealWidth: 500)

            PreviewPane()
                .frame(minWidth: 420)
        }
        .frame(minWidth: 960, minHeight: 680)
        .dropDestination(for: URL.self) { urls, _ in
            // Text files are replies from an external LLM; the rest are books.
            let replies = urls.filter { ["md", "markdown", "txt"].contains($0.pathExtension.lowercased()) }
            let books = urls.filter { !replies.contains($0) }
            if !books.isEmpty { model.add(books) }
            if !replies.isEmpty { model.importReplies(replies) }
            return true
        } isTargeted: { isTargeted = $0 }
        .alert(item: $model.pendingImport) { pending in
            Alert(
                title: Text("Part of the translation is still missing"),
                message: Text("“\(pending.title)”: \(pending.coverage.found) of \(pending.coverage.wanted) balloons "
                              + "have been received. If the LLM wrote more files, wait and import (or drop) them too; "
                              + "they are added to these lines."),
                primaryButton: .default(Text("Wait for the Rest")),
                secondaryButton: .destructive(Text(model.settings.recoverWithLocalModel
                                                   ? "Apply Now (Translate the Rest Locally)"
                                                   : "Apply Now")) {
                    model.applyReceived(pending.jobID)
                })
        }
        .task {
            await model.refreshOllama(autoStart: autoStartOllama)
            // Keep the list of loaded models current.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if case .ready = model.ollamaState { await model.refreshStatus() }
            }
        }
        .task {
            // The check itself runs at most once a day.
            while !Task.isCancelled {
                await updates.checkIfDue()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    @MainActor
    static func choose(into model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .folder]
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose PDFs to add, or folders that contain them"
        if panel.runModal() == .OK { model.add(panel.urls) }
    }
}

// MARK: - Ollama

struct OllamaPanel: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.model) private var modelName = SettingsKey.defaultModel
    @State private var confirmStop = false

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Circle().fill(color).frame(width: 10, height: 10)
                    Text(statusText)
                    Spacer()
                    switch model.ollamaState {
                    case .ready:
                        Button("Stop Ollama") { confirmStop = true }
                            .disabled(model.isRunning)
                    case .unavailable, .unknown:
                        Button("Start Ollama") { Task { await model.startOllama() } }
                    case .checking, .starting, .stopping:
                        ProgressView().controlSize(.small)
                    }
                    Button {
                        Task { await model.refreshStatus() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Check Ollama again")
                }
                if let message = model.ollamaMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if let warning = model.ollamaWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
                HStack {
                    Picker("Model", selection: $modelName) {
                        ForEach(choices, id: \.self) { Text($0).tag($0) }
                    }
                    .disabled(model.isRunning)
                    if case .ready = model.ollamaState, !model.isInstalled(modelName), !model.isPulling {
                        Button("Download") { model.pull(modelName) }
                    }
                }
                if model.isPulling, let pull = model.pullProgress {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            if let fraction = pull.fraction {
                                ProgressView(value: fraction)
                                Text("\(Int((fraction * 100).rounded()))%").monospacedDigit()
                            } else {
                                ProgressView().progressViewStyle(.linear)
                            }
                            Button("Cancel") { model.cancelPull() }
                                .controlSize(.small)
                        }
                        HStack {
                            Text(pull.status.isEmpty ? "Starting download…" : pull.status.capitalizedFirst)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            if pull.totalBytes > 0 {
                                Text(PullProgress.sizeText(completed: pull.completedBytes, total: pull.totalBytes))
                                    .monospacedDigit()
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                if !model.runningModels.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("In memory").font(.caption).foregroundStyle(.secondary)
                        ForEach(model.runningModels) { running in
                            HStack {
                                Image(systemName: "memorychip")
                                Text(running.name)
                                Text(ByteCountFormatter.string(fromByteCount: running.size, countStyle: .memory))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Unload") { Task { await model.unload(running.name) } }
                                    .controlSize(.small)
                                    .disabled(model.isRunning)
                            }
                            .font(.callout)
                        }
                    }
                }
            }
            .padding(4)
        } label: {
            Text("Ollama")
        }
        .confirmationDialog("Stop Ollama?", isPresented: $confirmStop) {
            Button("Stop Ollama", role: .destructive) { Task { await model.stopOllama() } }
        } message: {
            Text("The loaded models are unloaded and Ollama quits. Other apps that use Ollama "
                 + "(such as PhotoPrism) cannot use it until it is started again.")
        }
    }

    private var choices: [String] {
        var names = model.installedModels
        if !names.contains(where: { OllamaClient.sameModel($0, modelName) }) { names.append(modelName) }
        return names.sorted()
    }

    private var color: Color {
        switch model.ollamaState {
        case .ready: return .green
        case .checking, .starting, .stopping: return .yellow
        case .unavailable: return .red
        case .unknown: return .gray
        }
    }

    private var statusText: String {
        switch model.ollamaState {
        case let .ready(version): return "Running (version \(version)) at \(model.ollamaAddress)"
        case .checking: return "Checking…"
        case .starting: return "Starting…"
        case .stopping: return "Stopping…"
        case .unavailable: return "Not running"
        case .unknown: return "Unknown"
        }
    }
}

struct LanguageBar: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.sourceLanguage) private var source = "en"
    @AppStorage(SettingsKey.targetLanguage) private var target = "it"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Picker("From", selection: $source) {
                    ForEach(model.sourceLanguages) { language in
                        Text(language.experimentalSource ? "\(language.name) (experimental)" : language.name)
                            .tag(language.code)
                    }
                }
                Button {
                    let old = source
                    if Language.targets.contains(where: { $0.code == old }),
                       model.sourceLanguages.contains(where: { $0.code == target }) {
                        source = target
                        target = old
                    }
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .buttonStyle(.borderless)
                .help("Swap the languages")
                Picker("To", selection: $target) {
                    ForEach(Language.targets) { language in
                        Text(language.name).tag(language.code)
                    }
                }
            }
            .disabled(model.isRunning)
            .onChange(of: target) { _, _ in model.refreshResumable() }
            if source == target {
                Text("Choose two different languages.").font(.caption).foregroundStyle(.red)
            } else if Language.with(code: source)?.experimentalSource == true {
                Text("Experimental: original manga are often lettered vertically, and reading vertical text "
                     + "is not reliable yet. Try a sample first.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }
}

struct OutputFolderRow: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.outputFolder) private var outputFolder = ""

    var body: some View {
        HStack {
            Text("Library:")
            Text(outputFolder.isEmpty ? "same folder as the PDF" : outputFolder)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
                .help(outputFolder)
            Spacer()
            Button("Choose…") {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false
                panel.canChooseDirectories = true
                panel.canCreateDirectories = true
                panel.message = "Folder for translated books (for example your Komga library)"
                if panel.runModal() == .OK, let url = panel.url { outputFolder = url.path }
            }
            if !outputFolder.isEmpty {
                Button("Reset") { outputFolder = "" }
            }
        }
        .disabled(model.isRunning)
        .help("Full translations go here. Samples and page ranges go to the samples folder set in Settings.")
    }
}

// MARK: - Books

/// Lets the user pick reply files of an external LLM; each goes to the
/// exported book it belongs to, which is added back to the list if needed.
@MainActor
func chooseReplies(model: AppModel) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.plainText, .text]
        + ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
    panel.allowsMultipleSelection = true
    panel.message = "Choose the external LLM's replies (one or more files, for one or more books)"
    panel.prompt = "Import"
    if panel.runModal() == .OK, !panel.urls.isEmpty {
        model.importReplies(panel.urls)
    }
}

/// Lets the user pick the reply files of an external LLM for an exported book.
@MainActor
func chooseReply(forExport summary: AppModel.ExportSummary, model: AppModel) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.plainText, .text]
        + ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
    panel.allowsMultipleSelection = true
    panel.message = "Choose the external LLM's reply for “\(summary.title)” (one or more files)"
    panel.prompt = "Import"
    if panel.runModal() == .OK, !panel.urls.isEmpty {
        model.importReplies(panel.urls, forBookKey: summary.bookKey)
    }
}

/// Lets the user pick the reply files of an external LLM for a book.
@MainActor
func chooseReply(for job: AppModel.Job, model: AppModel) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.plainText, .text]
        + ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
    panel.allowsMultipleSelection = true
    panel.message = "Choose the external LLM's reply for “\(job.title)” (one or more files)"
    panel.prompt = "Import"
    if panel.runModal() == .OK, !panel.urls.isEmpty {
        model.importTranslation(for: job.id, files: panel.urls)
    }
}

struct JobList: View {
    @EnvironmentObject private var model: AppModel
    let isTargeted: Bool
    @State private var editing: ScopeEditor.Request?
    @State private var exporting: ExportSheet.Request?

    var body: some View {
        Group {
            if model.jobs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.doc")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Drop manga PDFs or folders here")
                        .foregroundStyle(.secondary)
                    Text("Nothing starts until you choose what to translate.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $model.selection) {
                    ForEach(model.jobs) { job in
                        JobRow(job: job, editing: $editing)
                            .tag(job.id)
                    }
                }
                .contextMenu(forSelectionType: AppModel.Job.ID.self) { ids in
                    rowMenu(ids)
                } primaryAction: { ids in
                    model.translate(ids)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isTargeted ? Color.accentColor : Color.secondary.opacity(0.3),
                        lineWidth: isTargeted ? 2 : 1)
        )
        .sheet(item: $editing) { request in
            ScopeEditor(request: request)
        }
        .sheet(item: $exporting) { request in
            ExportSheet(request: request)
        }
    }

    @ViewBuilder
    private func rowMenu(_ ids: Set<AppModel.Job.ID>) -> some View {
        if !ids.isEmpty {
            Button("Translate") { model.translate(ids) }
                .disabled(model.isRunning)
            Divider()
            Button("All Pages") { model.setScope(.all, for: ids) }
            Button("Page Range…") { editing = .init(ids: ids, kind: .range) }
            Menu("Sample") {
                ForEach([5, 10, 25], id: \.self) { percent in
                    Button("\(percent)%") { model.setScope(.sample(percent: percent), for: ids) }
                }
                Button("Custom…") { editing = .init(ids: ids, kind: .sample) }
            }
            Divider()
            Button("Export for External LLM…") { exporting = .init(ids: ids) }
                .disabled(model.isRunning)
            if ids.count == 1, let job = model.jobs.first(where: { ids.contains($0.id) }) {
                Button("Import Translation…") { chooseReply(for: job, model: model) }
                    .disabled(model.isRunning || !job.hasExport)
            }
            if ids.count == 1, let job = model.jobs.first(where: { ids.contains($0.id) }), job.received != nil {
                Button("Apply Received Translation") { model.applyReceived(job.id) }
                    .disabled(model.isRunning)
                Button("Clear Imported Lines") { model.clearReceived(ids) }
                    .disabled(model.isRunning)
            }
            if model.jobs.contains(where: { ids.contains($0.id) && $0.resumablePages > 0 }) {
                Button("Start Over") { model.startOver(ids) }
                    .disabled(model.isRunning)
            }
            Divider()
            Button("Show PDF in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(
                    model.jobs.filter { ids.contains($0.id) }.map(\.url))
            }
            Button("Remove from List") { model.remove(ids) }
        }
    }
}

struct JobRow: View {
    @EnvironmentObject private var model: AppModel
    let job: AppModel.Job
    @Binding var editing: ScopeEditor.Request?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Image(systemName: icon).foregroundStyle(tint)
                Text(job.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Menu {
                    Button("All Pages") { model.setScope(.all, for: [job.id]) }
                    Button("Page Range…") { editing = .init(ids: [job.id], kind: .range) }
                    ForEach([5, 10, 25], id: \.self) { percent in
                        Button("Sample \(percent)%") { model.setScope(.sample(percent: percent), for: [job.id]) }
                    }
                    Button("Custom Sample…") { editing = .init(ids: [job.id], kind: .sample) }
                } label: {
                    Text(job.scope.label)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(job.status == .running)
                .help("Which pages to translate")
            }
            HStack {
                Text("\(job.plannedPages) of \(job.pageCount) pages")
                if job.resumablePages > 0, job.status != .running {
                    Text("· \(job.resumablePages) done earlier, will resume")
                        .foregroundStyle(.orange)
                        .help("Translating again continues from these pages. Use Start Over in the menu to discard them.")
                }
                Spacer()
                if let received = job.received, !received.isComplete, job.status != .running {
                    Text("\(received.found) of \(received.wanted) received")
                        .foregroundStyle(.orange)
                        .help("Lines of the external reply imported so far. Import the other files, "
                              + "or choose Apply to translate the rest locally.")
                    Button("Apply") { model.applyReceived(job.id) }
                        .buttonStyle(.borderless)
                        .disabled(model.isRunning)
                }
                if job.hasExport, job.status != .running {
                    Button("Import…") { chooseReply(for: job, model: model) }
                        .buttonStyle(.borderless)
                        .disabled(model.isRunning)
                        .help("Import the external LLM's reply for this book (one or more files; "
                              + "files imported later are added to the earlier ones)")
                }
                Text(statusText)
                    .foregroundStyle(job.status == .running ? Color.accentColor : .secondary)
                if model.hasReview(job.id) {
                    Button("Review") { model.showReview(of: job.id) }
                        .buttonStyle(.borderless)
                        .help("Browse the translated pages in the preview")
                }
                if case let .done(url) = job.status {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .help("Show the translated book in the Finder")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if case let .failed(reason) = job.status {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        switch job.status {
        case .idle: return "doc"
        case .queued: return "clock"
        case .running: return "gearshape.2"
        case .done: return "checkmark.circle.fill"
        case .skipped: return "arrow.uturn.right.circle"
        case .exported: return "square.and.arrow.up"
        case .cancelled: return "stop.circle"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch job.status {
        case .done: return .green
        case .failed: return .red
        case .running: return .accentColor
        default: return .secondary
        }
    }

    private var statusText: String {
        switch job.status {
        case .idle: return "Not translated"
        case .queued: return "Waiting"
        case .running: return "Translating…"
        case .done: return job.scope.isPartial ? "Sample saved" : "Done"
        case .skipped: return "Already translated"
        case .exported: return "Exported, waiting for the reply"
        case .cancelled: return "Stopped"
        case .failed: return "Failed"
        }
    }
}

/// Sheet for a page range or a custom sample percentage.
struct ScopeEditor: View {
    struct Request: Identifiable {
        enum Kind { case range, sample }
        let id = UUID()
        let ids: Set<AppModel.Job.ID>
        let kind: Kind
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let request: Request
    @State private var first = 1
    @State private var last = 10
    @State private var percent = 10

    private var maxPages: Int {
        model.jobs.filter { request.ids.contains($0.id) }.map(\.pageCount).max() ?? 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch request.kind {
            case .range:
                Text("Translate a page range").font(.headline)
                Stepper("First page: \(first)", value: $first, in: 1...max(1, maxPages))
                Stepper("Last page: \(last)", value: $last, in: 1...max(1, maxPages))
                Text("A page range is saved in the samples folder, not in the library.")
                    .font(.caption).foregroundStyle(.secondary)
            case .sample:
                Text("Translate a sample").font(.headline)
                Stepper("\(percent)% of the pages", value: $percent, in: 1...100)
                Text("Pages spread evenly through the book. Samples are saved in the samples folder "
                     + "and named after the model, so you can compare models.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("OK") {
                    let scope: TranslationScope = request.kind == .range
                        ? .range(first: first, last: last)
                        : .sample(percent: percent)
                    model.setScope(scope, for: request.ids)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            last = min(10, maxPages)
            if let job = model.jobs.first(where: { request.ids.contains($0.id) }) {
                switch job.scope {
                case let .range(a, b):
                    first = min(a, b)
                    last = max(a, b)
                case let .sample(p):
                    percent = p
                case .all:
                    break
                }
            }
        }
    }
}

struct ListButtons: View {
    @EnvironmentObject private var model: AppModel

    /// Books that "Translate All" picks up.
    static func waiting(_ job: AppModel.Job) -> Bool {
        switch job.status {
        case .idle, .cancelled, .failed: return true
        default: return false
        }
    }

    var body: some View {
        HStack {
            Button("Add…") { MainView.choose(into: model) }
            Button("Remove") { model.remove(model.selection) }
                .disabled(model.selection.isEmpty || model.isRunning)
            Button("Clear Finished") { model.clearFinished() }
                .disabled(model.isRunning || !model.jobs.contains { $0.status.isFinished })
            Spacer()
            if model.isRunning {
                Button("Stop") { model.stop() }
            } else {
                Button("Translate Selected") { model.translate(model.selection) }
                    .disabled(model.selection.isEmpty)
                Button("Translate All") { model.translate() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.jobs.contains(where: Self.waiting))
            }
        }
    }
}

// MARK: - Progress and activity

struct ProgressPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let progress = model.progress {
            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Book \(progress.bookIndex) of \(progress.bookCount)").bold()
                        Text(progress.bookTitle).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if let left = progress.totalTimeLeft, model.isRunning {
                            Text("All: \(ProgressEstimator.format(left)) left").foregroundStyle(.secondary)
                        }
                    }
                    ProgressView(value: Double(progress.pagesDone), total: Double(max(1, progress.pagesPlanned)))
                    HStack {
                        Text("Page \(progress.page) of \(progress.pages)")
                        Spacer()
                        if let perPage = progress.estimator.secondsPerPage {
                            Text(String(format: "%.1f s per page", perPage)).foregroundStyle(.secondary)
                        }
                        if let left = progress.bookTimeLeft, model.isRunning {
                            Text("· book: \(ProgressEstimator.format(left)) left").foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout)
                    ProgressView(value: Double(progress.bookPagesDone), total: Double(max(1, progress.pages)))
                        .tint(.secondary)
                    if model.isRunning, let stage = progress.stage {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(stage.title).bold()
                            Text(progress.stageDetail).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .font(.callout)
                    } else if !model.isRunning {
                        Text("Finished: \(progress.pagesDone) pages translated.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(4)
            } label: {
                Text("Progress")
            }
        }
    }
}

struct ActivityPanel: View {
    @EnvironmentObject private var log: ActivityLog
    @Environment(\.openWindow) private var openWindow
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ScrollViewReader { proxy in
                List(log.entries.suffix(200)) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: icon(entry.level)).foregroundStyle(color(entry.level))
                        Text(entry.date, style: .time).foregroundStyle(.secondary)
                        Text(entry.message).textSelection(.enabled)
                    }
                    .font(.caption)
                    .id(entry.id)
                }
                .frame(minHeight: 60, idealHeight: 140)
                .onChange(of: log.entries.last?.id) { _, last in
                    if let last { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
            HStack {
                Spacer()
                Button("Clear") { log.clearScreen() }
                Button("Open Logs") { openWindow(id: WindowID.logs) }
            }
            .controlSize(.small)
        } label: {
            Text("Activity")
        }
    }

    private func icon(_ level: LogEntry.Level) -> String {
        switch level {
        case .info: return "info.circle"
        case .warning: return "exclamationmark.triangle"
        case .error: return "xmark.octagon"
        }
    }

    private func color(_ level: LogEntry.Level) -> Color {
        switch level {
        case .info: return .secondary
        case .warning: return .orange
        case .error: return .red
        }
    }
}

extension String {
    /// "pulling manifest" → "Pulling manifest"
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

/// Options for exporting books to an external LLM.
struct ExportSheet: View {
    struct Request: Identifiable {
        let id = UUID()
        let ids: Set<AppModel.Job.ID>
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let request: Request
    @AppStorage(SettingsKey.exportSplit) private var split = false
    @AppStorage(SettingsKey.exportSplitPages) private var splitPages = 50
    @AppStorage(SettingsKey.exportGlossary) private var glossary = true
    @AppStorage(SettingsKey.exportsFolder) private var folderPath = ""
    @AppStorage(SettingsKey.exportSeriesNotes) private var seriesNotes = true

    private var notesAvailable: Bool {
        model.jobs.contains { request.ids.contains($0.id) && SeriesNotes.load(forBookAt: $0.url) != nil }
    }

    private var folder: URL {
        folderPath.isEmpty ? AppFolders.defaultExports : URL(fileURLWithPath: folderPath, isDirectory: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Export for an external LLM").font(.headline)
            Text("The app reads the text of the chosen pages and writes a Markdown file with translation "
                 + "instructions and every balloon. Give it to an LLM such as Claude: it returns a Markdown file. "
                 + "Drop that file on this window, or use Import… on the book. If the book is split into parts, "
                 + "give all the parts to the LLM in the same conversation.")
                .fixedSize(horizontal: false, vertical: true)
            Label("Only the text of the balloons leaves your Mac, never the images.", systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)
            Toggle("Add a glossary of names and recurring terms to fill in", isOn: $glossary)
            Toggle(notesAvailable
                   ? "Add the translation notes of earlier volumes of the series (found)"
                   : "Add the translation notes of earlier volumes of the series (none yet)",
                   isOn: $seriesNotes)
                .help("The notes come from the reply of an earlier volume in the same folder: characters, "
                      + "forms of address and chosen terms.")
            HStack {
                Toggle("Split into one file every", isOn: $split)
                Stepper("\(splitPages) pages", value: $splitPages, in: 5...500, step: 5)
                    .disabled(!split)
            }
            HStack {
                Text("Folder:")
                Text(folder.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.canCreateDirectories = true
                    if panel.runModal() == .OK, let url = panel.url { folderPath = url.path }
                }
            }
            Text("The book's page setting applies (all pages, a range or a sample). Keep the same setting "
                 + "when you import the reply.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Export") {
                    model.export(request.ids, options: .init(split: split, splitPages: splitPages,
                                                             glossary: glossary, folder: folder,
                                                             seriesNotes: seriesNotes))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
