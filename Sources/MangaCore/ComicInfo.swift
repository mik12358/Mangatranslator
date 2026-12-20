import Foundation

/// ComicInfo.xml read by Komga: title, language and reading direction.
public enum ComicInfo {
    public static func xml(title: String, pageCount: Int, rightToLeft: Bool) -> String {
        var lines = [
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>",
            "<ComicInfo xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\">",
            "  <Title>\(escape(title))</Title>",
            "  <PageCount>\(pageCount)</PageCount>",
            "  <LanguageISO>it</LanguageISO>",
            "  <Notes>Tradotto automaticamente con MangaTraduci</Notes>"
        ]
        if rightToLeft {
            lines.append("  <Manga>YesAndRightToLeft</Manga>")
        }
        lines.append("</ComicInfo>")
        return lines.joined(separator: "\n") + "\n"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// "Volume 01.pdf" → "Volume 01 [ITA].cbz"
    public static func outputName(for pdfName: String) -> String {
        let base = (pdfName as NSString).deletingPathExtension
        return "\(base) [ITA].cbz"
    }
}
