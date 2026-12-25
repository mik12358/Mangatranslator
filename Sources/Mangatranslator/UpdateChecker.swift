import AppKit
import Foundation
import MangaCore
import SwiftUI

/// Looks for a newer release on GitHub, once a day or when asked.
@MainActor
final class UpdateChecker: ObservableObject {
    /// A newer version to show in the main window.
    @Published private(set) var available: AppVersion?
    @Published private(set) var isChecking = false

    /// The version of this build; nil for a development build.
    let current: AppVersion?

    private let defaults = UserDefaults.standard

    init() {
        let text = Bundle.main.object(forInfoDictionaryKey: "MangatranslatorVersion") as? String
        current = text.flatMap(AppVersion.init).flatMap { $0.numbers == [0, 0, 0] ? nil : $0 }
        // Show again what the last check found, without asking GitHub.
        if defaults.bool(forKey: SettingsKey.checkForUpdates),
           let latest = version(SettingsKey.latestVersion) {
            offer(latest)
        }
    }

    /// The automatic check: silent, at most once a day, never in development builds.
    func checkIfDue() async {
        guard defaults.bool(forKey: SettingsKey.checkForUpdates), current != nil, !isChecking,
              UpdateCheck.isDue(last: defaults.object(forKey: SettingsKey.lastUpdateCheck) as? Date) else { return }
        if let latest = try? await fetchLatest() { offer(latest) }
    }

    /// Check for Updates… in the menu: always says how it went.
    func checkNow() async {
        guard !isChecking else { return }
        let alert = NSAlert()
        do {
            let latest = try await fetchLatest()
            guard let current else {
                alert.messageText = "The latest release is \(latest)"
                alert.informativeText = "This is a development build, so it has no version to compare."
                alert.addButton(withTitle: "OK")
                alert.addButton(withTitle: "Show Release")
                if alert.runModal() == .alertSecondButtonReturn { open(latest) }
                return
            }
            guard latest > current else {
                available = nil
                alert.messageText = "Mangatranslator is up to date"
                alert.informativeText = "You have version \(current)."
                alert.runModal()
                return
            }
            available = latest
            alert.messageText = "Mangatranslator \(latest) is available"
            alert.informativeText = "You have version \(current). The download page opens in your browser; "
                + "quit the app before replacing it."
            alert.addButton(withTitle: "Download…")
            alert.addButton(withTitle: "Later")
            if alert.runModal() == .alertFirstButtonReturn { open(latest) }
        } catch {
            alert.alertStyle = .warning
            alert.messageText = "Could not check for updates"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    func open(_ version: AppVersion) {
        NSWorkspace.shared.open(UpdateCheck.releasePage(for: version))
    }

    /// Hides this version until a newer one comes out.
    func skip(_ version: AppVersion) {
        defaults.set(version.description, forKey: SettingsKey.skippedVersion)
        available = nil
    }

    /// Hides the notice until the app is opened again or the next daily check.
    func dismiss() { available = nil }

    private func offer(_ latest: AppVersion) {
        guard let current else { return }
        available = UpdateCheck.shouldOffer(latest, current: current, skipped: version(SettingsKey.skippedVersion))
            ? latest : nil
    }

    private func version(_ key: String) -> AppVersion? {
        defaults.string(forKey: key).flatMap(AppVersion.init)
    }

    private func fetchLatest() async throws -> AppVersion {
        isChecking = true
        defer { isChecking = false }
        var request = URLRequest(url: UpdateCheck.latestReleaseURL, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Mangatranslator", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let latest = UpdateCheck.latestVersion(from: data) else { throw UpdateError.unexpectedReply }
        defaults.set(Date(), forKey: SettingsKey.lastUpdateCheck)
        defaults.set(latest.description, forKey: SettingsKey.latestVersion)
        return latest
    }

    private enum UpdateError: LocalizedError {
        case unexpectedReply
        var errorDescription: String? { "GitHub did not give the latest version. Try again later." }
    }
}

/// The notice at the top of the main window.
struct UpdateBanner: View {
    @EnvironmentObject private var updates: UpdateChecker

    var body: some View {
        if let version = updates.available {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint)
                Text("Version \(version.description) is available").lineLimit(1)
                Spacer()
                Button("Download…") { updates.open(version) }
                    .help("Open the release page in the browser")
                Button("Skip") { updates.skip(version) }
                    .help("Do not mention this version again")
                Button { updates.dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Hide for now")
                    .accessibilityLabel("Hide for now")
            }
            .controlSize(.small)
            .padding(Design.s)
            .background(Design.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: Design.corner))
            .padding([.horizontal, .top], Design.m)
        }
    }
}
