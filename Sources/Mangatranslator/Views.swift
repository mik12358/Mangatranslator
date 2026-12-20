import AppKit
import MangaCore
import SwiftUI
import UniformTypeIdentifiers

@main
struct MangatranslatorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Mangatranslator") {
            ContentView()
                .environmentObject(model)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Add PDFs or Folders…") { ContentView.choose(into: model) }
                    .keyboardShortcut("o")
            }
        }
        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when started from `swift run` rather than from the .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isTargeted = false

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                OllamaBar()
                OutputFolderRow()
                JobList(isTargeted: isTargeted)
                if let message = model.message {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                HStack {
                    Button("Add…") { Self.choose(into: model) }
                    Button("Clear Finished") { model.clearFinished() }
                        .disabled(model.isRunning)
                    Button("Retry Failed") { model.retryFailed() }
                        .disabled(model.isRunning)
                    Spacer()
                    if model.isRunning {
                        Button("Stop") { model.stop() }
                    } else {
                        Button("Translate") { model.start() }
                            .keyboardShortcut(.defaultAction)
                            .disabled(!model.jobs.contains { $0.status == .waiting })
                    }
                }
            }
            .padding()
            .frame(minWidth: 400, idealWidth: 440)

            PreviewPane()
                .frame(minWidth: 420)
        }
        .frame(minWidth: 900, minHeight: 580)
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: { isTargeted = $0 }
        .task { await model.refreshOllama(launchIfNeeded: true) }
    }

    @MainActor
    static func choose(into model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .folder]
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose the PDFs to translate, or folders that contain them"
        if panel.runModal() == .OK { model.add(panel.urls) }
    }
}

struct OllamaBar: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.model) private var modelName = "qwen3:8b"

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Circle()
                        .fill(color)
                        .frame(width: 10, height: 10)
                    Text(statusText)
                    Spacer()
                    Button {
                        Task { await model.refreshOllama(launchIfNeeded: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Check Ollama again, starting it if needed")
                }
                HStack {
                    Picker("Model", selection: $modelName) {
                        ForEach(choices, id: \.self) { Text($0).tag($0) }
                    }
                    .disabled(model.isRunning)
                    if case .ready = model.ollamaState, !model.isInstalled(modelName) {
                        if model.isPulling {
                            ProgressView().controlSize(.small)
                            Text("Downloading…").foregroundStyle(.secondary)
                        } else {
                            Button("Download") { Task { await model.pull(modelName) } }
                        }
                    }
                }
            }
            .padding(4)
        } label: {
            Text("Ollama")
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
        case .checking: return .yellow
        case .unavailable: return .red
        case .unknown: return .gray
        }
    }

    private var statusText: String {
        switch model.ollamaState {
        case let .ready(version): return "Running (version \(version))"
        case .checking: return "Checking…"
        case .unavailable: return "Not reachable"
        case .unknown: return "Unknown"
        }
    }
}

struct OutputFolderRow: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.outputFolder) private var outputFolder = ""

    var body: some View {
        HStack {
            Text("Destination:")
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
                panel.message = "Folder for the translated CBZ files (for example your Komga library)"
                if panel.runModal() == .OK, let url = panel.url { outputFolder = url.path }
            }
            if !outputFolder.isEmpty {
                Button("Reset") { outputFolder = "" }
            }
        }
        .disabled(model.isRunning)
    }
}

struct JobList: View {
    @EnvironmentObject private var model: AppModel
    let isTargeted: Bool

    var body: some View {
        Group {
            if model.jobs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.doc")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Drop manga PDFs or folders here")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.jobs) { job in
                        JobRow(job: job)
                            .contextMenu {
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([job.url])
                                }
                                Button("Remove from List") { model.remove(job.id) }
                            }
                    }
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isTargeted ? Color.accentColor : Color.secondary.opacity(0.3),
                        lineWidth: isTargeted ? 2 : 1)
        )
    }
}

struct JobRow: View {
    let job: AppModel.Job

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(job.url.deletingPathExtension().lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if case let .running(page, total) = job.status, total > 0 {
                ProgressView(value: Double(page), total: Double(total))
            }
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
        case .waiting: return "clock"
        case .running: return "gearshape.2"
        case .done: return "checkmark.circle.fill"
        case .skipped: return "arrow.uturn.right.circle"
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

    private var detail: String {
        switch job.status {
        case .waiting: return "Waiting"
        case let .running(page, total): return total > 0 ? "Page \(page) of \(total)" : "Starting…"
        case .done: return "Done"
        case .skipped: return "Already translated"
        case .cancelled: return "Stopped"
        case .failed: return "Failed"
        }
    }
}

struct PreviewPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if let original = model.previewOriginal, let translated = model.previewTranslated {
                HStack(spacing: 12) {
                    page(original, title: "Original")
                    page(translated, title: "Translated")
                }
                .padding()
            } else {
                Text("The last translated page appears here, next to the original.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func page(_ image: CGImage, title: String) -> some View {
        VStack {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .shadow(radius: 2)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.ollamaURL) private var ollamaURL = "http://localhost:11434"
    @AppStorage(SettingsKey.model) private var modelName = "qwen3:8b"
    @AppStorage(SettingsKey.fontName) private var fontName = "AvenirNextCondensed-DemiBold"
    @AppStorage(SettingsKey.uppercase) private var uppercase = true
    @AppStorage(SettingsKey.longSide) private var longSide = 2400
    @AppStorage(SettingsKey.jpegQuality) private var jpegQuality = 0.9
    @AppStorage(SettingsKey.useContext) private var useContext = true
    @AppStorage(SettingsKey.rightToLeft) private var rightToLeft = true
    @AppStorage(SettingsKey.overwrite) private var overwrite = false

    private static let suggestedFonts = [
        "AvenirNextCondensed-DemiBold",
        "AvenirNextCondensed-Medium",
        "AvenirNextCondensed-Bold",
        "HelveticaNeue-CondensedBold",
        "HelveticaNeue-Medium",
        "Futura-Medium",
        "GillSans-SemiBold",
        "ChalkboardSE-Regular",
        "MarkerFelt-Thin"
    ]

    var body: some View {
        Form {
            Section("Translation") {
                TextField("Ollama address", text: $ollamaURL)
                TextField("Model", text: $modelName)
                Toggle("Give the model the previous page's lines as context", isOn: $useContext)
            }
            Section("Lettering") {
                Picker("Font", selection: $fontName) {
                    ForEach(fonts, id: \.self) { name in
                        Text(NSFont(name: name, size: 13)?.displayName ?? name)
                            .font(.custom(name, size: 13))
                            .tag(name)
                    }
                }
                Toggle("All caps", isOn: $uppercase)
            }
            Section("Output") {
                Picker("Page size (long side)", selection: $longSide) {
                    ForEach([1600, 2000, 2400, 3000, 3600], id: \.self) { Text("\($0) px").tag($0) }
                }
                Slider(value: $jpegQuality, in: 0.6...1, step: 0.05) {
                    Text("JPEG quality \(Int((jpegQuality * 100).rounded()))%")
                }
                Toggle("Right-to-left reading (written to ComicInfo for Komga)", isOn: $rightToLeft)
                Toggle("Overwrite existing translated CBZ files", isOn: $overwrite)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .padding()
        .disabled(model.isRunning)
    }

    private var fonts: [String] {
        var names = Self.suggestedFonts.filter { NSFont(name: $0, size: 12) != nil }
        if !names.contains(fontName) { names.append(fontName) }
        return names
    }
}
