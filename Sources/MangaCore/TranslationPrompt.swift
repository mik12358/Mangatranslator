import Foundation

public enum TranslationPrompt {
    public static let system = """
    Sei un traduttore professionista di manga dall'inglese all'italiano.
    Traduci ogni battuta in un italiano naturale e colloquiale, come in un'edizione italiana pubblicata.
    Il testo viene da un OCR: può contenere errori di lettura, correggili in base al contesto.
    L'inglese è spesso tutto in maiuscolo: scrivi la traduzione con maiuscole e minuscole normali.
    Mantieni i nomi propri e gli onorifici giapponesi (-san, -kun, -chan, -sama, -senpai).
    Le battute sono numerate e sono in ordine di lettura; traducile tenendo conto di quelle vicine.
    Sii conciso: la traduzione deve stare nello stesso balloon dell'originale.
    Non aggiungere note o spiegazioni.
    Rispondi solo con un oggetto JSON che associa ogni numero alla sua traduzione, per esempio {"1": "...", "2": "..."}.
    """

    public static func user(blocks: [String], previous: [(source: String, translation: String)] = []) -> String {
        var text = ""
        if !previous.isEmpty {
            text += "Contesto dalla pagina precedente (non tradurre):\n"
            for pair in previous {
                text += "- \(pair.source) → \(pair.translation)\n"
            }
            text += "\n"
        }
        text += "Battute da tradurre:\n"
        for (index, block) in blocks.enumerated() {
            text += "\(index + 1). \(block)\n"
        }
        let keys = blocks.indices.map { "\"\($0 + 1)\"" }.joined(separator: ", ")
        text += "\nRispondi con un oggetto JSON con le chiavi \(keys)."
        return text
    }

    /// Reads the model's answer. Returns one entry per block; nil where the
    /// model gave nothing usable.
    public static func parse(_ content: String, count: Int) -> [String?] {
        var empty = [String?](repeating: nil, count: count)
        guard count > 0 else { return [] }
        let cleaned = stripThinking(content)
        guard let start = cleaned.firstIndex(where: { $0 == "{" || $0 == "[" }),
              let end = cleaned.lastIndex(where: { $0 == "}" || $0 == "]" }),
              start < end,
              let data = String(cleaned[start...end]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return empty
        }
        fill(&empty, from: object)
        return empty
    }

    private static func fill(_ out: inout [String?], from object: Any) {
        if let dict = object as? [String: Any] {
            var found = false
            for (key, value) in dict {
                guard let number = Int(key.trimmingCharacters(in: .whitespaces)),
                      number >= 1, number <= out.count,
                      let string = value as? String else { continue }
                out[number - 1] = clean(string)
                found = true
            }
            // {"translations": {...}} or {"translations": [...]}
            if !found, dict.count == 1, let inner = dict.values.first,
               inner is [String: Any] || inner is [Any] {
                fill(&out, from: inner)
            }
        } else if let array = object as? [Any] {
            for (index, value) in array.prefix(out.count).enumerated() {
                if let string = value as? String {
                    out[index] = clean(string)
                } else if let item = value as? [String: Any],
                          let string = (item["translation"] ?? item["text"] ?? item["it"]) as? String {
                    out[index] = clean(string)
                }
            }
        }
    }

    private static func clean(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func stripThinking(_ content: String) -> String {
        guard let open = content.range(of: "<think>"),
              let close = content.range(of: "</think>", range: open.upperBound..<content.endIndex) else {
            return content
        }
        var result = content
        result.removeSubrange(open.lowerBound..<close.upperBound)
        return result
    }
}
