import MangaCore
import SwiftUI

/// The books exported for an external LLM on this Mac, with what has been
/// received so far, so that a reply can be imported days later.
struct ExportsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection = Set<String>()
    @State private var confirmDelete = false

    private var selected: [AppModel.ExportSummary] {
        model.exports.filter { selection.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.exports.isEmpty {
                ContentUnavailableView("No Exports",
                                       systemImage: "doc.text",
                                       description: Text("Books exported for an external LLM appear here, "
                                                         + "until you delete them."))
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
                        Button("Add to List") { model.addToList(summary) }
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
                Button("Import Replies…") { chooseReplies(model: model) }
                    .disabled(model.isRunning || model.exports.isEmpty)
                Button("Add to List") { selected.forEach(model.addToList) }
                    .disabled(selected.isEmpty || selected.contains { !$0.pdfExists })
                Button("Delete…", role: .destructive) { confirmDelete = true }
                    .disabled(selection.isEmpty)
            }
            .padding(10)
        }
        .frame(minWidth: 700, minHeight: 300)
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
