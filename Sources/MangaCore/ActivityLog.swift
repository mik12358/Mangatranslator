import Foundation

/// One line of the activity log.
public struct LogEntry: Identifiable, Equatable, Sendable {
    public enum Level: String, Sendable {
        case info = "INFO"
        case warning = "WARN"
        case error = "ERROR"
    }

    public let id: UUID
    public let date: Date
    public let level: Level
    public let message: String

    public init(id: UUID = UUID(), date: Date = Date(), level: Level, message: String) {
        self.id = id
        self.date = date
        self.level = level
        self.message = message
    }

    /// "2026-12-20 19:10:05 [WARN] message"
    public func line(timeZone: TimeZone = .current) -> String {
        "\(LogFiles.formatter("yyyy-MM-dd HH:mm:ss", timeZone).string(from: date)) [\(level.rawValue)] \(message)"
    }
}

public enum LogFiles {
    /// "Vol 01 2026-12-20 19-10-05.log"; characters that are awkward in
    /// file names are replaced.
    public static func fileName(title: String, date: Date, timeZone: TimeZone = .current) -> String {
        let unsafe = CharacterSet(charactersIn: "/:\\\n\r\t")
        let cleaned = title.unicodeScalars
            .map { unsafe.contains($0) ? "-" : String($0) }
            .joined()
            .trimmingCharacters(in: .whitespaces)
        let stamp = formatter("yyyy-MM-dd HH-mm-ss", timeZone).string(from: date)
        return "\(cleaned.isEmpty ? "Untitled" : cleaned) \(stamp).log"
    }

    static func formatter(_ format: String, _ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
