import AppKit
import MangaCore
import SwiftUI
import UniformTypeIdentifiers

@main
struct MangaTraduciApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("MangaTraduci") {
            ContentView()
                .environmentObject(model)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Aggiungi PDF o cartelle…") { ContentView.choose(into: model) }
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
                    Button("Aggiungi…") { Self.choose(into: model) }
                    Button("Togli completati") { model.clearFinished() }
                        .disabled(model.isRunning)
                    Button("Riprova errori") { model.retryFailed() }
                        .disabled(model.isRunning)
                    Spacer()
                    if model.isRunning {
                        Button("Ferma") { model.stop() }
                    } else {
                        Button("Traduci") { model.start() }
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
        panel.message = "Scegli i PDF da tradurre o le cartelle che li contengono"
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
                    .help("Controlla di nuovo Ollama, avviandolo se serve")
                }
                HStack {
                    Picker("Modello", selection: $modelName) {
                        ForEach(choices, id: \.self) { Text($0).tag($0) }
                    }
                    .disabled(model.isRunning)
                    if case .ready = model.ollamaState, !model.isInstalled(modelName) {
                        if model.isPulling {
                            ProgressView().controlSize(.small)
                            Text("Download…").foregroundStyle(.secondary)
                        } else {
                            Button("Scarica") { Task { await model.pull(modelName) } }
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
        case let .ready(version): return "In funzione (versione \(version))"
        case .checking: return "Controllo in corso…"
        case .unavailable: return "Non raggiungibile"
        case .unknown: return "Stato sconosciuto"
        }
    }
}

struct OutputFolderRow: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.outputFolder) private var outputFolder = ""

    var body: some View {
        HStack {
            Text("Destinazione:")
            Text(outputFolder.isEmpty ? "stessa cartella del PDF" : outputFolder)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
                .help(outputFolder)
            Spacer()
            Button("Scegli…") {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false
                panel.canChooseDirectories = true
                panel.canCreateDirectories = true
                panel.message = "Cartella in cui salvare i CBZ tradotti (per esempio la libreria di Komga)"
                if panel.runModal() == .OK, let url = panel.url { outputFolder = url.path }
            }
            if !outputFolder.isEmpty {
                Button("Ripristina") { outputFolder = "" }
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
                    Text("Trascina qui i PDF o le cartelle dei manga")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.jobs) { job in
                        JobRow(job: job)
                            .contextMenu {
                                Button("Mostra nel Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([job.url])
                                }
                                Button("Togli dalla lista") { model.remove(job.id) }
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
        case .waiting: return "In attesa"
        case let .running(page, total): return total > 0 ? "Pagina \(page) di \(total)" : "Avvio…"
        case .done: return "Fatto"
        case .skipped: return "Già tradotto"
        case .cancelled: return "Fermato"
        case .failed: return "Errore"
        }
    }
}

struct PreviewPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if let original = model.previewOriginal, let translated = model.previewTranslated {
                HStack(spacing: 12) {
                    page(original, title: "Originale")
                    page(translated, title: "Tradotta")
                }
                .padding()
            } else {
                Text("Qui compare l'ultima pagina tradotta, accanto all'originale.")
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
            Section("Traduzione") {
                TextField("Indirizzo di Ollama", text: $ollamaURL)
                TextField("Modello", text: $modelName)
                Toggle("Passa al modello le battute della pagina precedente", isOn: $useContext)
            }
            Section("Lettering") {
                Picker("Carattere", selection: $fontName) {
                    ForEach(fonts, id: \.self) { name in
                        Text(NSFont(name: name, size: 13)?.displayName ?? name)
                            .font(.custom(name, size: 13))
                            .tag(name)
                    }
                }
                Toggle("Testo tutto in maiuscolo", isOn: $uppercase)
            }
            Section("File") {
                Picker("Risoluzione pagine (lato lungo)", selection: $longSide) {
                    ForEach([1600, 2000, 2400, 3000, 3600], id: \.self) { Text("\($0) px").tag($0) }
                }
                Slider(value: $jpegQuality, in: 0.6...1, step: 0.05) {
                    Text("Qualità JPEG \(Int((jpegQuality * 100).rounded()))%")
                }
                Toggle("Lettura da destra a sinistra (scritto nel ComicInfo per Komga)", isOn: $rightToLeft)
                Toggle("Sovrascrivi i CBZ già tradotti", isOn: $overwrite)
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
