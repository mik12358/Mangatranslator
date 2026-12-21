import Foundation

/// Writes the Markdown handed to an external LLM and reads its reply.
public enum ExternalTranslation {
    public struct Balloon: Equatable, Sendable {
        public var id: String
        public var text: String
        public var isSound: Bool
        public var maxCharacters: Int?

        public init(id: String, text: String, isSound: Bool = false, maxCharacters: Int? = nil) {
            self.id = id
            self.text = text
            self.isSound = isSound
            self.maxCharacters = maxCharacters
        }
    }

    public struct Page: Equatable, Sendable {
        public var pageNumber: Int
        public var balloons: [Balloon]

        public init(pageNumber: Int, balloons: [Balloon]) {
            self.pageNumber = pageNumber
            self.balloons = balloons
        }
    }

    // MARK: - Export

    public static func markdown(title: String, bookKey: String, source: Language, target: Language,
                                pages: [Page], glossary: [String]?, part: Int = 1, parts: Int = 1) -> String {
        let count = pages.reduce(0) { $0 + $1.balloons.count }
        let partText = parts > 1 ? " (part \(part) of \(parts))" : ""
        var lines: [String] = [
            "# Translation request: \(title)\(partText)",
            "",
            "<!-- mangatranslator book=\(bookKey) part=\(part)/\(parts) source=\(source.code) target=\(target.code) -->",
            "",
            "Translate the \(count) speech balloons of this manga from \(source.name) into \(target.name).",
            "",
            "## Instructions",
            "",
            "- Read the whole document first, so that names, voices and running jokes stay consistent.",
            "- Translate every line into natural, colloquial \(target.name), as in a published \(target.name) edition.",
            "- The text comes from OCR and may contain reading errors: fix them from context."
        ]
        if source.hasLetterCase && target.hasLetterCase {
            lines.append("- The \(source.name) text is often all caps: write the \(target.name) in normal sentence case.")
        }
        lines += [
            "- Keep Japanese honorifics (-san, -kun, -chan, -sama, -senpai).",
            "- Lines marked {keep} are sounds (grunts, sighs, laughs): copy them unchanged.",
            "- {max N} is the approximate number of characters that fit in the balloon. Stay within it when you can.",
            "- Lines are in reading order, page by page; neighbouring lines are often one conversation."
        ]
        if glossary != nil {
            lines.append("- Follow the glossary for names and recurring terms.")
        }
        lines += [
            "",
            "## Reply format",
            "",
            "Reply with one line per balloon, in this exact form, and nothing else:",
            "",
            "```",
            "[pNNN-bMM] the translation",
            "```",
            "",
            "Use the IDs of the text below (such as [p012-b03]), exactly as written, one line per ID, in the same order. Do not merge or split lines,",
            "and do not repeat the {max N} or {keep} marks. If the reply is long, you may stop and continue in a",
            "second message: lines without an ID are ignored."
        ]
        if let glossary {
            lines += ["", "## Glossary", "",
                      "Names and terms found in the text. Edit before sending: write `keep`, or the translation to use.",
                      ""]
            lines += glossary.isEmpty ? ["- (none found: add names here if you want)"] : glossary.map { "- \($0) → keep" }
        }
        lines += ["", "## Text"]
        for page in pages {
            lines += ["", "### Page \(page.pageNumber)", ""]
            for balloon in page.balloons {
                let text = balloon.text.replacingOccurrences(of: "\n", with: " ")
                if balloon.isSound {
                    lines.append("[\(balloon.id)] \(text) {keep}")
                } else if let max = balloon.maxCharacters {
                    lines.append("[\(balloon.id)] \(text) {max \(max)}")
                } else {
                    lines.append("[\(balloon.id)] \(text)")
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Splits page numbers into groups of `every` pages (nil: one group).
    public static func parts<T>(_ pages: [T], every: Int?) -> [[T]] {
        guard let every, every > 0, pages.count > every else { return pages.isEmpty ? [] : [pages] }
        return stride(from: 0, to: pages.count, by: every).map { Array(pages[$0..<min($0 + every, pages.count)]) }
    }

    /// Roughly how many characters fit in a balloon area, allowing for the
    /// lettering growing into the free space around the original text.
    public static func maxCharacters(width: Double, height: Double, lineHeight: Double) -> Int {
        let size = max(4, lineHeight)
        let perLine = max(4, width / (size * 0.6))
        let lines = max(1, (height / (size * 1.15)).rounded(.down))
        let estimate = perLine * lines * 1.25
        return max(10, Int((estimate / 5).rounded()) * 5)
    }

    // MARK: - Import

    /// Reads a reply: only lines that start with a valid ID count. Returns
    /// canonical ID → translation; a later line wins over an earlier one.
    public static func parseReply(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while let first = line.first, "-*>•`|".contains(first) {
                line.removeFirst()
                line = line.trimmingCharacters(in: .whitespaces)
            }
            line = line.replacingOccurrences(of: "**", with: "")
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let idText = String(line[line.index(after: line.startIndex)..<close])
            guard let id = BalloonID.canonical(idText) else { continue }
            var translation = String(line[line.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            while let first = translation.first, ":–—-|".contains(first) {
                translation.removeFirst()
                translation = translation.trimmingCharacters(in: .whitespaces)
            }
            translation = stripMarks(translation)
            while translation.hasSuffix("`") || translation.hasSuffix("|") {
                translation.removeLast()
                translation = translation.trimmingCharacters(in: .whitespaces)
            }
            translation = unquote(translation)
            guard !translation.isEmpty else { continue }
            result[id] = translation
        }
        return result
    }

    /// Removes trailing "{max 40}" and "{keep}" marks copied by the model.
    static func stripMarks(_ text: String) -> String {
        var result = text
        while result.hasSuffix("}"), let open = result.lastIndex(of: "{") {
            let mark = result[open...].lowercased()
            guard mark.hasPrefix("{max") || mark == "{keep}" else { break }
            result = String(result[..<open]).trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    static func unquote(_ text: String) -> String {
        let pairs: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("«", "»")]
        for (open, close) in pairs where text.count >= 2 && text.first == open && text.last == close {
            return String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    // MARK: - Glossary

    /// Words that recur in the text and are not common English words:
    /// likely names and special terms, as glossary candidates.
    public static func glossaryCandidates(_ texts: [String], limit: Int = 30) -> [String] {
        var counts: [String: Int] = [:]
        for text in texts {
            for word in text.split(whereSeparator: { !$0.isLetter && $0 != "'" }) {
                let clean = word.trimmingCharacters(in: CharacterSet(charactersIn: "'")).uppercased()
                guard clean.count >= 3, !clean.contains("'"), !commonWords.contains(clean),
                      !Interjection.isSoundOnly(clean) else { continue }
                counts[clean, default: 0] += 1
            }
        }
        return counts.filter { $0.value >= 2 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map(\.key)
    }

    static let commonWords: Set<String> = Set("""
    THE AND YOU THAT WAS FOR ARE WITH HIS THEY THIS HAVE FROM ONE HAD WORD BUT NOT WHAT ALL WERE WHEN YOUR CAN SAID
    THERE USE EACH WHICH SHE HOW THEIR WILL OTHER ABOUT OUT MANY THEN THEM THESE SOME HER WOULD MAKE LIKE HIM INTO
    TIME HAS LOOK TWO MORE WRITE SEE NUMBER WAY COULD PEOPLE THAN FIRST WATER BEEN CALL WHO NOW FIND LONG DOWN DAY
    DID GET COME MADE MAY PART OVER NEW SOUND TAKE ONLY LITTLE WORK KNOW PLACE YEAR LIVE BACK GIVE MOST VERY AFTER
    THING OUR JUST NAME GOOD SENTENCE MAN THINK SAY GREAT WHERE HELP THROUGH MUCH BEFORE LINE RIGHT TOO MEAN OLD
    ANY SAME TELL BOY FOLLOW CAME WANT SHOW ALSO AROUND FORM THREE SMALL SET PUT END DOES ANOTHER WELL LARGE MUST
    BIG EVEN SUCH BECAUSE TURN HERE WHY ASK WENT MEN READ NEED LAND DIFFERENT HOME MOVE TRY KIND HAND PICTURE AGAIN
    CHANGE OFF PLAY SPELL AIR AWAY ANIMAL HOUSE POINT PAGE LETTER MOTHER ANSWER FOUND STUDY STILL LEARN SHOULD WORLD
    HIGH EVERY NEAR ADD FOOD BETWEEN OWN BELOW COUNTRY PLANT LAST SCHOOL FATHER KEEP TREE NEVER START CITY EARTH EYE
    LIGHT THOUGHT HEAD UNDER STORY SAW LEFT FEW WHILE ALONG MIGHT CLOSE SOMETHING SEEM NEXT HARD OPEN EXAMPLE BEGIN
    LIFE ALWAYS THOSE BOTH PAPER TOGETHER GOT GROUP OFTEN RUN IMPORTANT UNTIL SIDE FEET CAR MILE NIGHT WALK WHITE
    SEA BEGAN GROW TOOK RIVER FOUR CARRY STATE ONCE BOOK HEAR STOP WITHOUT SECOND LATER MISS IDEA ENOUGH EAT FACE
    WATCH FAR REALLY ALMOST LET ABOVE GIRL SOMETIMES MOUNTAIN CUT YOUNG TALK SOON LIST SONG BEING LEAVE FAMILY YES
    YEAH WHAT'S DON'T CAN'T WON'T I'M YOU'RE IT'S THAT'S HEY OKAY SURE SORRY THANK THANKS PLEASE WAIT HUH KILL DIE
    DEAD SWORD FIGHT GONNA WANNA GOTTA ANYTHING EVERYTHING NOTHING NOBODY SOMEONE ANYONE EVERYONE YOURSELF MYSELF
    HIMSELF HERSELF ITSELF OURSELVES THEMSELVES BETTER BEST WORSE WORST ALREADY ANYWAY MAYBE PERHAPS WHOLE SINCE
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
}
