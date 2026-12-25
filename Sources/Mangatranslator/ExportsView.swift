import MangaCore
import SwiftUI

/// The books exported for an external LLM on this Mac, with what has been
/// received so far, so that a reply can be imported days later.
struct ExportsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection = Set<String>()
    @State private var confirmDelete = false
    @State private var exportRequest: ExportSheet.Request?

    /// What Export Books would export: the books selected in the main window, or all.
    private var books: Set<AppModel.Job.ID> {
        model.selection.isEmpty ? Set(model.jobs.map(\.id)) : model.selection
    }

    private var selected: [AppModel.ExportSummary] {
        model.exports.filter { selection.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Design.m) {
                step(1, "Export", "The text of the balloons becomes a Markdown file. The images stay on this Mac.") {
                    Button(model.selection.isEmpty ? "Export All Books…"
                           : books.count == 1 ? "Export Selected Book…" : "Export \(books.count) Selected Books…") {
                        exportRequest = .init(ids: books)
                    }
                    .disabled(model.isRunning || books.isEmpty)
                }
                step(2, "Translate elsewhere", "Give the file to any AI, online or not. It answers with a Markdown file.") {
                    EmptyView()
                }
                step(3, "Import the reply", "The app letters the pages. Dropping the file on the main window works too.") {
                    Button("Import Reply…") { chooseReplies(model: model) }
                        .disabled(model.isRunning || model.exports.isEmpty)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(Design.l)
            if model.exports.isEmpty {
                ContentUnavailableView("Nothing Exported Yet",
                                       systemImage: "arrow.left.arrow.right.square",
                                       description: Text("Exported books stay here until you delete them, so a reply "
                                                         + "can be imported days later."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(model.exports, selection: $selection) {
                    TableColumn("Book") { summary in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(summary.title).lineLimit(1)
                            Text(details(summary))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .width(min: 220, ideal: 360)
                    TableColumn("Exported") { summary in
                        Text(summary.created.formatted(date: .abbreviated, time: .shortened))
                    }
                    .width(min: 120, ideal: 140)
                    TableColumn("Received") { summary in
                        ReceivedLabel(summary: summary)
                    }
                    .width(min: 150, ideal: 180)
                    TableColumn("") { summary in
                        HStack(spacing: 6) {
                            Button("Show Files") { model.showFiles(of: summary) }
                            Button("Import…") { chooseReply(forExport: summary, model: model) }
                                .disabled(model.isRunning || !summary.pdfExists)
                        }
                        .controlSize(.small)
                    }
                    .width(min: 170, ideal: 180)
                }
                .contextMenu(forSelectionType: String.self) { keys in
                    if let summary = model.exports.first(where: { keys.contains($0.id) }), keys.count == 1 {
                        Button("Show Files") { model.showFiles(of: summary) }
                        Button("Import Reply…") { chooseReply(forExport: summary, model: model) }
                            .disabled(model.isRunning || !summary.pdfExists)
                        Button("Add to Book List") { model.addToList(summary) }
                            .disabled(!summary.pdfExists)
                        Divider()
                    }
                    Button("Delete…", role: .destructive) {
                        selection = keys
                        confirmDelete = true
                    }
                    .disabled(keys.isEmpty)
                }
            }
            Divider()
            HStack {
                Text("\(model.exports.count) export\(model.exports.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add to Book List") { selected.forEach(model.addToList) }
                    .disabled(selected.isEmpty || selected.contains { !$0.pdfExists })
                Button("Delete…", role: .destructive) { confirmDelete = true }
                    .disabled(selection.isEmpty)
            }
            .padding(Design.m)
        }
        .frame(minWidth: 760, minHeight: 420)
        .sheet(item: $exportRequest) { ExportSheet(request: $0) }
        .onAppear { model.refreshExports() }
        .confirmationDialog(deleteTitle, isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                model.deleteExports(selection)
                selection = []
            }
        } message: {
            Text("The lines already received are deleted too, and replies for these books can no longer be imported. "
                 + "The Markdown files given to the LLM stay where they are.")
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String,
                      @ViewBuilder button: @escaping () -> some View) -> some View {
        Card(padding: Design.m) {
            VStack(alignment: .leading, spacing: Design.s) {
                Label(title, systemImage: "\(number).circle.fill").font(.headline)
                Caption(text)
                Spacer(minLength: 0)
                button()
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var deleteTitle: String {
        selection.count == 1
            ? "Delete the export of “\(selected.first?.title ?? "")”?"
            : "Delete \(selection.count) exports?"
    }

    private func details(_ summary: AppModel.ExportSummary) -> String {
        var parts = [summary.scopeLabel, "to \(summary.target)", "\(summary.balloons) balloons"]
        if !summary.pdfExists { parts.append("PDF no longer found") }
        if summary.superseded { parts.append("older export") }
        return parts.joined(separator: " · ")
    }
}

private struct ReceivedLabel: View {
    let summary: AppModel.ExportSummary

    var body: some View {
        let coverage = summary.coverage
        if coverage.found == 0 {
            Label("Waiting for the reply", systemImage: "hourglass")
                .foregroundStyle(.secondary)
        } else if coverage.isComplete {
            Label("Complete", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            Label("\(coverage.found) of \(coverage.wanted)", systemImage: "circle.lefthalf.filled")
                .foregroundStyle(.orange)
        }
    }
}
