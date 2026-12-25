import AppKit
import SwiftUI

enum WindowID {
    static let logs = "logs"
    static let compare = "compare"
    static let exports = "exports"
    static let keep = "keep"
    static let saved = "saved"
}

@main
struct MangatranslatorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var log: ActivityLog
    @StateObject private var model: AppModel
    @StateObject private var compare = CompareModel()
    @StateObject private var updates: UpdateChecker

    init() {
        let log = ActivityLog()
        _log = StateObject(wrappedValue: log)
        _model = StateObject(wrappedValue: AppModel(log: log))
        // After AppModel, which registers the default settings.
        _updates = StateObject(wrappedValue: UpdateChecker())
    }

    var body: some Scene {
        WindowGroup("Mangatranslator") {
            MainView()
                .environmentObject(model)
                .environmentObject(log)
                .environmentObject(compare)
                .environmentObject(updates)
        }
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        .commands { AppCommands(model: model, updates: updates) }

        Window("Compare Models", id: WindowID.compare) {
            CompareView()
                .environmentObject(model)
                .environmentObject(compare)
                .tint(Design.accent)
        }
        .defaultSize(width: 1200, height: 800)

        Window("External LLM", id: WindowID.exports) {
            ExportsView()
                .environmentObject(model)
                .tint(Design.accent)
        }
        .defaultSize(width: 900, height: 560)

        Window("Words to Keep", id: WindowID.keep) {
            KeepListView()
                .environmentObject(model)
                .tint(Design.accent)
        }
        .defaultSize(width: 880, height: 560)

        Window("Saved Books", id: WindowID.saved) {
            SavedBooksView()
                .environmentObject(model)
                .tint(Design.accent)
        }
        .defaultSize(width: 820, height: 420)

        Window("Logs", id: WindowID.logs) {
            LogsView()
                .tint(Design.accent)
        }
        .defaultSize(width: 900, height: 600)

        Settings {
            SettingsView()
                .environmentObject(model)
                .tint(Design.accent)
        }
    }
}

struct AppCommands: Commands {
    @ObservedObject var model: AppModel
    @ObservedObject var updates: UpdateChecker
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { Task { await updates.checkNow() } }
                .disabled(updates.isChecking)
        }
        CommandGroup(after: .newItem) {
            Button("Add PDFs or Folders…") { MainView.choose(into: model) }
                .keyboardShortcut("o")
            Button("Import Reply of an External LLM…") { chooseReplies(model: model) }
                .keyboardShortcut("i")
                .disabled(model.isRunning)
        }
        CommandMenu("Translate") {
            Button("Translate Selected") { model.translate(model.selection) }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(model.isRunning || model.selection.isEmpty)
            Button("Translate All") { model.translate() }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(model.isRunning || model.jobs.isEmpty)
            Button("Stop") { model.stop() }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!model.isRunning)
            Divider()
            Button("External LLM") { openWindow(id: WindowID.exports) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Words to Keep") { openWindow(id: WindowID.keep) }
                .keyboardShortcut("k", modifiers: [.command, .option])
            Button("Saved Books") { openWindow(id: WindowID.saved) }
                .keyboardShortcut("o", modifiers: [.command, .option])
            Button("Compare Models") { openWindow(id: WindowID.compare) }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Button("Show Logs") { openWindow(id: WindowID.logs) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when started from `swift run` rather than from the .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Books not saved for corrections are kept only for the session.
        EditableStore.removeUnsaved()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
