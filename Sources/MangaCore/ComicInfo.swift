import Foundation

/// ComicInfo.xml read by Komga: title, language and reading direction.
public enum ComicInfo {
    public static func xml(title: String, pageCount: Int, rightToLeft: Bool, language: Language = .italian) -> String {
        var lines = [
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>",
            "<ComicInfo xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\">",
            "  <Title>\(escape(title))</Title>",
            "  <PageCount>\(pageCount)</PageCount>",
            "  <LanguageISO>\(language.isoCode)</LanguageISO>",
            "  <Notes>Machine-translated with Mangatranslator</Notes>"
        ]
        if rightToLeft {
            lines.append("  <Manga>YesAndRightToLeft</Manga>")
        }
        lines.append("</ComicInfo>")
        return lines.joined(separator: "\n") + "\n"
    }

    static func escape(_ text: String) -> String {
        // Control characters are not allowed in XML, not even escaped.
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0xFFFE && $0.value != 0xFFFF }))
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Partial translations (a page range or a sample) name the scope and
    /// the model: "Vol 01 [ITA sample 10% gemma4-12b-it-qat].cbz".
    public static func partialName(for pdfName: String, scope: TranslationScope, model: String,
                                   target: Language = .italian, fileExtension: String = "cbz") -> String {
        let base = (pdfName as NSString).deletingPathExtension
        let safeModel = model.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: "/", with: "-")
        let tag = scope.fileTag.map { "\($0) " } ?? ""
        return "\(base) [\(target.fileCode) \(tag)\(safeModel)].\(fileExtension)"
    }

    /// True for a PDF written by the app ("Volume 01 [ITA].pdf") that sits
    /// next to its original: adding a folder again must not list it as a book.
    public static func isTranslation(_ fileName: String, among names: Set<String>) -> Bool {
        let base = (fileName as NSString).deletingPathExtension
        let siblings = Set(names.map { ($0 as NSString).deletingPathExtension })
        return Language.all.contains { language in
            let suffix = " [\(language.fileCode)]"
            return base.hasSuffix(suffix) && siblings.contains(String(base.dropLast(suffix.count)))
        }
    }

    /// "Volume 01.pdf" → "Volume 01 [ITA].cbz"
    public static func outputName(for pdfName: String, target: Language = .italian,
                                  fileExtension: String = "cbz") -> String {
        let base = (pdfName as NSString).deletingPathExtension
        return "\(base) [\(target.fileCode)].\(fileExtension)"
    }
}
