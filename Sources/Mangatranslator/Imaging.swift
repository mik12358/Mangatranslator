import AppKit
import CoreGraphics
import ImageIO
import MangaCore
import PDFKit
import UniformTypeIdentifiers
import Vision

enum ImagingError: LocalizedError {
    case cannotOpenPDF
    case cannotEncode
    case locked
    case unreadablePage(String)

    var errorDescription: String? {
        switch self {
        case .cannotOpenPDF: return "The PDF could not be opened."
        case .locked: return "The PDF is protected by a password. Save a copy without it first."
        case let .unreadablePage(name): return "The finished page \(name) could not be read back, so the book was not written."
        case .cannotEncode: return "The page could not be saved as JPEG."
        }
    }
}

enum PDFRasterizer {
    /// Renders a page to a bitmap whose long side is `longSide` pixels.
    /// PDFPage.draw(with:to:) applies the page rotation and box origin itself.
    static func render(_ page: PDFPage, longSide: CGFloat) -> CGImage? {
        let box = page.bounds(for: .cropBox)
        let rotated = abs(page.rotation) % 180 == 90
        let size = rotated ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 1, size.height > 1 else { return nil }
        let scale = longSide / max(size.width, size.height)
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return nil
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }
}

extension PDFRasterizer {
    /// Size of the page in points, as displayed (rotation applied).
    static func pointSize(_ page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox)
        return abs(page.rotation) % 180 == 90 ? CGSize(width: box.height, height: box.width) : box.size
    }
}

enum TextRecognizer {
    /// The languages Apple Vision can read on this Mac.
    static func supportedLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
    }

    /// OCR with Apple Vision; rects in pixels, origin top-left.
    static func recognize(_ image: CGImage, languages: [String]) throws -> [TextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        if !languages.isEmpty { request.recognitionLanguages = languages }
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.006
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            let rect = CGRect(x: box.minX * width, y: (1 - box.maxY) * height,
                              width: box.width * width, height: box.height * height)
            return TextLine(text: candidate.string, rect: rect, confidence: Double(candidate.confidence))
        }
    }
}

enum ImageEncoding {
    /// A small copy for the page strip of the preview.
    static func thumbnail(_ image: CGImage, maxSide: CGFloat) -> CGImage? {
        let scale = min(1, maxSide / CGFloat(max(image.width, image.height)))
        let width = max(1, Int(CGFloat(image.width) * scale))
        let height = max(1, Int(CGFloat(image.height) * scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func jpeg(_ image: CGImage, quality: Double) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ImagingError.cannotEncode
        }
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { throw ImagingError.cannotEncode }
        return data as Data
    }
}
