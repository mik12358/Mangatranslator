import AppKit
import MangaCore
import SwiftUI

/// The books, and below them the tools, always in sight.
struct BookSidebar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Binding var scopeRequest: ScopeEditor.Request?
    @Binding var exportRequest: ExportSheet.Request?

    var body: some View {
        VStack(spacing: 0) {
            if model.jobs.isEmpty {
                VStack(spacing: Design.s) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 28, weight: .light))
                        .accessibilityHidden(true)
                    Text("No books yet")
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SectionTitle(text: model.jobs.count == 1 ? "1 Book" : "\(model.jobs.count) Books")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Design.l)
                    .padding(.top, Design.s)
                list
            }
            footer
            Divider()
            tools
        }
    }

    private var list: some View {
        List(selection: $model.selection) {
            ForEach(model.jobs) { job in
                BookRow(job: job).tag(job.id)
            }
        }
        .listStyle(.sidebar)
        .contextMenu(forSelectionType: AppModel.Job.ID.self) { ids in
            menu(ids)
        } primaryAction: { ids in
            model.translate(ids)
        }
        .onDeleteCommand { if !model.isRunning { model.remove(model.selection) } }
    }

    private var footer: some View {
        HStack(spacing: Design.m) {
            Button { MainView.choose(into: model) } label: { Image(systemName: "plus") }
                .help("Add PDFs, or folders that contain them")
                .accessibilityLabel("Add Books")
            Menu {
                Button("Remove Selected Books") { model.remove(model.selection) }
                    .disabled(model.selection.isEmpty)
                Button("Remove Finished Books") { model.clearFinished() }
                    .disabled(!model.jobs.contains { $0.status.isFinished })
            } label: {
                Image(systemName: "trash")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(model.isRunning || model.jobs.isEmpty)
            .help("Take books off the list; the files are not touched")
            .accessibilityLabel("Remove Books")
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, Design.l)
        .padding(.vertical, Design.s)
    }

    // MARK: - Tools

    private var tools: some View {
        VStack(alignment: .leading, spacing: Design.xxs) {
            SectionTitle(text: "Tools")
                .padding(.horizontal, Design.s)
                .padding(.bottom, Design.xs)
            ToolRow(title: "External LLM", symbol: "arrow.left.arrow.right.square", count: repliesDue,
                    help: "Have another AI translate: export the text, then import its reply") {
                openWindow(id: WindowID.exports)
            }
            ToolRow(title: "Words to Keep", symbol: "quote.bubble",
                    help: "Names, honorifics and sounds that are never translated") {
                openWindow(id: WindowID.keep)
            }
            ToolRow(title: "Saved Books", symbol: "bookmark", count: model.savedBooks.count,
                    help: "Translated books kept to correct them later") {
                openWindow(id: WindowID.saved)
            }
            ToolRow(title: "Compare Models", symbol: "rectangle.split.2x1",
                    help: "Translate the same page with two models") {
                openWindow(id: WindowID.compare)
            }
        }
        .padding(Design.s)
    }

    /// Books still waiting for (part of) their reply.
    private var repliesDue: Int {
        model.exports.filter { !$0.superseded && !$0.coverage.isComplete }.count
    }

    // MARK: - Menu of a book

    @ViewBuilder
    private func menu(_ ids: Set<AppModel.Job.ID>) -> some View {
        if !ids.isEmpty {
            Button("Translate") { model.translate(ids) }
                .disabled(model.isRunning)
            Menu("Pages") {
                ScopeMenu(model: model, ids: ids, scopeRequest: $scopeRequest)
            }
            .disabled(model.jobs.contains { ids.contains($0.id) && ($0.status == .running || $0.status == .queued) })
            Divider()
            Button("Export for External LLM…") { exportRequest = .init(ids: ids) }
                .disabled(model.isRunning)
            if ids.count == 1, let job = model.jobs.first(where: { ids.contains($0.id) }) {
                Button("Import Reply…") { chooseReply(for: job, model: model) }
                    .disabled(model.isRunning || !job.hasExport)
                if job.received != nil {
                    Button("Apply Received Translation") { model.applyReceived(job.id) }
                        .disabled(model.isRunning)
                    Button("Clear Imported Lines") { model.clearReceived(ids) }
                        .disabled(model.isRunning)
                }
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

/// The choices of pages, shared by the options and the menu of a book.
struct ScopeMenu: View {
    @ObservedObject var model: AppModel
    let ids: Set<AppModel.Job.ID>
    @Binding var scopeRequest: ScopeEditor.Request?

    var body: some View {
        Button("All Pages") { model.setScope(.all, for: ids) }
        Button("Page Range…") { scopeRequest = .init(ids: ids, kind: .range) }
        Divider()
        ForEach([5, 10, 25], id: \.self) { percent in
            Button("Sample \(percent)%") { model.setScope(.sample(percent: percent), for: ids) }
        }
        Button("Custom Sample…") { scopeRequest = .init(ids: ids, kind: .sample) }
    }
}

private struct ToolRow: View {
    let title: String
    let symbol: String
    var count = 0
    let help: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Design.s) {
                Image(systemName: symbol)
                    .foregroundStyle(Design.link)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 0)
                if count > 0 {
                    Text("\(count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, Design.s)
            .padding(.vertical, 5)
            .background(hovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: Design.corner))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
    }
}

struct BookRow: View {
    @EnvironmentObject private var model: AppModel
    let job: AppModel.Job

    var body: some View {
        HStack(spacing: Design.s) {
            CoverThumbnail(url: job.url)
            VStack(alignment: .leading, spacing: 3) {
                Text(job.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: Design.xs) {
                    if let mark {
                        Image(systemName: mark.symbol).foregroundStyle(mark.color).font(.caption)
                    }
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .lineLimit(1)
                }
                if job.status == .running, let progress = model.progress {
                    ProgressView(value: Double(min(progress.bookPagesDone, progress.pages)),
                                 total: Double(max(1, progress.pages)))
                        .controlSize(.small)
                        .tint(Design.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Design.xxs)
        .help(help)
        .accessibilityElement(children: .combine)
    }

    private var mark: (symbol: String, color: Color)? {
        switch job.status {
        case .done, .skipped: return ("checkmark.circle.fill", .green)
        case .failed: return ("exclamationmark.triangle.fill", .red)
        case .cancelled: return ("pause.circle.fill", .orange)
        case .exported: return ("hourglass", .orange)
        case .idle, .queued, .running: return nil
        }
    }

    private var pages: String {
        let count = "\(job.plannedPages) page\(job.plannedPages == 1 ? "" : "s")"
        return job.scope.isPartial ? "\(count) · \(job.scope.label)" : count
    }

    private var status: String {
        switch job.status {
        case .idle:
            return job.resumablePages > 0 ? "\(job.resumablePages) of \(job.plannedPages) pages done" : pages
        case .queued: return "Waiting"
        case .running:
            guard let progress = model.progress, progress.pages > 0 else { return "Starting…" }
            return "\(progress.bookPagesDone) of \(progress.pages) pages"
        case .done: return job.scope.isPartial ? "Sample saved" : "Translated"
        case .skipped: return "Already translated"
        case .exported:
            if let received = job.received, received.found > 0 { return "\(received.found) of \(received.wanted) received" }
            return "Waiting for the reply"
        case .cancelled:
            return job.resumablePages > 0 ? "Stopped at \(job.resumablePages) of \(job.plannedPages)" : "Stopped"
        case .failed: return "Failed"
        }
    }

    private var help: String {
        if case let .failed(reason) = job.status { return reason }
        if job.resumablePages > 0 { return "Translating again continues from the pages already done." }
        return job.url.path
    }
}
