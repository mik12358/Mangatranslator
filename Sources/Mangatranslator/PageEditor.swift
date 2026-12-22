import CoreGraphics
import CoreText
import Foundation
import MangaCore

struct LetteringStyle {
    var fontName: String
    var uppercase: Bool
    /// Locale used for upper-casing (the target language).
    var localeCode: String = "it"
    /// False for languages written without spaces: words cannot be measured
    /// one by one, so lines may break anywhere.
    var wordsUseSpaces: Bool = true
}

/// Erases the English text of each block and letters the Italian text in its place.
final class PageEditor {
    struct RGB {
        var r: UInt8
        var g: UInt8
        var b: UInt8

        var luminance: Double {
            (0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)) / 255
        }

        var cgColor: CGColor {
            CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        }

        func isClose(to other: RGB, tolerance: Int) -> Bool {
            abs(Int(r) - Int(other.r)) <= tolerance
                && abs(Int(g) - Int(other.g)) <= tolerance
                && abs(Int(b) - Int(other.b)) <= tolerance
        }
    }

    private struct Plan {
        let area: CGRect
        let background: RGB
        let plain: Bool
        let lineHeight: CGFloat
        let text: String
    }

    private static let tolerance = 48
    private static let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    private static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    private let context: CGContext
    private let pixels: UnsafeMutablePointer<UInt8>
    private let width: Int
    private let height: Int
    private let bytesPerRow: Int
    private let style: LetteringStyle
    /// Texts that did not fit even at the smallest size, after `apply`.
    private(set) var overflowing: [String] = []

    init?(image: CGImage, style: LetteringStyle) {
        width = image.width
        height = image.height
        self.style = style
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context = ctx
        bytesPerRow = ctx.bytesPerRow
        // Row 0 of a bitmap context's memory is the top row of the image.
        pixels = data.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * image.height)
    }

    func apply(blocks: [TextBlock], translations: [String]) -> CGImage? {
        var plans: [Plan] = []

        // 1. Erase every block first, so that balloons can grow into clean space.
        for (block, text) in zip(blocks, translations) {
            let pad = max(3, block.lineHeight * 0.18)
            let area = clamped(block.rect.insetBy(dx: -pad, dy: -pad))
            guard !area.isNull, area.width > 2, area.height > 2 else { continue }

            let ring = borderPixels(of: area.insetBy(dx: -2, dy: -2))
            guard !ring.isEmpty else { continue }
            let background = median(ring)
            let matching = ring.filter { $0.isClose(to: background, tolerance: Self.tolerance) }.count
            let plain = Double(matching) >= Double(ring.count) * 0.8

            if plain {
                fill(area, color: background, radius: block.lineHeight * 0.5)
            } else {
                // Text over artwork: cover only the lines, the outline keeps it readable.
                for line in block.lines {
                    let linePad = max(2, line.rect.height * 0.15)
                    fill(clamped(line.rect.insetBy(dx: -linePad, dy: -linePad)), color: background, radius: 0)
                }
            }
            plans.append(Plan(area: area, background: background, plain: plain,
                              lineHeight: block.lineHeight, text: text))
        }

        // 2. Letter the translations.
        for plan in plans {
            let layout = plan.plain
                ? grow(plan.area, background: plan.background, lineHeight: plan.lineHeight)
                : plan.area
            draw(plan.text, in: layout, lineHeight: plan.lineHeight,
                 background: plan.background, outline: !plan.plain)
        }
        return context.makeImage()
    }

    // MARK: - Pixels

    private func pixel(_ x: Int, _ y: Int) -> RGB {
        let index = y * bytesPerRow + x * 4
        return RGB(r: pixels[index], g: pixels[index + 1], b: pixels[index + 2])
    }

    private func clamped(_ rect: CGRect) -> CGRect {
        rect.intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
    }

    private func borderPixels(of rect: CGRect) -> [RGB] {
        let r = clamped(rect)
        guard !r.isNull, r.width >= 2, r.height >= 2 else { return [] }
        let x0 = Int(r.minX), x1 = Int(r.maxX) - 1
        let y0 = Int(r.minY), y1 = Int(r.maxY) - 1
        var result: [RGB] = []
        let stepX = max(1, (x1 - x0) / 80)
        for x in stride(from: x0, through: x1, by: stepX) {
            result.append(pixel(x, y0))
            result.append(pixel(x, y1))
        }
        let stepY = max(1, (y1 - y0) / 80)
        for y in stride(from: y0, through: y1, by: stepY) {
            result.append(pixel(x0, y))
            result.append(pixel(x1, y))
        }
        return result
    }

    private func median(_ colors: [RGB]) -> RGB {
        let mid = colors.count / 2
        return RGB(r: colors.map(\.r).sorted()[mid],
                   g: colors.map(\.g).sorted()[mid],
                   b: colors.map(\.b).sorted()[mid])
    }

    private func isPlainColumn(_ x: Int, from y0: Int, to y1: Int, background: RGB) -> Bool {
        guard x >= 0, x < width else { return false }
        var total = 0, bad = 0
        var y = max(0, y0)
        let end = min(height - 1, y1)
        while y <= end {
            total += 1
            if !pixel(x, y).isClose(to: background, tolerance: Self.tolerance) { bad += 1 }
            y += 2
        }
        return total > 0 && Double(bad) <= Double(total) * 0.04
    }

    private func isPlainRow(_ y: Int, from x0: Int, to x1: Int, background: RGB) -> Bool {
        guard y >= 0, y < height else { return false }
        var total = 0, bad = 0
        var x = max(0, x0)
        let end = min(width - 1, x1)
        while x <= end {
            total += 1
            if !pixel(x, y).isClose(to: background, tolerance: Self.tolerance) { bad += 1 }
            x += 2
        }
        return total > 0 && Double(bad) <= Double(total) * 0.04
    }

    /// Looks for the free space of the balloon around the erased text and
    /// returns a larger area to letter in (half of the room found, so the
    /// text keeps away from the balloon outline).
    private func grow(_ rect: CGRect, background: RGB, lineHeight: CGFloat) -> CGRect {
        let step = 2
        let top0 = Int(rect.minY), bottom0 = Int(rect.maxY) - 1
        let left0 = Int(rect.minX), right0 = Int(rect.maxX) - 1
        let maxSide = Int(max(rect.width * 0.6, lineHeight * 3))
        let maxVertical = Int(rect.height * 0.4 + lineHeight)

        var left = left0, right = right0, top = top0, bottom = bottom0
        while left0 - left < maxSide,
              isPlainColumn(left - step, from: top0, to: bottom0, background: background) {
            left -= step
        }
        while right - right0 < maxSide,
              isPlainColumn(right + step, from: top0, to: bottom0, background: background) {
            right += step
        }
        while top0 - top < maxVertical,
              isPlainRow(top - step, from: left0, to: right0, background: background) {
            top -= step
        }
        while bottom - bottom0 < maxVertical,
              isPlainRow(bottom + step, from: left0, to: right0, background: background) {
            bottom += step
        }
        let extraLeft = CGFloat(left0 - left) * 0.5
        let extraRight = CGFloat(right - right0) * 0.5
        let extraTop = CGFloat(top0 - top) * 0.5
        let extraBottom = CGFloat(bottom - bottom0) * 0.5
        return CGRect(x: rect.minX - extraLeft, y: rect.minY - extraTop,
                      width: rect.width + extraLeft + extraRight,
                      height: rect.height + extraTop + extraBottom)
    }

    /// Converts a top-left rect into the context's bottom-left coordinates.
    private func contextRect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: CGFloat(height) - rect.maxY, width: rect.width, height: rect.height)
    }

    private func fill(_ rect: CGRect, color: RGB, radius: CGFloat) {
        guard !rect.isNull, rect.width > 0, rect.height > 0 else { return }
        let r = contextRect(rect)
        let corner = max(0, min(radius, r.width / 2 - 0.5, r.height / 2 - 0.5))
        context.setFillColor(color.cgColor)
        context.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
        context.fillPath()
    }

    // MARK: - Lettering

    private static let centered: CTParagraphStyle = {
        var alignment = CTTextAlignment.center
        var lineBreak = CTLineBreakMode.byWordWrapping
        return withUnsafePointer(to: &alignment) { alignmentPointer in
            withUnsafePointer(to: &lineBreak) { lineBreakPointer in
                let settings = [
                    CTParagraphStyleSetting(spec: .alignment,
                                            valueSize: MemoryLayout<CTTextAlignment>.size,
                                            value: alignmentPointer),
                    CTParagraphStyleSetting(spec: .lineBreakMode,
                                            valueSize: MemoryLayout<CTLineBreakMode>.size,
                                            value: lineBreakPointer)
                ]
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
    }()

    private func attributed(_ string: String, size: CGFloat, color: CGColor, stroke: CGColor? = nil) -> NSAttributedString {
        let font = CTFontCreateWithName(style.fontName as CFString, size, nil)
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
            NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(rawValue: kCTParagraphStyleAttributeName as String): Self.centered
        ]
        if let stroke {
            attributes[NSAttributedString.Key(rawValue: kCTStrokeColorAttributeName as String)] = stroke
            attributes[NSAttributedString.Key(rawValue: kCTStrokeWidthAttributeName as String)] = NSNumber(value: 18)
        }
        return NSAttributedString(string: string, attributes: attributes)
    }

    private func suggestedSize(_ text: NSAttributedString, width: CGFloat) -> CGSize {
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        return CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(location: 0, length: 0), nil,
            CGSize(width: width, height: .greatestFiniteMagnitude), nil)
    }

    private func fits(_ string: String, size: CGFloat, in rect: CGRect) -> Bool {
        for word in string.split(whereSeparator: { $0 == " " || $0 == "\n" }) where style.wordsUseSpaces {
            let line = CTLineCreateWithAttributedString(attributed(String(word), size: size, color: Self.black))
            if CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) > rect.width { return false }
        }
        let text = attributed(string, size: size, color: Self.black)
        return suggestedSize(text, width: rect.width).height <= rect.height
    }

    private func draw(_ text: String, in rect: CGRect, lineHeight: CGFloat, background: RGB, outline: Bool) {
        let string = style.uppercase ? text.uppercased(with: Locale(identifier: style.localeCode)) : text
        guard !string.isEmpty, rect.width > 4, rect.height > 4 else { return }

        let dark = background.luminance > 0.5
        let ink = dark ? Self.black : Self.white
        let halo = dark ? Self.white : Self.black

        // Largest size that fits, between ~half and ~1.25x the original lettering.
        let maxSize = max(9, lineHeight * 1.25)
        let minSize = max(7, lineHeight * 0.45)
        var best = minSize
        if !fits(string, size: minSize, in: rect) { overflowing.append(text) }
        if fits(string, size: maxSize, in: rect) {
            best = maxSize
        } else {
            var low = minSize, high = maxSize
            for _ in 0..<12 {
                let mid = (low + high) / 2
                if fits(string, size: mid, in: rect) {
                    best = mid
                    low = mid
                } else {
                    high = mid
                }
            }
        }

        let body = attributed(string, size: best, color: ink)
        let suggested = suggestedSize(body, width: rect.width)
        let extra = best * 0.4
        let box = contextRect(rect)
        let frameRect = CGRect(x: box.minX, y: box.midY - suggested.height / 2 - extra,
                               width: box.width, height: ceil(suggested.height) + extra)
        let path = CGPath(rect: frameRect, transform: nil)

        context.saveGState()
        context.textMatrix = .identity
        context.setLineJoin(.round)
        if outline {
            let stroked = attributed(string, size: best, color: ink, stroke: halo)
            let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(stroked),
                                                 CFRange(location: 0, length: 0), path, nil)
            CTFrameDraw(frame, context)
        }
        let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(body),
                                             CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, context)
        context.restoreGState()
    }
}
