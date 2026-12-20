import Foundation

/// The steps one page goes through.
public enum PipelineStage: String, CaseIterable, Sendable {
    case rendering
    case readingText
    case translating
    case lettering
    case saving

    public var title: String {
        switch self {
        case .rendering: return "Rendering page"
        case .readingText: return "Reading text"
        case .translating: return "Translating"
        case .lettering: return "Lettering"
        case .saving: return "Saving"
        }
    }
}

/// Estimates time left from the duration of the most recent pages.
public struct ProgressEstimator: Sendable, Equatable {
    public private(set) var samples: [TimeInterval] = []
    public let window: Int

    public init(window: Int = 20) {
        self.window = max(1, window)
    }

    public mutating func record(_ seconds: TimeInterval) {
        guard seconds.isFinite, seconds >= 0 else { return }
        samples.append(seconds)
        if samples.count > window { samples.removeFirst(samples.count - window) }
    }

    /// Mean of the recent pages; nil until a page has been timed.
    public var secondsPerPage: TimeInterval? {
        guard !samples.isEmpty else { return nil }
        return samples.reduce(0, +) / Double(samples.count)
    }

    public func remaining(pages: Int) -> TimeInterval? {
        guard let perPage = secondsPerPage else { return nil }
        return perPage * Double(max(0, pages))
    }

    /// "45 s", "4 min 5 s", "12 min", "1 h 5 min".
    public static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded())
        if total < 60 { return "\(total) s" }
        if total < 600 { return "\(total / 60) min \(total % 60) s" }
        if total < 3600 { return "\(Int((Double(total) / 60).rounded())) min" }
        let minutes = Int((Double(total) / 60).rounded())
        return "\(minutes / 60) h \(minutes % 60) min"
    }
}
