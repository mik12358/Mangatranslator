import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One line of text found by OCR. `rect` is in image pixels, origin top-left.
public struct TextLine: Equatable {
    public var text: String
    public var rect: CGRect
    public var confidence: Double

    public init(text: String, rect: CGRect, confidence: Double = 1) {
        self.text = text
        self.rect = rect
        self.confidence = confidence
    }
}

/// Lines that belong together (usually one speech balloon).
public struct TextBlock: Equatable {
    public var lines: [TextLine]
    public var rect: CGRect
    public var text: String
    /// Average height of the OCR lines (width of the columns for vertical
    /// text), a proxy for the original lettering size.
    public var lineHeight: CGFloat
    /// Lettered in vertical columns, as in Japanese or Chinese originals.
    public var vertical: Bool = false

    public init(lines: [TextLine], rect: CGRect, text: String, lineHeight: CGFloat, vertical: Bool = false) {
        self.lines = lines
        self.rect = rect
        self.text = text
        self.lineHeight = lineHeight
        self.vertical = vertical
    }
}

public enum TextBlockGrouper {
    /// Groups OCR lines into blocks: lines stacked close together, with
    /// similar height and overlapping horizontally, are one balloon.
    ///
    /// Tall, narrow lines are taken as vertical columns (experimental): they
    /// are grouped side by side and read from right to left. `joiner` goes
    /// between lines; use "" for languages written without spaces.
    public static func group(_ input: [TextLine], minConfidence: Double = 0.3, joiner: String = " ") -> [TextBlock] {
        let lines = input.filter { line in
            line.confidence >= minConfidence
                && line.rect.width > 0 && line.rect.height > 0
                && line.text.contains(where: { $0.isLetter })
        }
        // A fixed order, so that the same page always gets the same balloon
        // IDs: exports and hand corrections refer to them.
        .sorted { ($0.rect.minY, $0.rect.minX, $0.text) < ($1.rect.minY, $1.rect.minX, $1.text) }
        guard !lines.isEmpty else { return [] }

        var parent = Array(lines.indices)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[rb] = ra }
        }

        // In languages with spaces a tall box with a single letter is a short
        // line ("I"), not a column.
        let columns = lines.map { line in
            isVertical(line.rect) && (joiner.isEmpty || line.text.filter(\.isLetter).count > 1)
        }
        for i in lines.indices {
            for j in lines.indices where j > i {
                let a = lines[i].rect, b = lines[j].rect
                switch (columns[i], columns[j]) {
                case (false, false):
                    if belongTogether(a, b) { union(i, j) }
                case (true, true):
                    if belongTogether(transposed(a), transposed(b)) { union(i, j) }
                default:
                    break
                }
            }
        }

        var groups: [Int: [Int]] = [:]
        for i in lines.indices { groups[find(i), default: []].append(i) }

        let blocks = groups.sorted { $0.key < $1.key }.map(\.value).map { indices -> TextBlock in
            let vertical = columns[indices[0]]
            let members = indices.map { lines[$0] }
            let sorted = vertical
                ? members.sorted { $0.rect.maxX > $1.rect.maxX }
                : members.sorted { $0.rect.minY < $1.rect.minY }
            let rect = sorted.dropFirst().reduce(sorted[0].rect) { $0.union($1.rect) }
            let sizes = sorted.map { vertical ? $0.rect.width : $0.rect.height }
            let size = sizes.reduce(0, +) / CGFloat(sizes.count)
            return TextBlock(lines: sorted, rect: rect, text: joinLines(sorted.map(\.text), joiner: joiner),
                             lineHeight: size, vertical: vertical)
        }
        // Top to bottom; on the same band, right to left (manga reading order).
        return blocks.sorted { a, b in
            let band = min(a.lineHeight, b.lineHeight) * 2
            if abs(a.rect.minY - b.rect.minY) > band { return a.rect.minY < b.rect.minY }
            return a.rect.maxX > b.rect.maxX
        }
    }

    /// A column of vertical lettering: clearly taller than wide.
    static func isVertical(_ rect: CGRect) -> Bool {
        rect.height > rect.width * 2
    }

    static func transposed(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minY, y: rect.minX, width: rect.height, height: rect.width)
    }

    static func belongTogether(_ a: CGRect, _ b: CGRect) -> Bool {
        let ha = a.height, hb = b.height
        guard max(ha, hb) / min(ha, hb) < 1.8 else { return false }
        let avg = (ha + hb) / 2
        let (upper, lower) = a.minY <= b.minY ? (a, b) : (b, a)
        let gap = lower.minY - upper.maxY
        guard gap < avg * 0.9, gap > -avg * 0.6 else { return false }
        let overlap = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        if overlap > 0.2 * min(a.width, b.width) { return true }
        // Centred lettering: short and long lines share the same centre.
        return abs(a.midX - b.midX) < 0.25 * max(a.width, b.width)
    }

    /// Joins OCR lines into one sentence, mending words split with a hyphen.
    public static func joinLines(_ texts: [String], joiner: String = " ") -> String {
        var result = ""
        for raw in texts {
            let text = raw.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            if result.isEmpty {
                result = text
            } else if joiner == " ", result.hasSuffix("-"),
                      let before = result.dropLast().last, before.isLetter,
                      let first = text.first, first.isLetter {
                result.removeLast()
                result += text
            } else {
                result += joiner + text
            }
        }
        return result
    }
}
