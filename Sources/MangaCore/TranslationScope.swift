import Foundation

/// Which pages of a book to translate.
public enum TranslationScope: Equatable, Hashable, Sendable {
    case all
    /// 1-based, inclusive.
    case range(first: Int, last: Int)
    /// Pages spread evenly through the book, to judge a model.
    case sample(percent: Int)

    public var isPartial: Bool { self != .all }

    public var label: String {
        switch self {
        case .all: return "All pages"
        case let .range(first, last): return "Pages \(min(first, last))–\(max(first, last))"
        case let .sample(percent): return "Sample \(Self.clamp(percent))%"
        }
    }

    /// 0-based page indices, in order.
    public func pageIndices(pageCount: Int) -> [Int] {
        guard pageCount > 0 else { return [] }
        switch self {
        case .all:
            return Array(0..<pageCount)
        case let .range(first, last):
            let low = max(1, min(first, last))
            let high = min(pageCount, max(first, last))
            guard low <= high else { return [] }
            return Array((low - 1)...(high - 1))
        case let .sample(percent):
            let wanted = Int((Double(pageCount) * Double(Self.clamp(percent)) / 100).rounded())
            let count = max(1, wanted)
            if count >= pageCount { return Array(0..<pageCount) }
            // The middle page of each of `count` equal slices: covers the
            // whole book and usually skips the cover.
            var result: [Int] = []
            for slice in 0..<count {
                let index = min(pageCount - 1, Int((Double(slice) + 0.5) * Double(pageCount) / Double(count)))
                if result.last != index { result.append(index) }
            }
            return result
        }
    }

    /// Part of the output name that tells a partial translation apart,
    /// e.g. "sample 10%" or "p10-25".
    public var fileTag: String? {
        switch self {
        case .all: return nil
        case let .range(first, last): return "p\(min(first, last))-\(max(first, last))"
        case let .sample(percent): return "sample \(Self.clamp(percent))%"
        }
    }

    static func clamp(_ percent: Int) -> Int { max(1, min(100, percent)) }
}
