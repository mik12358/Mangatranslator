import Foundation

/// A version such as "1.2.0" or "1.2.0-beta.1", with or without a leading "v".
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    public let numbers: [Int]
    /// Pre-release identifiers ("beta", "1"); empty for a final release.
    public let prerelease: [String]

    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") { text.removeFirst() }
        let halves = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let parts = halves[0].split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard Self.isNumeric(part), let number = Int(part) else { return nil }
            numbers.append(number)
        }
        self.numbers = numbers
        guard halves.count == 2 else {
            prerelease = []
            return
        }
        let identifiers = halves[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard identifiers.allSatisfy({ identifier in
            !identifier.isEmpty && identifier.unicodeScalars.allSatisfy {
                $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil)
            }
        }) else { return nil }
        prerelease = identifiers
    }

    public var description: String {
        let base = numbers.map(String.init).joined(separator: ".")
        return prerelease.isEmpty ? base : base + "-" + prerelease.joined(separator: ".")
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        if a.numbers != b.numbers { return a.numbers.lexicographicallyPrecedes(b.numbers) }
        // A pre-release comes before its final release.
        if a.prerelease.isEmpty || b.prerelease.isEmpty { return !a.prerelease.isEmpty && b.prerelease.isEmpty }
        for (x, y) in zip(a.prerelease, b.prerelease) where x != y {
            switch (Int(x), Int(y)) {
            case let (m?, n?): return m < n
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return x < y
            }
        }
        return a.prerelease.count < b.prerelease.count
    }

    private static func isNumeric(_ text: Substring) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
    }
}

/// Finds out from GitHub whether a newer release exists. The app only opens
/// the release page; it never downloads or installs anything by itself.
public enum UpdateCheck {
    /// The latest final release; drafts and pre-releases are left out by GitHub.
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/mik12358/Mangatranslator/releases/latest")!

    /// Built from the version, so that no address in the reply is ever opened.
    public static func releasePage(for version: AppVersion) -> URL {
        URL(string: "https://github.com/mik12358/Mangatranslator/releases/tag/v\(version)")!
    }

    /// The version in GitHub's reply.
    public static func latestVersion(from data: Data) -> AppVersion? {
        struct Release: Decodable {
            let tag_name: String
        }
        return (try? JSONDecoder().decode(Release.self, from: data)).flatMap { AppVersion($0.tag_name) }
    }

    /// Automatic checks run at most once a day. A date in the future (the
    /// clock was changed) does not block them.
    public static func isDue(last: Date?, now: Date = Date()) -> Bool {
        guard let last else { return true }
        let elapsed = now.timeIntervalSince(last)
        return elapsed < 0 || elapsed >= 24 * 60 * 60
    }

    /// Whether to tell the user about `latest` without being asked.
    public static func shouldOffer(_ latest: AppVersion, current: AppVersion, skipped: AppVersion?) -> Bool {
        latest > current && latest != skipped
    }
}
