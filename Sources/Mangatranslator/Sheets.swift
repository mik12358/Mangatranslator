import AppKit
import MangaCore
import SwiftUI
import UniformTypeIdentifiers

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
                Text("Translate a page range").font(.title3.weight(.semibold))
                Stepper("First page: \(first)", value: $first, in: 1...max(1, maxPages))
                Stepper("Last page: \(last)", value: $last, in: 1...max(1, maxPages))
                Text("A page range is saved in the samples folder, not in the library.")
                    .font(.caption).foregroundStyle(.secondary)
            case .sample:
                Text("Translate a sample").font(.title3.weight(.semibold))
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
                .buttonStyle(.borderedProminent)
                .tint(Design.accent)
            }
        }
        .padding(Design.xl)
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
            Text("Export for an external LLM").font(.title3.weight(.semibold))
            Text("The app reads the text of the chosen pages and writes a Markdown file with translation "
                 + "instructions and every balloon. Give it to the LLM of your choice: it returns a Markdown file. "
                 + "Drop that file on the main window, or use Import Reply…. If the book is split into parts, "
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
                    if let url = chooseFolder("Folder for the exported Markdown files") { folderPath = url.path }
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
                .buttonStyle(.borderedProminent)
                .tint(Design.accent)
            }
        }
        .padding(Design.xl)
        .frame(width: 520)
    }
}
