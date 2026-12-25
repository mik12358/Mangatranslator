import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum OllamaError: LocalizedError, Equatable {
    case badResponse
    case server(Int, String)

    public var errorDescription: String? {
        switch self {
        case .badResponse:
            return "Ollama sent an invalid response."
        case let .server(code, message):
            return "Ollama returned error \(code): \(message)"
        }
    }
}

/// A model currently loaded in Ollama's memory (`/api/ps`).
public struct RunningModel: Equatable, Sendable, Identifiable {
    public var name: String
    public var size: Int64
    public var sizeVRAM: Int64
    public var expiresAt: Date?

    public var id: String { name }

    public init(name: String, size: Int64, sizeVRAM: Int64, expiresAt: Date? = nil) {
        self.name = name
        self.size = size
        self.sizeVRAM = sizeVRAM
        self.expiresAt = expiresAt
    }
}

/// Small client for the parts of the Ollama HTTP API the app needs.
public struct OllamaClient: Sendable {
    public let baseURL: URL

    public init(baseURL: URL) {
        self.baseURL = baseURL
    }

    public static let defaultURL = URL(string: "http://127.0.0.1:11434")!

    /// The server address typed by the user. "http://" may be left out;
    /// nil when it is not a usable address.
    public static func address(from text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/"), !text.hasSuffix("://") { text.removeLast() }
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Errors worth one more try: the connection dropped, or the model
    /// process crashed and Ollama starts it again.
    public static func isTransient(_ error: Error) -> Bool {
        if case let OllamaError.server(code, _) = error { return (500..<600).contains(code) }
        return (error as? URLError)?.code == .networkConnectionLost
    }

    /// The server cannot be reached at all: going on with other books is useless.
    public static func isUnreachable(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet].contains(code)
    }

    public func version() async throws -> String {
        let json = try await send(path: "api/version", body: nil, timeout: 3)
        guard let dict = json as? [String: Any], let version = dict["version"] as? String else {
            throw OllamaError.badResponse
        }
        return version
    }

    public func installedModels() async throws -> [String] {
        let json = try await send(path: "api/tags", body: nil, timeout: 10)
        guard let dict = json as? [String: Any], let models = dict["models"] as? [[String: Any]] else {
            throw OllamaError.badResponse
        }
        return models.compactMap { $0["name"] as? String }.sorted()
    }

    /// True if the model can "think"; those models get `think: false`
    /// so that they answer straight away. Nil when Ollama did not say.
    public func supportsThinking(model: String) async -> Bool? {
        guard let json = try? await send(path: "api/show", body: ["model": model], timeout: 10),
              let dict = json as? [String: Any],
              let capabilities = dict["capabilities"] as? [String] else {
            return nil
        }
        return capabilities.contains("thinking")
    }

    public func chat(model: String, system: String, user: String, disableThinking: Bool) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "stream": false,
            "format": "json",
            "keep_alive": "15m",
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            // The limit ends an answer that repeats itself without end.
            "options": ["temperature": 0.3, "num_ctx": 8192, "num_predict": 4096]
        ]
        if disableThinking { body["think"] = false }
        let json = try await send(path: "api/chat", body: body, timeout: 600)
        guard let dict = json as? [String: Any],
              let message = dict["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw OllamaError.badResponse
        }
        return content
    }

    public func runningModels() async throws -> [RunningModel] {
        Self.parseRunningModels(try await send(path: "api/ps", body: nil, timeout: 5))
    }

    /// Frees the model's memory now instead of waiting for keep_alive.
    public func unload(model: String) async throws {
        _ = try await send(path: "api/generate", body: ["model": model, "keep_alive": 0, "stream": false],
                           timeout: 60)
    }

    public static func parseRunningModels(_ json: Any) -> [RunningModel] {
        guard let dict = json as? [String: Any], let models = dict["models"] as? [[String: Any]] else {
            return []
        }
        return models.compactMap { item in
            guard let name = (item["name"] ?? item["model"]) as? String else { return nil }
            return RunningModel(name: name,
                                size: int64(item["size"]),
                                sizeVRAM: int64(item["size_vram"]),
                                expiresAt: (item["expires_at"] as? String).flatMap(parseDate))
        }
    }

    private static func int64(_ value: Any?) -> Int64 {
        if let number = value as? Int { return Int64(number) }
        if let number = value as? Double { return Int64(number) }
        if let number = value as? NSNumber { return number.int64Value }
        return 0
    }

    static func parseDate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        // Ollama writes nanoseconds; keep milliseconds and try again.
        if let dot = text.firstIndex(of: "."),
           let zone = text[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            let digits = String(text[text.index(after: dot)..<zone].prefix(3))
            let head = String(text[..<dot])
            let tail = String(text[zone...])
            return withFraction.date(from: "\(head).\(digits)\(tail)")
        }
        return nil
    }

    public func pull(model: String) async throws {
        _ = try await send(path: "api/pull", body: ["model": model, "stream": false], timeout: 7200)
    }

    /// For a local address, the same server asked over IPv4 and IPv6.
    /// Two different servers can listen on 127.0.0.1 and [::1] at the same
    /// port; "localhost" may reach either one.
    public static func loopbackVariants(of url: URL) -> [URL] {
        guard let host = url.host?.lowercased(), ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) else {
            return []
        }
        let scheme = url.scheme ?? "http"
        let port = url.port ?? 11434
        return ["\(scheme)://127.0.0.1:\(port)", "\(scheme)://[::1]:\(port)"].compactMap(URL.init(string:))
    }

    /// Labels of running launchd services that look like an Ollama server,
    /// from the output of `launchctl list` ("PID\tStatus\tLabel" lines).
    /// GUI apps ("application." labels) are left out.
    public static func launchdServices(fromLaunchctlList output: String) -> [String] {
        output.split(separator: "\n").compactMap { line -> String? in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 3, Int(fields[0].trimmingCharacters(in: .whitespaces)) != nil else { return nil }
            let label = fields[2].trimmingCharacters(in: .whitespaces)
            guard label.lowercased().contains("ollama"), !label.hasPrefix("application.") else { return nil }
            return label
        }
    }

    /// Compares model names the way Ollama does: "gemma3" means "gemma3:latest".
    public static func sameModel(_ a: String, _ b: String) -> Bool {
        func normalized(_ name: String) -> String {
            let lower = name.lowercased().trimmingCharacters(in: .whitespaces)
            return lower.contains(":") ? lower : lower + ":latest"
        }
        return normalized(a) == normalized(b)
    }

    private func send(path: String, body: [String: Any]?, timeout: TimeInterval) async throws -> Any {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.timeoutInterval = timeout
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OllamaError.badResponse }
        let json = try? JSONSerialization.jsonObject(with: data)
        guard (200..<300).contains(http.statusCode) else {
            let message = (json as? [String: Any])?["error"] as? String
                ?? String(decoding: data.prefix(300), as: UTF8.self)
            throw OllamaError.server(http.statusCode, message)
        }
        guard let json else { throw OllamaError.badResponse }
        return json
    }
}
