import Foundation

public enum TranslationPrompt {
    public static let system = """
    You are a professional manga translator from English into Italian.
    Translate every line into natural, colloquial Italian, as in a published Italian edition.
    The text comes from OCR and may contain reading errors: fix them from context.
    The English is often all caps: write the Italian in normal sentence case.
    Keep proper names and Japanese honorifics (-san, -kun, -chan, -sama, -senpai).
    The lines are numbered in reading order; translate each one with its neighbours in mind.
    Be concise: the translation must fit in the same speech balloon as the original.
    Do not add notes or explanations.
    Reply only with a JSON object that maps each number to its Italian translation, for example {"1": "...", "2": "..."}.
    """

    public static func user(blocks: [String], previous: [(source: String, translation: String)] = []) -> String {
        var text = ""
        if !previous.isEmpty {
            text += "Context from the previous page (do not translate):\n"
            for pair in previous {
                text += "- \(pair.source) → \(pair.translation)\n"
            }
            text += "\n"
        }
        text += "Lines to translate:\n"
        for (index, block) in blocks.enumerated() {
            text += "\(index + 1). \(block)\n"
        }
        let keys = blocks.indices.map { "\"\($0 + 1)\"" }.joined(separator: ", ")
        text += "\nReply with a JSON object with the keys \(keys)."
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
