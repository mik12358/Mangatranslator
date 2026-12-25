import AppKit
import MangaCore
import SwiftUI

/// The options, in a column at the right of the pages that can be hidden.
struct Inspector: View {
    @EnvironmentObject private var model: AppModel
    @Binding var scopeRequest: ScopeEditor.Request?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.l) {
                if !model.jobs.isEmpty {
                    BookOptions(scopeRequest: $scopeRequest)
                    Divider()
                }
                InspectorSection(title: "Languages") { LanguageOptions() }
                InspectorSection(title: "Save to") { OutputFolderOptions() }
                InspectorSection(title: "Translator") { OllamaOptions() }
                InspectorSection(title: "This Mac") { SystemGauges() }
                SettingsLink { Label("Lettering, Format and More…", systemImage: "gearshape") }
                    .buttonStyle(LinkButtonStyle())
                    .font(.callout)
            }
            .padding(Design.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Design.s) {
            SectionTitle(text: title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Books

/// Which pages to translate, and what can be done with the selected book.
private struct BookOptions: View {
    @EnvironmentObject private var model: AppModel
    @Binding var scopeRequest: ScopeEditor.Request?

    /// The selected books, or all of them when none is selected.
    private var jobs: [AppModel.Job] {
        let selected = model.jobs.filter { model.selection.contains($0.id) }
        return selected.isEmpty ? model.jobs : selected
    }

    private var title: String {
        if jobs.count == 1 { return jobs[0].title }
        return model.selection.isEmpty ? "All \(jobs.count) Books" : "\(jobs.count) Selected Books"
    }

    private var scopeLabel: String {
        guard let first = jobs.first else { return "" }
        return jobs.allSatisfy { $0.scope == first.scope } ? first.scope.label : "Different for each book"
    }

    var body: some View {
        let ids = Set(jobs.map(\.id))
        VStack(alignment: .leading, spacing: Design.s) {
            Text(title).font(.headline).lineLimit(2).truncationMode(.middle)
            HStack {
                Text("Pages")
                Spacer()
                Menu(scopeLabel) { ScopeMenu(model: model, ids: ids, scopeRequest: $scopeRequest) }
                    .fixedSize()
                    .disabled(jobs.contains { $0.status == .running || $0.status == .queued })
                    .help("Translate every page, a range, or a sample to try the settings")
            }
            if jobs.contains(where: { $0.scope.isPartial }) {
                Caption("Samples and page ranges are saved in the samples folder, not in the library.")
            }
            if jobs.count == 1, let job = jobs.first { SingleBook(job: job, count: model.jobs.count) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The result of one book, and the actions that go with it.
private struct SingleBook: View {
    @EnvironmentObject private var model: AppModel
    let job: AppModel.Job
    let count: Int

    var body: some View {
        if case let .failed(reason) = job.status {
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        if job.resumablePages > 0, job.status != .running {
            Caption("\(job.resumablePages) pages were done earlier: translating continues from there.")
        }
        if let received = job.received, !received.isComplete, job.status != .running {
            Caption("\(received.found) of \(received.wanted) lines of the external reply received. Import the other "
                    + "files, or apply what there is.")
            Button("Apply Received Translation") { model.applyReceived(job.id) }
                .disabled(model.isRunning)
        }
        if job.hasExport, job.status != .running {
            Button("Import Reply…") { chooseReply(for: job, model: model) }
                .disabled(model.isRunning)
                .help("The external LLM's reply for this book, in one or more files")
        }
        if let result {
            Button(result.title) { NSWorkspace.shared.activateFileViewerSelecting([result.url]) }
        }
        if count > 1 || again, !model.isRunning, model.ollamaStateIsReady {
            Button(again ? "Translate Again" : "Translate Only This Book") {
                model.translate([job.id], replacing: again)
            }
            .help(again ? "Replaces the translated file when the new one is complete" : "")
        }
    }

    private var again: Bool {
        if case .done = job.status { return true }
        if case .skipped = job.status { return true }
        return false
    }

    private var result: (title: String, url: URL)? {
        switch job.status {
        case let .done(url), let .skipped(url): return ("Show Translation in Finder", url)
        case let .exported(url): return ("Show Exported Files", url)
        default: return nil
        }
    }
}

// MARK: - Languages and folder

struct LanguageOptions: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.sourceLanguage) private var source = "en"
    @AppStorage(SettingsKey.targetLanguage) private var target = "it"

    var body: some View {
        VStack(alignment: .leading, spacing: Design.s) {
            HStack(spacing: Design.s) {
                VStack(spacing: Design.s) {
                    row("From") {
                        Picker("From", selection: $source) {
                            ForEach(model.sourceLanguages) { language in
                                Text(language.experimentalSource ? "\(language.name) (experimental)" : language.name)
                                    .tag(language.code)
                            }
                        }
                    }
                    row("To") {
                        Picker("To", selection: $target) {
                            ForEach(Language.targets) { Text($0.name).tag($0.code) }
                        }
                    }
                }
                Button(action: swap) { Image(systemName: "arrow.up.arrow.down") }
                    .buttonStyle(.borderless)
                    .help("Swap the languages")
                    .accessibilityLabel("Swap the languages")
            }
            .disabled(model.isRunning)
            .onChange(of: target) { _, _ in model.refreshResumable() }
            if source == target {
                Text("Choose two different languages.").font(.caption).foregroundStyle(.red)
            } else if Language.with(code: source)?.experimentalSource == true {
                Text("Experimental: original manga are often lettered vertically, and reading vertical text "
                     + "is not reliable yet. Try a sample first.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ title: String, @ViewBuilder picker: () -> some View) -> some View {
        HStack {
            Text(title).frame(width: 40, alignment: .leading)
            picker().labelsHidden().buttonSizing(.flexible)
        }
    }

    private func swap() {
        guard Language.targets.contains(where: { $0.code == source }),
              model.sourceLanguages.contains(where: { $0.code == target }) else { return }
        (source, target) = (target, source)
    }
}

struct OutputFolderOptions: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.outputFolder) private var outputFolder = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Design.s) {
            HStack(spacing: Design.s) {
                Image(systemName: "folder.fill").foregroundStyle(Design.link).accessibilityHidden(true)
                Text(outputFolder.isEmpty ? "Next to each PDF" : (outputFolder as NSString).lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(outputFolder.isEmpty ? "Each translation is saved in the folder of its PDF" : outputFolder)
                Spacer(minLength: 0)
            }
            HStack {
                Button("Choose…") {
                    if let url = chooseFolder("Folder for translated books (for example your Komga library)") {
                        outputFolder = url.path
                    }
                }
                if !outputFolder.isEmpty {
                    Button("Use the PDF's Folder") { outputFolder = "" }
                }
            }
            .controlSize(.small)
        }
        .disabled(model.isRunning)
    }
}

// MARK: - Ollama

/// State of Ollama, choice and download of the model, models in memory.
/// Used by the options and by the first screen.
struct OllamaOptions: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.model) private var modelName = SettingsKey.defaultModel
    @State private var confirmStop = false

    var body: some View {
        VStack(alignment: .leading, spacing: Design.s) {
            HStack(spacing: Design.s) {
                Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(statusText).lineLimit(1).help(detail)
                Spacer(minLength: 0)
                switch model.ollamaState {
                case .ready:
                    Button("Stop") { confirmStop = true }
                        .disabled(model.isRunning)
                        .help("Quit Ollama and free its memory")
                case .unavailable, .unknown:
                    Button("Start") { Task { await model.startOllama() } }
                case .checking, .starting, .stopping:
                    ProgressView().controlSize(.small)
                }
            }
            .controlSize(.small)
            Picker("Model", selection: $modelName) {
                ForEach(choices, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .buttonSizing(.flexible)
            .disabled(model.isRunning)
            .help("The model that translates")
            if model.isPulling, let pull = model.pullProgress {
                download(pull)
            } else if model.ollamaStateIsReady, !model.isInstalled(modelName) {
                HStack {
                    Caption("Not on this Mac yet.")
                    Spacer(minLength: 0)
                    Button("Download") { model.pull(modelName) }.controlSize(.small)
                }
            }
            ForEach(model.runningModels) { running in
                HStack(spacing: Design.s) {
                    Text("\(running.name) in memory, "
                         + ByteCountFormatter.string(fromByteCount: running.size, countStyle: .memory))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button("Unload") { Task { await model.unload(running.name) } }
                        .controlSize(.small)
                        .disabled(model.isRunning)
                        .help("Free the memory used by this model")
                }
            }
            if let message = model.ollamaMessage {
                Caption(message).textSelection(.enabled)
            }
            if let warning = model.ollamaWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .confirmationDialog("Stop Ollama?", isPresented: $confirmStop) {
            Button("Stop Ollama", role: .destructive) { Task { await model.stopOllama() } }
        } message: {
            Text("The loaded models are unloaded and Ollama quits. Other apps that use Ollama "
                 + "(such as PhotoPrism) cannot use it until it is started again.")
        }
    }

    private func download(_ pull: PullProgress) -> some View {
        VStack(alignment: .leading, spacing: Design.xs) {
            HStack {
                if let fraction = pull.fraction {
                    ProgressView(value: fraction).tint(Design.accent).accessibilityLabel("Download of the model")
                    Text("\(Int((fraction * 100).rounded()))%").monospacedDigit()
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                Button("Cancel") { model.cancelPull() }.controlSize(.small)
            }
            Text(pull.totalBytes > 0
                 ? PullProgress.sizeText(completed: pull.completedBytes, total: pull.totalBytes)
                 : pull.status.isEmpty ? "Starting download…" : pull.status.capitalizedFirst)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var choices: [String] {
        var names = model.installedModels
        if !names.contains(where: { OllamaClient.sameModel($0, modelName) }) || !names.contains(modelName) {
            names.append(modelName)
        }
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
        case .ready: return "Ollama is running"
        case .checking: return "Checking Ollama…"
        case .starting: return "Starting Ollama…"
        case .stopping: return "Stopping Ollama…"
        case .unavailable, .unknown: return "Ollama is off"
        }
    }

    private var detail: String {
        if case let .ready(version) = model.ollamaState { return "Version \(version) at \(model.ollamaAddress)" }
        return model.ollamaAddress
    }
}

// MARK: - This Mac

/// Memory, processor and graphics use, in one row.
struct SystemGauges: View {
    @StateObject private var monitor = SystemMonitor()

    var body: some View {
        HStack(spacing: Design.m) {
            gauge("RAM", value: monitor.memoryFraction,
                  detail: "Memory used: \(gb(monitor.memoryUsed)) of \(gb(monitor.memoryTotal)). "
                    + "Free: \(gb(monitor.memoryFree)).")
            gauge("CPU", value: monitor.cpu, detail: "Processor use, all cores together.")
            gauge("GPU", value: monitor.gpu, detail: "Graphics processor use (Ollama runs the model here).")
        }
        .task {
            while !Task.isCancelled {
                monitor.sample()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func gauge(_ title: String, value: Double?, detail: String) -> some View {
        let shown = min(1, max(0, value ?? 0))
        return VStack(alignment: .leading, spacing: Design.xs) {
            HStack(spacing: Design.xs) {
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(value.map { "\(Int(($0 * 100).rounded()))%" } ?? "–").monospacedDigit()
            }
            .font(.caption)
            Capsule()
                .fill(.quaternary)
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { geometry in
                        Capsule().fill(color(shown)).frame(width: geometry.size.width * shown)
                    }
                }
        }
        .frame(maxWidth: .infinity)
        .help(detail)
        .accessibilityElement(children: .combine)
    }

    private func color(_ value: Double) -> Color {
        value < 0.7 ? .green : value < 0.9 ? .orange : .red
    }

    private func gb(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }
}
