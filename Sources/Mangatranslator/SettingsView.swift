import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.ollamaURL) private var ollamaURL = "http://127.0.0.1:11434"
    @AppStorage(SettingsKey.autoStartOllama) private var autoStartOllama = false
    @AppStorage(SettingsKey.model) private var modelName = SettingsKey.defaultModel
    @AppStorage(SettingsKey.fontName) private var fontName = "AvenirNextCondensed-DemiBold"
    @AppStorage(SettingsKey.uppercase) private var uppercase = true
    @AppStorage(SettingsKey.longSide) private var longSide = 2400
    @AppStorage(SettingsKey.jpegQuality) private var jpegQuality = 0.9
    @AppStorage(SettingsKey.useContext) private var useContext = true
    @AppStorage(SettingsKey.rightToLeft) private var rightToLeft = true
    @AppStorage(SettingsKey.overwrite) private var overwrite = false
    @AppStorage(SettingsKey.samplesFolder) private var samplesFolder = ""
    @AppStorage(SettingsKey.keepSounds) private var keepSounds = true
    @AppStorage(SettingsKey.outputFormat) private var outputFormat = "cbz"
    @AppStorage(SettingsKey.checkForUpdates) private var checkForUpdates = true
    @AppStorage(SettingsKey.recoverWithLocalModel) private var recoverWithLocalModel = true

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
            Section("Ollama") {
                TextField("Address", text: $ollamaURL)
                Toggle("Start Ollama automatically (when the app opens and when a translation needs it)",
                       isOn: $autoStartOllama)
                    .help("When off, Ollama starts only when you click Start Ollama.")
                TextField("Model", text: $modelName)
                Toggle("Give the model the previous page's lines as context", isOn: $useContext)
                Toggle("Leave sounds as they are (grunts, sighs, laughs such as “AUHH…”, “HMM”, “HA HA”)",
                       isOn: $keepSounds)
                Toggle("When importing an external translation, translate the balloons it skipped with this model",
                       isOn: $recoverWithLocalModel)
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
                Picker("Format", selection: $outputFormat) {
                    ForEach(OutputFormat.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Page size (long side)", selection: $longSide) {
                    ForEach([1600, 2000, 2400, 3000, 3600], id: \.self) { Text("\($0) px").tag($0) }
                }
                Slider(value: $jpegQuality, in: 0.6...1, step: 0.05) {
                    Text("JPEG quality \(Int((jpegQuality * 100).rounded()))%")
                }
                Toggle("Right-to-left reading (written to ComicInfo for Komga)", isOn: $rightToLeft)
                Toggle("Overwrite existing translated books", isOn: $overwrite)
                HStack {
                    Text("Samples folder")
                    Spacer()
                    Text(samplesFolder.isEmpty ? PipelineSettings.defaultSamplesFolder.path : samplesFolder)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        panel.message = "Folder for samples and page ranges (keep it outside the Komga library)"
                        if panel.runModal() == .OK, let url = panel.url { samplesFolder = url.path }
                    }
                    if !samplesFolder.isEmpty {
                        Button("Reset") { samplesFolder = "" }
                    }
                }
            }
            Section("Updates") {
                Toggle("Check for new versions once a day", isOn: $checkForUpdates)
                    .help("Asks GitHub for the latest version number. Nothing about your books is sent, "
                          + "and nothing is installed by itself.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .padding()
        .disabled(model.isRunning)
    }

    private var fonts: [String] {
        var names = Self.suggestedFonts.filter { NSFont(name: $0, size: 12) != nil }
        if !names.contains(fontName) { names.append(fontName) }
        return names
    }
}
