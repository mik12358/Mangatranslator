import MangaCore
import SwiftUI

/// The global list of words and sounds not to translate.
struct KeepListView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection = Set<String>()
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var newTerm = ""
    @State private var newKind = KeepTerm.Kind.name

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case kept = "Kept"
        case translated = "Translated"
        var id: String { rawValue }
    }

    private var rows: [KeepTerm] {
        let query = KeepList.normalize(search)
        return model.keepList.terms.filter { term in
            switch filter {
            case .all: break
            case .kept: if !term.keep { return false }
            case .translated: if term.keep { return false }
            }
            return query.isEmpty || term.id.contains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
                Spacer()
                TextField("Search", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }
            .padding(Design.m)

            Table(rows, selection: $selection) {
                TableColumn("Keep") { term in
                    Toggle("Keep", isOn: Binding(get: { term.keep },
                                                 set: { model.keepList.setKeep($0, for: term.id) }))
                        .labelsHidden()
                        .help("On: left exactly as it is. Off: translated.")
                }
                .width(40)
                TableColumn("Word or Sound") { term in
                    Text(term.term).fontWeight(.medium)
                }
                .width(min: 120, ideal: 160)
                TableColumn("Kind") { term in
                    Picker("Kind", selection: Binding(get: { term.kind },
                                                      set: { model.keepList.setKind($0, for: term.id) })) {
                        ForEach(KeepTerm.Kind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                }
                .width(110)
                TableColumn("Found") { term in
                    Text(term.count > 0 ? "\(term.count)" : "–").monospacedDigit()
                }
                .width(50)
                TableColumn("Example") { term in
                    Text(term.example ?? "")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(term.example ?? "")
                }
                TableColumn("Chosen by") { term in
                    Text(origin(term.origin)).foregroundStyle(.secondary)
                }
                .width(80)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                Button("Keep") { ids.forEach { model.keepList.setKeep(true, for: $0) } }
                Button("Translate") { ids.forEach { model.keepList.setKeep(false, for: $0) } }
                Divider()
                Button("Delete", role: .destructive) {
                    model.keepList.remove(ids)
                    selection.subtract(ids)
                }
            }

            Divider()
            HStack {
                TextField("Add a word or sound", text: $newTerm)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .onSubmit(add)
                Picker("Kind", selection: $newKind) {
                    ForEach(KeepTerm.Kind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .frame(width: 110)
                Button("Add", action: add)
                    .disabled(KeepList.normalize(newTerm).isEmpty)
                Spacer()
                Button("Delete", role: .destructive) {
                    model.keepList.remove(selection)
                    selection = []
                }
                .disabled(selection.isEmpty)
            }
            .padding(.horizontal, Design.m)
            .padding(.top, Design.m)
            HStack(alignment: .firstTextBaseline) {
                Text("A balloon made only of a listed word follows its switch. Kept names and honorifics are "
                     + "also left as they are inside sentences. The list is used for every book.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if model.isRunning { ProgressView().controlSize(.small) }
                Button("Find in Selected Books") { model.findKeepWords(in: model.selection) }
                    .disabled(model.isRunning || model.selection.isEmpty)
                    .help("Read the selected books and suggest sounds, names and honorifics; "
                          + "the local model makes the first selection when Ollama is running.")
                Button("Find in All Books") { model.findKeepWords(in: Set(model.jobs.map(\.id))) }
                    .disabled(model.isRunning || model.jobs.isEmpty)
            }
            .padding(Design.m)
        }
        .frame(minWidth: 760, minHeight: 360)
    }

    private func add() {
        guard model.keepList.add(newTerm, kind: newKind) else { return }
        newTerm = ""
    }

    private func origin(_ origin: KeepTerm.Origin) -> String {
        switch origin {
        case .user: return "You"
        case .model: return "Model"
        case .rule: return "Rule"
        }
    }
}

/// Books saved for corrections in later sessions.
struct SavedBooksView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection = Set<String>()
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.savedBooks.isEmpty {
                ContentUnavailableView("No Saved Books", systemImage: "bookmark",
                                       description: Text("After a book has been translated, click “Save for Later” "
                                                         + "above its pages to correct it in a later session."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(model.savedBooks, selection: $selection) {
                    TableColumn("Book") { book in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(book.title).lineLimit(1)
                            Text("\(book.scopeLabel) · \(book.label) · \(book.pages.count) pages")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    TableColumn("Translated") { book in
                        Text(book.finished.formatted(date: .abbreviated, time: .shortened))
                    }
                    .width(min: 120, ideal: 140)
                    TableColumn("Last Correction") { book in
                        Text(book.edited.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "–")
                    }
                    .width(min: 120, ideal: 140)
                    TableColumn("") { book in
                        Button("Open") { model.openSaved(book.id) }
                            .controlSize(.small)
                    }
                    .width(70)
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    if let id = ids.first, ids.count == 1 {
                        Button("Open") { model.openSaved(id) }
                        Divider()
                    }
                    Button("Delete…", role: .destructive) {
                        selection = ids
                        confirmDelete = true
                    }
                } primaryAction: { ids in
                    if let id = ids.first { model.openSaved(id) }
                }
            }
            Divider()
            HStack {
                Text("Opened books appear in the preview of the main window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Delete…", role: .destructive) { confirmDelete = true }
                    .disabled(selection.isEmpty)
            }
            .padding(Design.m)
        }
        .frame(minWidth: 640, minHeight: 260)
        .onAppear { model.refreshSavedBooks() }
        .confirmationDialog("Delete the kept pages of \(selection.count) book\(selection.count == 1 ? "" : "s")?",
                            isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                model.deleteSaved(selection)
                selection = []
            }
        } message: {
            Text("They can no longer be corrected. The translated CBZ and PDF files, and the corrections already "
                 + "made, stay.")
        }
    }
}
