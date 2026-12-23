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

    /// The scope a `label` was made from, as stored in exports.
    public init?(label: String) {
        let numbers = label.split(whereSeparator: { !("0"..."9").contains($0) }).compactMap { Int($0) }
        if label == TranslationScope.all.label {
            self = .all
        } else if label.hasPrefix("Pages "), numbers.count == 2 {
            self = .range(first: numbers[0], last: numbers[1])
        } else if label.hasPrefix("Sample "), numbers.count == 1 {
            self = .sample(percent: numbers[0])
        } else {
            return nil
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

extension TranslationScope: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, first, last, percent
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "range":
            self = .range(first: try container.decode(Int.self, forKey: .first),
                          last: try container.decode(Int.self, forKey: .last))
        case "sample":
            self = .sample(percent: try container.decode(Int.self, forKey: .percent))
        default:
            self = .all
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .all:
            try container.encode("all", forKey: .type)
        case let .range(first, last):
            try container.encode("range", forKey: .type)
            try container.encode(first, forKey: .first)
            try container.encode(last, forKey: .last)
        case let .sample(percent):
            try container.encode("sample", forKey: .type)
            try container.encode(percent, forKey: .percent)
        }
    }
}
