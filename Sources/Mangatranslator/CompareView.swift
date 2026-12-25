import AppKit
import MangaCore
import SwiftUI

struct CompareView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var compare: CompareModel
    @AppStorage(SettingsKey.model) private var defaultModel = SettingsKey.defaultModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            controls
            Divider()
            if compare.original != nil || compare.resultA != nil {
                results
            } else {
                HStack(alignment: .top, spacing: 16) {
                    if let preview = compare.preview {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 420)
                            .shadow(radius: 2)
                    }
                    Text("Choose a page with dialogue and two models, then click Compare. The page is read "
                         + "once and translated by each model in turn; the first model is unloaded before "
                         + "the second runs, so both fit in memory.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 360, alignment: .leading)
                    Spacer()
                }
                Spacer()
            }
        }
        .padding(Design.l)
        .frame(minWidth: 900, minHeight: 600)
        .onAppear {
            if compare.modelA.isEmpty { compare.modelA = defaultModel }
            if compare.modelB.isEmpty {
                compare.modelB = app.installedModels.first { !OllamaClient.sameModel($0, defaultModel) } ?? ""
            }
            if compare.pdf == nil, let first = app.jobs.first { compare.choose(first.url) }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Menu {
                    ForEach(app.jobs) { job in
                        Button(job.title) { compare.choose(job.url) }
                    }
                    if !app.jobs.isEmpty { Divider() }
                    Button("Choose a PDF…") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.pdf]
                        if panel.runModal() == .OK, let url = panel.url { compare.choose(url) }
                    }
                } label: {
                    Text(compare.pdf?.deletingPathExtension().lastPathComponent ?? "Choose a book")
                }
                .frame(maxWidth: 320, alignment: .leading)
                .disabled(compare.isRunning)
                if compare.pageCount > 0 {
                    Stepper("Page \(compare.pageNumber) of \(compare.pageCount)",
                            value: $compare.pageNumber, in: 1...compare.pageCount)
                        .disabled(compare.isRunning)
                        .onChange(of: compare.pageNumber) { _, _ in
                            compare.clearResults()
                            compare.updatePreview()
                        }
                }
                Spacer()
            }
            HStack {
                modelPicker("Model A", selection: $compare.modelA)
                modelPicker("Model B", selection: $compare.modelB)
                Spacer()
                if compare.isRunning {
                    ProgressView().controlSize(.small)
                    Button("Stop") { compare.stop() }
                } else {
                    Button("Compare") { compare.run(app: app) }
                        .buttonStyle(.borderedProminent)
                        .tint(Design.accent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(compare.pdf == nil || compare.modelA.isEmpty || compare.modelB.isEmpty)
                }
            }
            .disabled(app.isRunning)
            if app.isRunning {
                Text("A translation is running. Compare when it has finished, so the models do not compete for memory.")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let status = compare.status {
                Text(status).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func modelPicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            ForEach(choices(including: selection.wrappedValue), id: \.self) { Text($0).tag($0) }
        }
        .frame(maxWidth: 320)
    }

    private func choices(including current: String) -> [String] {
        var names = app.installedModels
        if !current.isEmpty, !names.contains(where: { OllamaClient.sameModel($0, current) }) { names.append(current) }
        return names.sorted()
    }

    private var results: some View {
        VSplitView {
            HStack(alignment: .top, spacing: 12) {
                resultColumn(compare.resultA, fallbackTitle: compare.modelA)
                resultColumn(compare.resultB, fallbackTitle: compare.modelB)
            }
            .frame(minHeight: 300)
            Table(rows) {
                TableColumn("#") { row in Text("\(row.number)") }
                    .width(30)
                TableColumn("Original") { row in Text(row.source).textSelection(.enabled) }
                TableColumn(compare.resultA?.model ?? compare.modelA) { row in
                    Text(row.a).textSelection(.enabled)
                }
                TableColumn(compare.resultB?.model ?? compare.modelB) { row in
                    Text(row.b).textSelection(.enabled)
                }
            }
            .frame(minHeight: 160)
        }
    }

    private func resultColumn(_ result: CompareModel.Result?, fallbackTitle: String) -> some View {
        VStack(spacing: 6) {
            if let result {
                HStack {
                    Text(result.model).bold()
                    Text(String(format: "%.1f s", result.seconds)).foregroundStyle(.secondary)
                    if result.missing > 0 {
                        Text("\(result.missing) untranslated").foregroundStyle(.orange)
                    }
                    Spacer()
                    if OllamaClient.sameModel(result.model, defaultModel) {
                        Label("Default", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Use as Default") { defaultModel = result.model }
                    }
                }
                Image(decorative: result.image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .shadow(radius: 2)
            } else {
                Text(fallbackTitle).bold()
                Spacer()
                if compare.isRunning { ProgressView() } else { Text("No result").foregroundStyle(.secondary) }
                Spacer()
            }
        }
        .frame(maxWidth: .infinity)
    }

    private struct Row: Identifiable {
        let number: Int
        let source: String
        let a: String
        let b: String
        var id: Int { number }
    }

    private var rows: [Row] {
        compare.sources.enumerated().map { index, source in
            Row(number: index + 1, source: source,
                a: compare.resultA.map { index < $0.texts.count ? $0.texts[index] : "" } ?? "",
                b: compare.resultB.map { index < $0.texts.count ? $0.texts[index] : "" } ?? "")
        }
    }
}
