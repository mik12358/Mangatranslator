import Foundation

/// Recognises balloons that hold only a sound: grunts, sighs, laughs and
/// similar ("AUHH…", "HMM…", "HA HA HA", "UGH!"). Models tend to "translate"
/// them into nonsense, so they are left as they are.
public enum Interjection {
    /// English sounds after collapsing repeated letters ("AAAHHH" → "AH").
    /// Real words are left out on purpose ("NO", "OF", "OH NO" stay text).
    static let sounds: Set<String> = [
        "A", "AH", "AHA", "AU", "AUH", "AUGH", "AG", "AGH", "AR", "ARGH", "ARG",
        "E", "EH", "EHE", "ER", "UH", "UHU", "UG", "UGH", "UM", "UMH", "UN",
        "O", "OH", "OHO", "OW", "OOF",
        "HA", "HAH", "HEH", "HIH", "HO", "HOH", "HU", "HUH", "HUF", "PUF", "HN", "HNG", "HNGH", "HM", "HMPH", "HMF",
        "M", "MH", "MHM", "MM", "N", "NG", "NGH", "NGU", "NH",
        "G", "GA", "GAH", "GH", "GR", "GRH", "GU", "GUH", "GHA", "GASP",
        "K", "KH", "KU", "KUH", "KUK", "TSK", "TCH", "TS", "PF", "PFT", "PH", "PFF", "PSH", "PS", "PST",
        "SH", "SHH", "W", "WA", "WAH", "WH", "WHA", "Y", "YA", "YAH", "Z", "ZZ"
    ]

    /// True when every word of `text` is a sound. Only English is checked;
    /// for other source languages the prompt rule alone applies.
    public static func isSoundOnly(_ text: String, sourceCode: String = "en") -> Bool {
        guard sourceCode.lowercased().hasPrefix("en") else { return false }
        let words = text.uppercased()
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)
        guard !words.isEmpty, words.count <= 4 else { return false }
        return words.allSatisfy(isSound)
    }

    /// Syllables that make a laugh when repeated: "HAHAHA", "HEHE", "FUFUFU".
    static let laughUnits: Set<String> = ["HA", "HE", "HI", "HO", "HU", "FU", "KU", "KE", "NE", "MU", "NYA"]

    static func isSound(_ word: String) -> Bool {
        guard word.count <= 12, word.allSatisfy({ $0.isASCII }) else { return false }
        if sounds.contains(word) { return true }
        let collapsed = collapseRepeats(word)
        // "OOF" collapses to "OF", which is a word: only the exact form counts.
        if collapsed != "OF", sounds.contains(collapsed) { return true }
        // Repeated syllables: "HAHAHA" → "HA", "HEHEHE" → "HE".
        for length in 2...3 where collapsed.count >= length * 2 && collapsed.count % length == 0 {
            let unit = String(collapsed.prefix(length))
            if String(repeating: unit, count: collapsed.count / length) == collapsed,
               laughUnits.contains(unit) || sounds.contains(unit) {
                return true
            }
        }
        return false
    }

    /// "AAAHHH" → "AH", "HMMM" → "HM".
    static func collapseRepeats(_ word: String) -> String {
        var result = ""
        for character in word where result.last != character {
            result.append(character)
        }
        return result
    }
}
