import Foundation

/// A language the app can translate from or into.
public struct Language: Hashable, Sendable, Identifiable {
    /// BCP 47 code, e.g. "en", "it", "zh-Hans".
    public let code: String
    /// English name, used in the prompt and in the menus.
    public let name: String
    /// Three-letter code for file names, e.g. "ITA" in "Vol 01 [ITA].cbz".
    public let fileCode: String
    /// Apple Vision recognition languages for reading this language.
    public let visionCodes: [String]
    public let hasLetterCase: Bool
    /// False for languages written without spaces between words.
    public let usesSpaces: Bool
    public let rightToLeft: Bool
    /// Reading it from manga is not reliable yet (vertical lettering).
    public let experimentalSource: Bool

    public var id: String { code }

    /// Two-letter ISO 639-1 code, for ComicInfo.xml.
    public var isoCode: String {
        String(code.split(separator: "-").first ?? Substring(code))
    }

    public init(code: String, name: String, fileCode: String, visionCodes: [String],
                hasLetterCase: Bool = true, usesSpaces: Bool = true,
                rightToLeft: Bool = false, experimentalSource: Bool = false) {
        self.code = code
        self.name = name
        self.fileCode = fileCode
        self.visionCodes = visionCodes
        self.hasLetterCase = hasLetterCase
        self.usesSpaces = usesSpaces
        self.rightToLeft = rightToLeft
        self.experimentalSource = experimentalSource
    }

    public static let english = Language(code: "en", name: "English", fileCode: "ENG", visionCodes: ["en-US"])
    public static let italian = Language(code: "it", name: "Italian", fileCode: "ITA", visionCodes: ["it-IT"])

    public static let all: [Language] = [
        english,
        italian,
        Language(code: "fr", name: "French", fileCode: "FRA", visionCodes: ["fr-FR"]),
        Language(code: "de", name: "German", fileCode: "DEU", visionCodes: ["de-DE"]),
        Language(code: "es", name: "Spanish", fileCode: "SPA", visionCodes: ["es-ES"]),
        Language(code: "pt", name: "Portuguese", fileCode: "POR", visionCodes: ["pt-BR"]),
        Language(code: "nl", name: "Dutch", fileCode: "NLD", visionCodes: ["nl-NL"]),
        Language(code: "pl", name: "Polish", fileCode: "POL", visionCodes: ["pl-PL"]),
        Language(code: "cs", name: "Czech", fileCode: "CES", visionCodes: ["cs-CZ"]),
        Language(code: "ro", name: "Romanian", fileCode: "RON", visionCodes: ["ro-RO"]),
        Language(code: "sv", name: "Swedish", fileCode: "SWE", visionCodes: ["sv-SE"]),
        Language(code: "da", name: "Danish", fileCode: "DAN", visionCodes: ["da-DK"]),
        Language(code: "nb", name: "Norwegian", fileCode: "NOR", visionCodes: ["nb-NO", "no-NO"]),
        Language(code: "tr", name: "Turkish", fileCode: "TUR", visionCodes: ["tr-TR"]),
        Language(code: "ru", name: "Russian", fileCode: "RUS", visionCodes: ["ru-RU"]),
        Language(code: "uk", name: "Ukrainian", fileCode: "UKR", visionCodes: ["uk-UA"]),
        Language(code: "id", name: "Indonesian", fileCode: "IND", visionCodes: ["id-ID"]),
        Language(code: "vi", name: "Vietnamese", fileCode: "VIE", visionCodes: ["vi-VT", "vi-VN"]),
        Language(code: "ja", name: "Japanese", fileCode: "JPN", visionCodes: ["ja-JP"],
                 hasLetterCase: false, usesSpaces: false, experimentalSource: true),
        Language(code: "zh-Hans", name: "Chinese (Simplified)", fileCode: "CHS", visionCodes: ["zh-Hans"],
                 hasLetterCase: false, usesSpaces: false, experimentalSource: true),
        Language(code: "zh-Hant", name: "Chinese (Traditional)", fileCode: "CHT", visionCodes: ["zh-Hant"],
                 hasLetterCase: false, usesSpaces: false, experimentalSource: true),
        Language(code: "ko", name: "Korean", fileCode: "KOR", visionCodes: ["ko-KR"],
                 hasLetterCase: false, experimentalSource: true),
        Language(code: "ar", name: "Arabic", fileCode: "ARA", visionCodes: ["ar-SA"],
                 hasLetterCase: false, rightToLeft: true)
    ]

    public static func with(code: String) -> Language? {
        all.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }
    }

    /// Languages the app can letter: right-to-left scripts are left out for now.
    public static var targets: [Language] {
        all.filter { !$0.rightToLeft }
    }

    /// Languages that a reader supporting `recognitionLanguages` can read.
    /// A match on the language part is enough ("vi-VN" matches "vi-VT").
    public static func sources(recognitionLanguages: [String]) -> [Language] {
        let supported = recognitionLanguages.map { $0.lowercased() }
        let supportedBases = Set(supported.map { base(of: $0) })
        return all.filter { language in
            !language.rightToLeft && language.visionCodes.contains { code in
                let lower = code.lowercased()
                if supported.contains(lower) { return true }
                // Chinese scripts must match exactly; "zh-hans" is not "zh-hant".
                return !lower.hasPrefix("zh") && supportedBases.contains(base(of: lower))
            }
        }
    }

    /// The Vision codes to ask for, among those the reader supports.
    public func recognitionLanguages(supported: [String]) -> [String] {
        let supportedLower = supported.map { $0.lowercased() }
        let exact = visionCodes.filter { supportedLower.contains($0.lowercased()) }
        if !exact.isEmpty { return exact }
        let wanted = Set(visionCodes.map { Self.base(of: $0.lowercased()) })
        return supported.filter { wanted.contains(Self.base(of: $0.lowercased())) && !$0.lowercased().hasPrefix("zh") }
    }

    static func base(of code: String) -> String {
        String(code.split(separator: "-").first ?? Substring(code))
    }
}
