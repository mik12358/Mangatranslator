import Foundation

/// Progress of `ollama pull`, built from the JSON lines that `/api/pull`
/// streams. A model is downloaded in several layers, each reported with its
/// own `digest`, `total` and `completed`; the bar adds them all up.
public struct PullProgress: Equatable, Sendable {
    public private(set) var status = ""
    public private(set) var error: String?
    public private(set) var isFinished = false
    private var totals: [String: Int64] = [:]
    private var completed: [String: Int64] = [:]

    public init() {}

    public var totalBytes: Int64 { totals.values.reduce(0, +) }
    public var completedBytes: Int64 { completed.values.reduce(0, +) }

    /// Between 0 and 1, or nil before any size is known.
    public var fraction: Double? {
        let total = totalBytes
        guard total > 0 else { return nil }
        return min(1, Double(completedBytes) / Double(total))
    }

    /// Applies one streamed line. Returns false if it is not JSON.
    @discardableResult
    public mutating func apply(line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return false
        }
        if let message = object["error"] as? String {
            error = message
            return true
        }
        if let text = object["status"] as? String {
            status = text
            if text == "success" { isFinished = true }
        }
        if let digest = object["digest"] as? String {
            if let total = Self.int64(object["total"]), total > 0 { totals[digest] = total }
            if let done = Self.int64(object["completed"]) {
                completed[digest] = max(completed[digest] ?? 0, done)
            }
        }
        return true
    }

    /// "3.1 of 7.2 GB"
    public static func sizeText(completed: Int64, total: Int64) -> String {
        let gb = 1_000_000_000.0
        if total >= 1_000_000_000 {
            return String(format: "%.1f of %.1f GB", Double(completed) / gb, Double(total) / gb)
        }
        let mb = 1_000_000.0
        return String(format: "%.0f of %.0f MB", Double(completed) / mb, Double(total) / mb)
    }

    private static func int64(_ value: Any?) -> Int64? {
        if let number = value as? Int { return Int64(number) }
        if let number = value as? Double { return Int64(number) }
        if let number = value as? NSNumber { return number.int64Value }
        return nil
    }
}

/// Arithmetic for the system gauges; the readings come from the app.
public enum SystemStats {
    /// Memory in use as Activity Monitor counts it: app memory (internal
    /// minus purgeable pages), wired and compressed. Bytes.
    public static func memoryUsed(internalPages: UInt64, purgeablePages: UInt64, wiredPages: UInt64,
                                  compressedPages: UInt64, pageSize: UInt64) -> UInt64 {
        let app = internalPages > purgeablePages ? internalPages - purgeablePages : 0
        return (app + wiredPages + compressedPages) * pageSize
    }

    /// CPU use between two readings of the per-core tick counters
    /// (user, system, idle, nice for each core), between 0 and 1.
    public struct CPUTicks: Equatable, Sendable {
        public var busy: UInt64
        public var total: UInt64

        public init(busy: UInt64, total: UInt64) {
            self.busy = busy
            self.total = total
        }

        public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
            self.init(busy: user + system + nice, total: user + system + idle + nice)
        }
    }

    public static func cpuUsage(from previous: CPUTicks, to current: CPUTicks) -> Double? {
        guard current.total > previous.total, current.busy >= previous.busy else { return nil }
        let busy = Double(current.busy - previous.busy)
        let total = Double(current.total - previous.total)
        return min(1, max(0, busy / total))
    }
}
