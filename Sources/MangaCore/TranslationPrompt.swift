import Foundation

public enum TranslationPrompt {
    /// English → Italian, the default pair.
    public static var system: String { system(from: .english, to: .italian) }

    public static func system(from source: Language, to target: Language) -> String {
        var lines = [
            "You are a professional manga translator from \(source.name) into \(target.name).",
            "Translate every line into natural, colloquial \(target.name), as in a published \(target.name) edition.",
            "The text comes from OCR and may contain reading errors: fix them from context."
        ]
        if source.hasLetterCase && target.hasLetterCase {
            lines.append("The \(source.name) text is often all caps: write the \(target.name) in normal sentence case.")
        }
        lines += [
            "Keep proper names and Japanese honorifics (-san, -kun, -chan, -sama, -senpai).",
            "Sounds are not words: leave grunts, sighs, laughs, gasps and sound effects "
                + "(for example \"AUHH...\", \"UGH!\", \"HMM\", \"HA HA\") exactly as they are, "
                + "or use the usual \(target.name) spelling of the same sound. Never invent a word for them.",
            "The lines are numbered in reading order; translate each one with its neighbours in mind.",
            "A sentence split over several lines is one sentence: keep agreement, tense and person continuous.",
            "Keep the same form of address between the same characters, decide from the scene whether \"you\" "
                + "means one person or several, and make adjectives agree with the speaker's gender.",
            "In dialogue use the tense a native speaker would use; keep literary past tenses for narration.",
            "Be concise: the translation must fit in the same speech balloon as the original.",
            "Do not add notes or explanations.",
            "Reply only with a JSON object that maps each number to its \(target.name) translation, "
                + "for example {\"1\": \"...\", \"2\": \"...\"}."
        ]
        return lines.joined(separator: "\n")
    }

    public static func user(blocks: [String], previous: [(source: String, translation: String)] = [],
                            keep: [String] = []) -> String {
        var text = ""
        if !previous.isEmpty {
            text += "Context from the previous page (do not translate):\n"
            for pair in previous {
                text += "- \(pair.source) → \(pair.translation)\n"
            }
            text += "\n"
        }
        if !keep.isEmpty {
            text += "Leave these words exactly as they are: " + keep.joined(separator: ", ") + ".\n\n"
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
        if let start = cleaned.firstIndex(where: { $0 == "{" || $0 == "[" }),
           let end = cleaned.lastIndex(where: { $0 == "}" || $0 == "]" }),
           start < end,
           let data = String(cleaned[start...end]).data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) {
            fill(&empty, from: object)
        } else {
            salvage(&empty, from: cleaned)
        }
        return empty
    }

    /// Takes the complete "number": "text" pairs out of an answer that is not
    /// valid JSON, for example because it was cut off.
    private static func salvage(_ out: inout [String?], from text: String) {
        guard let pattern = try? NSRegularExpression(
            pattern: #""\s*(\d{1,4})\s*"\s*:\s*"((?:[^"\\]|\\.)*)""#, options: [.dotMatchesLineSeparators]) else { return }
        let whole = NSRange(text.startIndex..., in: text)
        for match in pattern.matches(in: text, range: whole) {
            guard let numberRange = Range(match.range(at: 1), in: text), let number = Int(text[numberRange]),
                  number >= 1, number <= out.count, out[number - 1] == nil,
                  let valueRange = Range(match.range(at: 2), in: text) else { continue }
            let raw = text[valueRange].replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\t", with: " ")
            guard let data = "[\"\(raw)\"]".data(using: .utf8),
                  let value = (try? JSONSerialization.jsonObject(with: data)) as? [String],
                  let first = value.first else { continue }
            out[number - 1] = clean(first)
        }
    }

    /// The answers of two attempts together: a later one only fills the gaps.
    public static func merge(_ earlier: [String?], _ later: [String?]) -> [String?] {
        guard earlier.count == later.count else { return earlier }
        return zip(earlier, later).map { $0 ?? $1 }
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
        guard let open = content.range(of: "<think>") else {
            // Some templates open the block themselves: only its end arrives.
            guard let close = content.range(of: "</think>") else { return content }
            return String(content[close.upperBound...])
        }
        guard let close = content.range(of: "</think>", range: open.upperBound..<content.endIndex) else {
            return content
        }
        var result = content
        result.removeSubrange(open.lowerBound..<close.upperBound)
        return result
    }
}
