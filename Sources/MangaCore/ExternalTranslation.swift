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
                                pages: [Page], glossary: [String]?, part: Int = 1, parts: Int = 1,
                                seriesNotes: String? = nil, keepWords: [String] = []) -> String {
        let count = pages.reduce(0) { $0 + $1.balloons.count }
        let partText = parts > 1 ? " (part \(part) of \(parts))" : ""
        let replyName = replyFileName(title: title, target: target, part: part, parts: parts)
        let header = replyHeader(bookKey: bookKey, part: part, parts: parts)
        var lines: [String] = [
            "# Translation request: \(title)\(partText)",
            "",
            "<!-- mangatranslator book=\(bookKey) part=\(part)/\(parts) source=\(source.code) target=\(target.code) -->",
            "",
            "Translate the \(count) speech balloons of this manga from \(source.name) into \(target.name), "
                + "and deliver the result as a Markdown file named `\(replyName)` (see \"Deliver the translation\" below)."
        ]
        if parts > 1 && part > 1 {
            lines += ["", "This is part \(part) of \(parts) of the same book. Keep every choice made in the earlier parts "
                      + "(names, forms of address, genders, tone): if they were in this conversation, use them; "
                      + "otherwise follow the notes below."]
        }
        lines += [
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
            "- Keep Japanese honorifics (-san, -kun, -chan, -sama, -senpai)."
        ]
        if !keepWords.isEmpty {
            lines.append("- Leave these words exactly as they are: " + keepWords.joined(separator: ", ") + ".")
        }
        lines += [
            "- Lines marked {keep} are sounds (grunts, sighs, laughs): copy them unchanged.",
            "- {max N} is the approximate number of characters that fit in the balloon. Stay within it when you can.",
            "- Lines are in reading order, page by page; neighbouring lines are often one conversation."
        ]
        if glossary != nil || seriesNotes != nil {
            lines.append("- Follow the glossary and the notes for names, recurring terms and the choices below.")
        }
        lines += [
            "",
            "## Consistency",
            "",
            "\(source.name) leaves out things that \(target.name) must state. Decide them once and keep them for the whole book:",
            "",
            "- **Sentences across balloons:** a sentence split over several balloons is one sentence. "
                + "Keep agreement, tense and person continuous from one balloon to the next.",
            "- **Forms of address:** for each pair of characters, choose the form of address "
                + "(for example informal, plural or polite) the first time they speak to each other, "
                + "and keep it unless the story clearly changes their relationship.",
            "- **Singular or plural:** decide whether \"you\" means one person or several from who is present in the scene.",
            "- **Gender:** work out the gender of the speaker and of the person addressed from the context, "
                + "make adjectives and participles agree, and keep the same choice for each character.",
            "- **Tenses:** in dialogue, use the tense a native speaker would use for recent events; "
                + "keep remote, literary past tenses for narration and captions. "
                + "Do not change tense within a scene without a reason.",
            "- **Voice:** each character keeps a recognisable register (rough, polite, archaic, childish) throughout.",
            "",
            "## Deliver the translation",
            "",
            "Create a downloadable Markdown file named `\(replyName)` with:",
            "",
            "1. this first line, copied exactly:",
            "",
            "   ```",
            "   \(header)",
            "   ```",
            "",
            "2. a short `## Notes` section: the characters, their gender, the form of address between them, "
                + "and the names and terms you chose. Write it before translating and follow it.",
            "3. a `## Translation` section with one line per balloon, in this form:",
            "",
            "   ```",
            "   [pNNN-bMM] the translation",
            "   ```",
            "",
            "Use the IDs of the text below (such as [p012-b03]) exactly as written, one line per ID, in the same order. "
                + "Do not merge or split lines, and do not copy the {max N} or {keep} marks.",
            "",
            "Before delivering, read your translation once more from start to finish and correct agreement "
                + "(gender and number), tenses and forms of address where they are inconsistent.",
            "",
            "If the translation does not fit in one file, split it into several files named "
                + "`\(replyFileName(title: title, target: target, part: part, parts: parts).replacingOccurrences(of: ".md", with: ""))"
                + " - continued 2.md`, `… - continued 3.md` and so on. Every file starts with the same first line; "
                + "each file continues from the first ID not yet delivered, without repeating lines; "
                + "the Notes section goes in the first file only.",
            "",
            "If you cannot create files, reply with the same content in a single code block. "
                + "If it is too long for one message, stop at the end of a line and continue in the next message "
                + "from the first missing ID."
        ]
        if let seriesNotes, !seriesNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines += ["", "## Notes from earlier volumes", "",
                      "Choices made when translating earlier volumes of this series. Keep them unless the story changes them.",
                      ""]
            lines += seriesNotes.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .newlines)
                .map { $0.hasPrefix("#") ? "#" + $0 : $0 }
        }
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

    /// "Vagabond 20 [ITA reply].md", "… [ITA reply] part 2 of 3.md"
    public static func replyFileName(title: String, target: Language, part: Int = 1, parts: Int = 1) -> String {
        let safe = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let suffix = parts > 1 ? " part \(part) of \(parts)" : ""
        return "\(safe) [\(target.fileCode) reply]\(suffix).md"
    }

    public static func replyHeader(bookKey: String, part: Int = 1, parts: Int = 1) -> String {
        "<!-- mangatranslator reply book=\(bookKey) part=\(part)/\(parts) -->"
    }

    public struct ReplyInfo: Equatable, Sendable {
        public var bookKey: String
        public var part: Int?
        public var parts: Int?
    }

    /// Reads the "mangatranslator … book=KEY part=1/2" comment of a reply
    /// (or of a request copied back), if there is one.
    public static func replyInfo(_ text: String) -> ReplyInfo? {
        for line in text.components(separatedBy: .newlines) where line.contains("mangatranslator") {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            var key: String?
            var part: Int?
            var parts: Int?
            for field in fields {
                if field.hasPrefix("book=") {
                    let value = field.dropFirst(5).filter { $0.isHexDigit }
                    if !value.isEmpty { key = String(value) }
                } else if field.hasPrefix("part=") {
                    let numbers = field.dropFirst(5).split(separator: "/").compactMap { Int($0) }
                    if numbers.count == 2 { part = numbers[0]; parts = numbers[1] }
                }
            }
            if let key { return ReplyInfo(bookKey: key, part: part, parts: parts) }
        }
        return nil
    }

    /// True when a file is the request written by the app, not a reply: it
    /// names its languages and its lines still hold the original text.
    public static func isUntranslatedRequest(_ text: String, lines: [String: String], sources: [String: String]) -> Bool {
        let named = text.components(separatedBy: .newlines).contains {
            $0.contains("mangatranslator book=") && $0.contains("target=")
        }
        guard named else { return false }
        let known = lines.filter { sources[$0.key] != nil }
        guard !known.isEmpty else { return true }
        let same = known.filter { KeepList.normalize($0.value) == KeepList.normalize(sources[$0.key] ?? "") }.count
        return Double(same) >= Double(known.count) * 0.8
    }

    /// The "## Notes" section of a reply: characters, forms of address and
    /// chosen terms, kept for the next volumes of the series.
    public static func notes(fromReply text: String) -> String? {
        var collecting = false
        var collected: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                let heading = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces).lowercased()
                if collecting { break }
                collecting = heading.hasPrefix("notes")
                continue
            }
            if collecting {
                if trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]"),
                   BalloonID.canonical(String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])) != nil {
                    break
                }
                if trimmed.hasPrefix("```") { continue }
                collected.append(line)
            }
        }
        let notes = collected.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return notes.isEmpty ? nil : notes
    }

    // MARK: - Collecting replies

    public struct Coverage: Equatable, Sendable {
        public var found: Int
        public var wanted: Int
        public var missing: Int { max(0, wanted - found) }
        public var isComplete: Bool { found >= wanted }

        /// Apply without asking when almost everything is there: at most 5%
        /// of the balloons, or 3 balloons, are missing.
        public var isNearlyComplete: Bool {
            missing <= max(3, Int((Double(wanted) * 0.05).rounded(.down)))
        }
    }

    /// Balloons the reply should translate (sounds excluded) and how many it does.
    public static func coverage(wanted: Set<String>, replies: [String: String]) -> Coverage {
        Coverage(found: wanted.intersection(replies.keys).count, wanted: wanted.count)
    }

    /// Adds the lines of a new reply file to those received before; a later
    /// line for the same balloon wins. Returns the merged lines and how many
    /// were new and how many replaced earlier ones.
    public static func merge(_ earlier: [String: String], with new: [String: String])
        -> (lines: [String: String], added: Int, replaced: Int) {
        var lines = earlier
        var added = 0
        var replaced = 0
        for (id, text) in new {
            if let old = lines[id] {
                if old != text { replaced += 1 }
            } else {
                added += 1
            }
            lines[id] = text
        }
        return (lines, added, replaced)
    }

    /// True if a file name looks like a reply for this book, even when the
    /// LLM changed spaces or punctuation ("Vagabond_20_ITA_reply_part_2.md").
    public static func fileNameMatches(_ fileName: String, title: String, target: Language) -> Bool {
        let expected = letters(title) + letters(target.fileCode) + "reply"
        let actual = letters((fileName as NSString).deletingPathExtension)
        return !letters(title).isEmpty && actual.hasPrefix(expected)
    }

    /// Share of a reply's IDs that belong to a book's balloons, between 0 and 1.
    public static func overlap(replyIDs: Set<String>, bookIDs: Set<String>) -> Double {
        guard !replyIDs.isEmpty else { return 0 }
        return Double(replyIDs.intersection(bookIDs).count) / Double(replyIDs.count)
    }

    static func letters(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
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
