import AppKit
import Foundation
import MangaCore

/// Starts and stops the local Ollama server. Assumes Ollama is installed,
/// either as /Applications/Ollama.app or as Homebrew's `ollama` command.
@MainActor
final class OllamaController {
    static let shared = OllamaController()

    enum StartResult: Equatable {
        case running
        case notInstalled
        case remote
        case timedOut
    }

    enum StopResult: Equatable {
        case stopped
        case notRunning
        /// Run by launchd services that restart it (labels given).
        case managedByLaunchd([String])
        case stillRunning
    }

    private static let appURL = URL(fileURLWithPath: "/Applications/Ollama.app")
    private static let commandPaths = ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]

    private var serveProcess: Process?

    static func isLocal(_ url: URL) -> Bool {
        ["localhost", "127.0.0.1", "::1"].contains(url.host?.lowercased() ?? "")
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: appURL.path)
            || commandPaths.contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Starts Ollama if it is not answering, then waits up to 15 seconds.
    func start(_ client: OllamaClient) async -> StartResult {
        if (try? await client.version()) != nil { return .running }
        guard Self.isLocal(client.baseURL) else { return .remote }
        guard launch() else { return .notInstalled }
        for _ in 0..<30 where !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if (try? await client.version()) != nil { return .running }
        }
        return .timedOut
    }

    /// Unloads the models, then quits Ollama.app or ends the `ollama serve`
    /// the app started. A server run by another program (for example a
    /// launchd service that restarts it) is left alone and reported.
    func stop(_ client: OllamaClient) async -> StopResult {
        guard (try? await client.version()) != nil else { return .notRunning }
        for model in (try? await client.runningModels()) ?? [] {
            try? await client.unload(model: model.name)
        }
        guard Self.isLocal(client.baseURL) else { return .stillRunning }

        for app in NSWorkspace.shared.runningApplications
        where app.bundleURL?.lastPathComponent == "Ollama.app" || app.localizedName == "Ollama" {
            app.terminate()
        }
        if let process = serveProcess, process.isRunning { process.terminate() }
        serveProcess = nil

        if await waitUntilStopped(client, seconds: 5) { return .stopped }
        let services = OllamaClient.launchdServices(fromLaunchctlList: Self.run("/bin/launchctl", ["list"]))
        return services.isEmpty ? .stillRunning : .managedByLaunchd(services)
    }

    /// Output of a short command, or "" if it cannot run.
    static func run(_ path: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private func waitUntilStopped(_ client: OllamaClient, seconds: Int) async -> Bool {
        for _ in 0..<(seconds * 2) {
            if (try? await client.version()) == nil { return true }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return (try? await client.version()) == nil
    }

    private func launch() -> Bool {
        if FileManager.default.fileExists(atPath: Self.appURL.path) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.openApplication(at: Self.appURL, configuration: configuration) { _, _ in }
            return true
        }
        for path in Self.commandPaths where FileManager.default.isExecutableFile(atPath: path) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ["serve"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            if (try? process.run()) != nil {
                serveProcess = process
                return true
            }
        }
        return false
    }
}

/// The activity log: recent entries on screen, plus one file per book run.
@MainActor
final class ActivityLog: ObservableObject {
    @Published private(set) var entries: [LogEntry] = []
    private var handle: FileHandle?
    private(set) var currentFile: URL?

    static var directory: URL {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        return library.appendingPathComponent("Logs/Mangatranslator", isDirectory: true)
    }

    func beginFile(title: String) {
        endFile()
        let folder = Self.directory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(LogFiles.fileName(title: title, date: Date()))
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)
        currentFile = url
    }

    func endFile() {
        try? handle?.close()
        handle = nil
        currentFile = nil
    }

    func add(_ level: LogEntry.Level, _ message: String) {
        let entry = LogEntry(level: level, message: message)
        entries.append(entry)
        if entries.count > 1000 { entries.removeFirst(entries.count - 1000) }
        if let handle {
            try? handle.write(contentsOf: Data((entry.line() + "\n").utf8))
        }
    }

    func clearScreen() {
        entries.removeAll()
    }
}
