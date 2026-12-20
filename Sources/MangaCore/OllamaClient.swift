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
            return "Risposta non valida da Ollama."
        case let .server(code, message):
            return "Ollama ha risposto con errore \(code): \(message)"
        }
    }
}

/// Small client for the parts of the Ollama HTTP API the app needs.
public struct OllamaClient: Sendable {
    public let baseURL: URL

    public init(baseURL: URL) {
        self.baseURL = baseURL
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
    /// so that they answer straight away.
    public func supportsThinking(model: String) async -> Bool {
        guard let json = try? await send(path: "api/show", body: ["model": model], timeout: 10),
              let dict = json as? [String: Any],
              let capabilities = dict["capabilities"] as? [String] else {
            return false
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
            "options": ["temperature": 0.3, "num_ctx": 8192]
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

    public func pull(model: String) async throws {
        _ = try await send(path: "api/pull", body: ["model": model, "stream": false], timeout: 7200)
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
