import Foundation

/// What the main button of the window does now: the one thing the user can
/// usefully do next.
public enum NextStep: Equatable, Sendable {
    /// The state of Ollama, as far as the button is concerned.
    public enum Server: Sendable {
        case off, busy, ready
    }

    case stop
    case addBooks
    case startOllama
    /// Ollama is starting, stopping or being checked.
    case waitForOllama
    case downloadModel
    case waitForDownload
    /// Every book not translated yet.
    case translateWaiting(Int)
    /// The books selected in the list (two or more).
    case translateSelected(Int)
    /// No book is waiting.
    case nothing

    public static func decide(isRunning: Bool, books: Int, waiting: Int, selected: Int, server: Server,
                              modelInstalled: Bool, isDownloading: Bool) -> NextStep {
        if isRunning { return .stop }
        if books == 0 { return .addBooks }
        if selected < 2 && waiting == 0 { return .nothing }
        switch server {
        case .off: return .startOllama
        case .busy: return .waitForOllama
        case .ready: break
        }
        if isDownloading { return .waitForDownload }
        if !modelInstalled { return .downloadModel }
        return selected >= 2 ? .translateSelected(selected) : .translateWaiting(waiting)
    }

    public var title: String {
        switch self {
        case .stop: return "Stop"
        case .addBooks: return "Add Books"
        case .startOllama: return "Start Ollama"
        case .waitForOllama: return "Checking Ollama…"
        case .downloadModel: return "Download Model"
        case .waitForDownload: return "Downloading Model…"
        case let .translateWaiting(count): return count == 1 ? "Translate Book" : "Translate \(count) Books"
        case let .translateSelected(count): return "Translate \(count) Selected Books"
        case .nothing: return "Up to Date"
        }
    }

    /// False when the button only tells what is going on.
    public var isAction: Bool {
        switch self {
        case .waitForOllama, .waitForDownload, .nothing: return false
        default: return true
        }
    }
}
