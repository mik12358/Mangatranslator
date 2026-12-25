import Foundation

/// A word, sound or term the user wants left as it is.
public struct KeepTerm: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// A whole balloon that is only a sound ("HUF", "HA HA").
        case sound
        /// A proper name.
        case name
        /// A Japanese honorific ("-san", "-dono").
        case honorific
        case other

        public var label: String {
            switch self {
            case .sound: return "Sound"
            case .name: return "Name"
            case .honorific: return "Honorific"
            case .other: return "Other"
            }
        }
    }

    /// Who made the last decision about this term.
    public enum Origin: String, Codable, Sendable {
        case user, model, rule
    }

    public var term: String
    public var kind: Kind
    public var keep: Bool
    public var origin: Origin
    /// Times found in the books scanned last.
    public var count: Int
    /// A balloon where it was found.
    public var example: String?

    public var id: String { KeepList.normalize(term) }

    public init(term: String, kind: Kind, keep: Bool, origin: Origin, count: Int = 0, example: String? = nil) {
        self.term = term
        self.kind = kind
        self.keep = keep
        self.origin = origin
        self.count = count
        self.example = example
    }
}

/// The global list of words not to translate.
///
/// - A balloon whose whole text is a term follows that term's decision:
///   kept as it is, or translated even when it looks like a sound.
/// - Kept names, honorifics and other terms that appear inside a balloon
///   are given to the translator as words to leave unchanged.
public struct KeepList: Codable, Equatable, Sendable {
    public var version = 1
    public var terms: [KeepTerm] = []

    public init(terms: [KeepTerm] = []) {
        self.terms = terms
    }

    /// Upper case, punctuation dropped (hyphens inside words kept), single spaces.
    public static func normalize(_ text: String) -> String {
        var result = ""
        var pendingSpace = false
        for character in text.uppercased() {
            if character.isLetter || character.isNumber || character == "-" {
                if pendingSpace && !result.isEmpty { result.append(" ") }
                pendingSpace = false
                result.append(character)
            } else if character == "'" || character == "’" {
                continue
            } else {
                pendingSpace = true
            }
        }
        // A hyphen alone or at the edges of a word is punctuation, except
        // in front of an honorific ("-SAN").
        let words = result.split(separator: " ").map { word -> String in
            var word = String(word)
            if word.hasPrefix("--") { word = String(word.drop { $0 == "-" }) }
            while word.hasSuffix("-") { word.removeLast() }
            if word.allSatisfy({ $0 == "-" }) { return "" }
            return word
        }
        return words.filter { !$0.isEmpty }.joined(separator: " ")
    }

    public func term(_ id: String) -> KeepTerm? {
        terms.first { $0.id == id }
    }

    /// True to keep a balloon whose whole text is a listed term, false to
    /// translate it, nil when the list says nothing about it.
    public func decision(forBalloon text: String) -> Bool? {
        let key = Self.normalize(text)
        guard !key.isEmpty else { return nil }
        return term(key)?.keep
    }

    /// Kept words (not sounds) that appear in the texts, in list order.
    public func keptWords(in texts: [String]) -> [String] {
        let padded = texts.map { " " + Self.normalize($0) + " " }
        return terms.filter { $0.keep && $0.kind != .sound && !$0.id.isEmpty }.filter { term in
            let id = term.id
            if id.hasPrefix("-") { return padded.contains { $0.contains(id + " ") } }
            return padded.contains { $0.contains(" " + id + " ") }
        }.map(\.term)
    }

    /// Adds a term chosen by the user, or changes the existing one.
    @discardableResult
    public mutating func add(_ text: String, kind: KeepTerm.Kind, keep: Bool = true) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = Self.normalize(trimmed)
        guard !id.isEmpty else { return false }
        if let index = terms.firstIndex(where: { $0.id == id }) {
            terms[index].kind = kind
            terms[index].keep = keep
            terms[index].origin = .user
        } else {
            terms.append(KeepTerm(term: trimmed, kind: kind, keep: keep, origin: .user))
        }
        return true
    }

    public mutating func setKeep(_ keep: Bool, for id: String) {
        guard let index = terms.firstIndex(where: { $0.id == id }) else { return }
        terms[index].keep = keep
        terms[index].origin = .user
    }

    public mutating func setKind(_ kind: KeepTerm.Kind, for id: String) {
        guard let index = terms.firstIndex(where: { $0.id == id }) else { return }
        terms[index].kind = kind
        terms[index].origin = .user
    }

    public mutating func remove(_ ids: Set<String>) {
        terms.removeAll { ids.contains($0.id) }
    }

    /// Adds what a scan found. Counts and examples are updated; a decision
    /// the user made is never changed, and the model's choice replaces the
    /// rule's. Returns how many terms were new.
    @discardableResult
    public mutating func merge(_ found: [KeepTerm]) -> Int {
        var added = 0
        for item in found where !item.id.isEmpty {
            if let index = terms.firstIndex(where: { $0.id == item.id }) {
                terms[index].count = item.count
                terms[index].example = item.example ?? terms[index].example
                let current = terms[index].origin
                if current != .user && !(current == .model && item.origin == .rule) {
                    terms[index].kind = item.kind
                    terms[index].keep = item.keep
                    terms[index].origin = item.origin
                }
            } else {
                terms.append(item)
                added += 1
            }
        }
        return added
    }

    /// Changes when the kept terms change, for the resume fingerprint.
    public var digest: String {
        StableHash.fingerprint(terms.map { "\($0.id)|\($0.kind.rawValue)|\($0.keep)" }.sorted())
    }
}

/// The first selection of words to keep, made from a book's balloons.
public enum KeepCandidates {
    public static let honorifics = ["-SAN", "-SAMA", "-KUN", "-CHAN", "-DONO", "-SENPAI", "-SEMPAI", "-SENSEI",
                                    "-HAN", "-TAN", "-CHAMA", "-UE", "-SHI"]

    /// Sounds (whole balloons), honorifics and likely names, with counts
    /// and an example. Names are suggested but not kept until the model or
    /// the user decides; sounds and honorifics are kept.
    public static func collect(_ texts: [String], sourceCode: String) -> [KeepTerm] {
        var found: [String: KeepTerm] = [:]
        var order: [String] = []
        func note(_ term: String, kind: KeepTerm.Kind, keep: Bool, example: String) {
            let id = KeepList.normalize(term)
            guard !id.isEmpty else { return }
            if found[id] == nil {
                found[id] = KeepTerm(term: id, kind: kind, keep: keep, origin: .rule, count: 0, example: example)
                order.append(id)
            }
            found[id]?.count += 1
        }

        for text in texts {
            let normal = KeepList.normalize(text)
            if Interjection.isSoundOnly(text, sourceCode: sourceCode) {
                note(normal, kind: .sound, keep: true, example: text)
                continue
            }
            for word in normal.split(separator: " ") {
                for suffix in honorifics where word.hasSuffix(suffix) && word.count > suffix.count {
                    note(suffix.lowercased(), kind: .honorific, keep: true, example: text)
                }
            }
        }

        let names = ExternalTranslation.glossaryCandidates(texts, limit: 60)
        for name in names {
            let id = KeepList.normalize(name)
            guard !id.isEmpty, found[id] == nil else { continue }
            let matching = texts.filter { (" " + KeepList.normalize($0) + " ").contains(" " + id + " ") }
            guard let first = matching.first else { continue }
            found[id] = KeepTerm(term: id, kind: .name, keep: false, origin: .rule,
                                 count: matching.count, example: first)
            order.append(id)
        }
        let kindOrder: [KeepTerm.Kind] = [.sound, .honorific, .name, .other]
        return order.compactMap { found[$0] }.sorted {
            let a = kindOrder.firstIndex(of: $0.kind) ?? 0
            let b = kindOrder.firstIndex(of: $1.kind) ?? 0
            return a != b ? a < b : ($0.count != $1.count ? $0.count > $1.count : $0.term < $1.term)
        }
    }
}

/// Asks the local model which candidates to keep.
public enum KeepPrompt {
    public struct Verdict: Equatable, Sendable {
        public var kind: KeepTerm.Kind
        public var keep: Bool
    }

    public static func system(from source: Language, to target: Language) -> String {
        [
            "You help translate manga from \(source.name) into \(target.name).",
            "You get a numbered list of words found in the speech balloons, each with an example balloon.",
            "For each one decide its kind and whether a \(target.name) translator should leave it exactly as it is:",
            "- \"sound\": a grunt, sigh, laugh, gasp or sound effect. Keep it.",
            "- \"name\": a proper name of a person, place, school, clan or technique. Keep it.",
            "- \"honorific\": a Japanese honorific such as -san, -dono, -senpai. Keep it.",
            "- \"other\": an ordinary word that must be translated. Do not keep it.",
            "Reply only with a JSON object that maps each number to an object, "
                + "for example {\"1\": {\"kind\": \"name\", \"keep\": true}}."
        ].joined(separator: "\n")
    }

    public static func user(_ terms: [KeepTerm]) -> String {
        var text = "Words:\n"
        for (index, term) in terms.enumerated() {
            text += "\(index + 1). \(term.term)"
            if let example = term.example { text += " — in: \"\(example)\"" }
            text += "\n"
        }
        return text
    }

    /// The model's verdicts by term ID; entries it got wrong are left out.
    public static func parse(_ answer: String, terms: [KeepTerm]) -> [String: Verdict] {
        let cleaned = TranslationPrompt.stripThinking(answer)
        guard let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"),
              let data = String(cleaned[start...end]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var result: [String: Verdict] = [:]
        for (key, value) in object {
            guard let number = Int(key.trimmingCharacters(in: .whitespaces)), number >= 1, number <= terms.count,
                  let fields = value as? [String: Any],
                  let kindText = fields["kind"] as? String,
                  let kind = KeepTerm.Kind(rawValue: kindText.lowercased()) else { continue }
            let keep: Bool
            if let flag = fields["keep"] as? Bool {
                keep = flag
            } else if let text = fields["keep"] as? String {
                keep = ["true", "yes"].contains(text.lowercased())
            } else {
                keep = kind != .other
            }
            result[terms[number - 1].id] = Verdict(kind: kind, keep: keep)
        }
        return result
    }

    /// The candidates with the model's verdicts applied.
    public static func apply(_ verdicts: [String: Verdict], to terms: [KeepTerm]) -> [KeepTerm] {
        terms.map { term in
            guard let verdict = verdicts[term.id] else { return term }
            var changed = term
            changed.kind = verdict.kind
            changed.keep = verdict.keep
            changed.origin = .model
            return changed
        }
    }
}
