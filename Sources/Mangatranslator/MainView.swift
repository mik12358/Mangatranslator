import AppKit
import MangaCore
import SwiftUI
import UniformTypeIdentifiers

/// The main window: the books and the tools on the left, the pages in the
/// middle, the options on the right and one status line at the bottom.
struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: UpdateChecker
    @AppStorage(SettingsKey.autoStartOllama) private var autoStartOllama = false
    @AppStorage(SettingsKey.model) private var modelName = SettingsKey.defaultModel
    @AppStorage(SettingsKey.sourceLanguage) private var source = "en"
    @AppStorage(SettingsKey.targetLanguage) private var target = "it"
    @AppStorage("sidebarVisible") private var sidebarVisible = true
    @AppStorage("inspectorVisible") private var inspectorVisible = true
    @State private var isTargeted = false
    @State private var scopeRequest: ScopeEditor.Request?
    @State private var exportRequest: ExportSheet.Request?

    private var showsWelcome: Bool { model.jobs.isEmpty && model.reviewPage == nil }

    private var columns: Binding<NavigationSplitViewVisibility> {
        Binding(get: { sidebarVisible ? .all : .detailOnly }, set: { sidebarVisible = $0 != .detailOnly })
    }

    var body: some View {
        NavigationSplitView(columnVisibility: columns) {
            BookSidebar(scopeRequest: $scopeRequest, exportRequest: $exportRequest)
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 420)
        } detail: {
            VStack(spacing: 0) {
                UpdateBanner()
                HStack(spacing: 0) {
                    Group {
                        if showsWelcome { WelcomeView() } else { PreviewPane() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if inspectorVisible && !showsWelcome {
                        Divider()
                        Inspector(scopeRequest: $scopeRequest)
                            .frame(width: Design.inspectorWidth)
                    }
                }
                Divider()
                StatusBar(step: step)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 980, minHeight: 620)
        .navigationTitle("Mangatranslator")
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: Design.largeCorner)
                    .strokeBorder(Design.accent, lineWidth: 3)
                    .padding(Design.xs)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            // Text files are replies from an external LLM; the rest are books.
            let replies = urls.filter { ["md", "markdown", "txt"].contains($0.pathExtension.lowercased()) }
            let books = urls.filter { !replies.contains($0) }
            if !books.isEmpty { model.add(books) }
            if !replies.isEmpty { model.importReplies(replies) }
            return true
        } isTargeted: { isTargeted = $0 }
        .sheet(item: $scopeRequest) { ScopeEditor(request: $0) }
        .sheet(item: $exportRequest) { ExportSheet(request: $0) }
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
        .onChange(of: model.selection) { _, selection in
            guard selection.count == 1, let id = selection.first else { return }
            if model.isRunning, model.jobs.contains(where: { $0.id == id && $0.status == .running }) {
                model.followRun()
            } else if model.hasReview(id) {
                if model.reviewBook?.id != id || model.isRunning { model.showReview(of: id) }
            } else {
                model.followProgress = false
            }
        }
        .task {
            await model.refreshOllama(autoStart: autoStartOllama)
            // Notice when Ollama is started or stopped elsewhere, and keep the
            // list of loaded models current.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if model.ollamaStateIsReady || model.ollamaState == .unavailable {
                    await model.refreshStatus(polling: true)
                }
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

    private var subtitle: String {
        if let job = model.coverJob { return job.title }
        guard let book = model.reviewBook, let page = model.reviewPage else { return "" }
        return "\(book.title), page \(page.pageNumber)"
    }

    // MARK: - Main button

    private var step: NextStep {
        let server: NextStep.Server
        var installed = model.isInstalled(modelName)
        switch model.ollamaState {
        case .ready: server = .ready
        case .unavailable where autoStartOllama:
            // Translating starts it; which models it has is known only then.
            server = .ready
            installed = true
        case .unavailable: server = .off
        case .unknown, .checking, .starting, .stopping: server = .busy
        }
        return NextStep.decide(isRunning: model.isRunning, books: model.jobs.count,
                               waiting: model.jobs.filter(\.isWaiting).count, selected: model.selection.count,
                               server: server, modelInstalled: installed,
                               isDownloading: model.isPulling)
    }

    private func perform(_ step: NextStep) {
        switch step {
        case .stop: model.stop()
        case .addBooks: Self.choose(into: model)
        case .startOllama: Task { await model.startOllama() }
        case .downloadModel: model.pull(modelName)
        case .translateWaiting: model.translate()
        case .translateSelected: model.translate(model.selection)
        case .waitForOllama, .waitForDownload, .nothing: break
        }
    }

    private func symbol(_ step: NextStep) -> String {
        switch step {
        case .stop: return "stop.fill"
        case .addBooks: return "plus"
        case .startOllama: return "power"
        case .downloadModel, .waitForDownload: return "arrow.down.circle"
        case .waitForOllama: return "hourglass"
        case .translateWaiting, .translateSelected: return "character.bubble"
        case .nothing: return "checkmark"
        }
    }

    private var translatesNow: Bool {
        switch step {
        case .translateWaiting, .translateSelected: return true
        default: return false
        }
    }

    private var mainButton: some View {
        Button { perform(step) } label: {
            Label(step.title, systemImage: symbol(step)).labelStyle(.titleAndIcon)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { Self.choose(into: model) } label: { Label("Add Books…", systemImage: "plus") }
                .help("Add PDFs, or folders that contain them (Command-O)")
        }
        ToolbarItem(placement: .primaryAction) {
            Group {
                if step.isAction {
                    mainButton.buttonStyle(.borderedProminent).tint(Design.accent)
                } else {
                    mainButton
                }
            }
            .disabled(!step.isAction || (translatesNow && source == target))
            .help(translatesNow && source == target ? "Choose two different languages first" : step.title)
        }
        ToolbarItem(placement: .primaryAction) {
            Button { inspectorVisible.toggle() } label: {
                Label("Show or Hide the Options", systemImage: "sidebar.trailing")
            }
            .help("Show or hide the options (Option-Command-I)")
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(showsWelcome)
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

extension AppModel.Job {
    /// A book that "Translate Books" picks up.
    var isWaiting: Bool {
        switch status {
        case .idle, .cancelled, .failed: return true
        default: return false
        }
    }
}

extension AppModel.Job {
    /// An external translation is being applied, or was when it stopped.
    var isApplying: Bool {
        if case .apply = task { return true }
        return false
    }

    var isExporting: Bool {
        if case .export = task { return true }
        return false
    }
}

extension AppModel {
    /// The book whose cover is shown in the middle, when there are no
    /// translated pages to show for it; nil when a review is shown.
    var coverJob: Job? {
        if isRunning && followProgress {
            if let running = jobs.first(where: { $0.status == .running }), !hasReview(running.id) { return running }
            return reviewPage == nil ? jobs.first : nil
        }
        if selection.count == 1, let job = jobs.first(where: { selection.contains($0.id) }), !hasReview(job.id) {
            return job
        }
        return reviewPage == nil ? jobs.first : nil
    }

    /// Goes back to the page being translated.
    func followRun() {
        followProgress = true
        if let job = jobs.first(where: { $0.status == .running }), hasReview(job.id) { reviewBookID = job.id }
        showPage(Int.max)
    }
}

/// What is going on, in one line, with the progress and the activity log.
struct StatusBar: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var log: ActivityLog
    let step: NextStep
    @State private var showsActivity = false
    /// Warnings after this moment have not been looked at yet.
    @State private var seenUntil = Date.distantPast

    private var problems: [LogEntry] {
        log.entries.filter { $0.level != .info && $0.date > seenUntil }
    }

    var body: some View {
        HStack(spacing: Design.m) {
            if model.isRunning {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text(running).lineLimit(1).help(model.progress?.stageDetail ?? "")
                Spacer(minLength: Design.s)
                if let progress = model.progress {
                    ProgressView(value: Double(min(progress.pagesDone, progress.pagesPlanned)),
                                 total: Double(max(1, progress.pagesPlanned)))
                        .tint(Design.accent)
                        .frame(width: 160)
                        .accessibilityLabel("Progress of all the books")
                    Text("\(progress.pagesDone) of \(progress.pagesPlanned) pages")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            } else if let problem = problems.last(where: { $0.level == .error }) ?? problems.last {
                Image(systemName: problem.level.symbol).foregroundStyle(problem.level.color)
                Text(problem.message).lineLimit(1).truncationMode(.tail).help(problem.message)
                Spacer(minLength: Design.s)
            } else {
                Image(systemName: finished ? "checkmark.circle.fill" : "info.circle")
                    .foregroundStyle(finished ? Color.green : Color.secondary)
                Text(hint).lineLimit(1).foregroundStyle(.secondary).help(hint)
                Spacer(minLength: Design.s)
            }
            Button { showsActivity = true } label: {
                Label(problems.isEmpty ? "Activity" : "Activity (\(problems.count))", systemImage: "list.bullet.rectangle")
            }
            .buttonStyle(LinkButtonStyle())
            .help("What the app has done, with its warnings")
            .popover(isPresented: $showsActivity, arrowEdge: .top) { ActivityList() }
        }
        .font(.callout)
        .padding(.horizontal, Design.l)
        .frame(height: 38)
        .onChange(of: showsActivity) { _, _ in seenUntil = Date() }
        .onChange(of: model.isRunning) { _, isRunning in if isRunning { seenUntil = Date() } }
    }

    /// The last run went to the end and nothing else is waiting.
    private var finished: Bool { step == .nothing && (model.progress?.pagesDone ?? 0) > 0 }

    private var running: String {
        guard let progress = model.progress else { return "Starting…" }
        var parts = [progress.stage?.title ?? "Working"]
        if progress.bookCount > 1 { parts.append("book \(max(1, progress.bookIndex)) of \(progress.bookCount)") }
        if let left = progress.totalTimeLeft { parts.append("about \(ProgressEstimator.format(left)) left") }
        return parts.joined(separator: " · ")
    }

    private var hint: String {
        if let message = model.ollamaMessage, step != .nothing { return message }
        if finished, let done = model.progress?.pagesDone {
            return "Finished: \(done) page\(done == 1 ? "" : "s")."
        }
        switch step {
        case .addBooks: return "Drop manga PDFs on the window to start."
        case .startOllama: return "Ollama is off: start it to translate."
        case .waitForOllama: return "Checking Ollama…"
        case .downloadModel: return "The chosen model is not on this Mac yet: download it first."
        case .waitForDownload: return "Downloading the model. You can go on adding books."
        case .translateWaiting, .translateSelected: return "Ready. Nothing starts until you click Translate."
        case .nothing where model.jobs.contains(where: { if case .exported = $0.status { return true } else { return false } }):
            return "Waiting for the reply of the external LLM: drop its file on the window when it is ready."
        case .nothing: return "No book is waiting. Add more, or translate one again from its menu."
        case .stop: return ""
        }
    }
}

/// The activity log, in the popover of the status line.
struct ActivityList: View {
    @EnvironmentObject private var log: ActivityLog
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Design.s) {
                        ForEach(log.entries.suffix(200)) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: Design.s) {
                                Image(systemName: entry.level.symbol).foregroundStyle(entry.level.color)
                                Text(entry.date, style: .time).foregroundStyle(.secondary).monospacedDigit()
                                Text(entry.message)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .font(.callout)
                            .id(entry.id)
                        }
                    }
                    .padding(Design.l)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear { if let last = log.entries.last?.id { proxy.scrollTo(last, anchor: .bottom) } }
                .onChange(of: log.entries.last?.id) { _, last in
                    if let last { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
            .overlay {
                if log.entries.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
            }
            Divider()
            HStack {
                Button("Clear") { log.clearScreen() }
                Spacer()
                Button("Open Logs") { openWindow(id: WindowID.logs) }
            }
            .padding(Design.m)
        }
        .frame(width: 520, height: 360)
    }
}
