import AppKit
import SwiftUI

/// Lists the saved activity logs, newest first, and shows the selected one.
struct LogsView: View {
    @State private var files: [URL] = []
    @State private var selection: URL?
    @State private var content = ""

    var body: some View {
        NavigationSplitView {
            List(files, id: \.self, selection: $selection) { file in
                VStack(alignment: .leading) {
                    Text(file.deletingPathExtension().lastPathComponent).lineLimit(2)
                    if let date = modified(file) {
                        Text(date, format: .dateTime.day().month().year().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: 300)
            .overlay {
                if files.isEmpty {
                    Text("No logs yet. A log is saved for every book you translate.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
        } detail: {
            ScrollView {
                Text(content.isEmpty ? " " : content)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    reload()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(content, forType: .string)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .disabled(selection == nil)
                Button {
                    if let selection {
                        NSWorkspace.shared.activateFileViewerSelecting([selection])
                    } else {
                        try? FileManager.default.createDirectory(at: ActivityLog.directory,
                                                                 withIntermediateDirectories: true)
                        NSWorkspace.shared.open(ActivityLog.directory)
                    }
                } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
                Button {
                    if let selection {
                        try? FileManager.default.trashItem(at: selection, resultingItemURL: nil)
                        self.selection = nil
                        reload()
                    }
                } label: {
                    Label("Move to Trash", systemImage: "trash")
                }
                .disabled(selection == nil)
            }
        }
        .onAppear(perform: reload)
        .onChange(of: selection) { _, file in
            content = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        }
    }

    private func modified(_ file: URL) -> Date? {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private func reload() {
        let found = (try? FileManager.default.contentsOfDirectory(
            at: ActivityLog.directory, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles])) ?? []
        files = found
            .filter { $0.pathExtension == "log" }
            .sorted { (modified($0) ?? .distantPast) > (modified($1) ?? .distantPast) }
        if let selection, files.contains(selection) {
            content = (try? String(contentsOf: selection, encoding: .utf8)) ?? ""
        } else {
            selection = files.first
        }
    }
}
