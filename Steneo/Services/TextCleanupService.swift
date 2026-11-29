import Foundation
import NaturalLanguage

/// How dictated text is cleaned up after transcription. The user picks this in
/// Settings → Text Output.
enum CleanupMode: String, Codable, CaseIterable, Identifiable {
    case off       // leave the transcript exactly as spoken
    case rules     // drop spoken fillers ("ähm", "um"); never changes the words

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .rules: return "Remove fillers"
        }
    }

    /// Reads a stored value, including ones this version no longer has. Until
    /// 1.10 there was also "ai": Apple's on-device language model. Measured on
    /// 22 dictations it answered dictated questions, wrote dictated e-mails and
    /// once turned German into English, so it is gone. Whoever had it wanted
    /// cleanup, so they get the fillers removed.
    init(stored raw: String) {
        self = raw == "ai" ? .rules : (CleanupMode(rawValue: raw) ?? .off)
    }

    /// Decoded through `init(stored:)`, so a profile saved with "ai" loads
    /// instead of throwing (which would drop the user's whole profile list).
    init(from decoder: Decoder) throws {
        self.init(stored: try decoder.singleValueContainer().decode(String.self))
    }
}

/// Rule-based cleanup of dictated text: instant, on this Mac, and it never
/// changes what was said. It drops only unambiguous fillers, tidies spacing and
/// capitalises sentence starts.
enum TextCleanupService {

    /// Clean `text` according to `mode`.
    static func cleanup(_ text: String, mode: CleanupMode) -> String {
        switch mode {
        case .off: return text
        case .rules: return deterministicCleanup(text)
        }
    }

    /// Unambiguous spoken fillers (DE + EN). Deliberately conservative: words that
    /// double as real words in context — "like", "well", "so", German "also"/"er" —
    /// are NOT listed, because removing them safely needs sentence understanding.
    /// Cleanup therefore never changes meaning.
    private static let fillers: Set<String> = [
        "um", "uh", "uhm", "umm", "erm", "hmm", "mmm",
        "äh", "ähm", "ähhm", "öh", "öhm", "ähem",
    ]

    /// Fillers that are also German words: "um" is "um 3 Uhr", "um zu".
    /// Until 1.10 they were dropped from German dictation too, and "um 14:30
    /// Uhr" became "14:30 Uhr". Now only when the dictation is English.
    private static let englishOnlyFillers: Set<String> = ["um"]

    /// Whether a dictation is English rather than German. Unclear counts as
    /// not English: dropping a real word is worse than keeping a filler.
    static func isEnglish(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .german]
        recognizer.processString(text)
        return recognizer.dominantLanguage == .english
    }

    /// Pure rule-based cleanup — instant, dependency-free, unit-tested. Drops only
    /// unambiguous filler tokens, collapses whitespace, tidies spacing before
    /// punctuation, and capitalizes sentence starts. Never changes the words.
    static func deterministicCleanup(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let words = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
        // Decided on the other words: the ambiguous one itself pulls the guess
        // towards German ("um hello uh world" read as German).
        let unambiguous = words.filter {
            !englishOnlyFillers.contains($0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.!?;:")))
        }
        let english = isEnglish(unambiguous.joined(separator: " "))
        var kept: [Substring] = []
        for w in words {
            // Match ignoring case + any attached punctuation (e.g. "um," / "äh.").
            let core = w.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.!?;:"))
            if fillers.contains(core), english || !englishOnlyFillers.contains(core) { continue }
            kept.append(w)
        }
        var result = kept.joined(separator: " ")

        // Collapse double spaces left by removals + tidy a stray space before punctuation.
        while result.contains("  ") { result = result.replacingOccurrences(of: "  ", with: " ") }
        for p in [",", ".", "!", "?", ";", ":"] {
            result = result.replacingOccurrences(of: " \(p)", with: p)
        }

        result = capitalizingSentences(result)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Capitalize the first letter of the text and the first letter after each
    /// sentence terminator (. ! ?) that is followed by a space. A dot with a
    /// letter right after it is not the end of a sentence: "steneo.app",
    /// "julian@example.com" and "release.sh" stay as they are (until 1.10 they
    /// became "steneo.App").
    static func capitalizingSentences(_ text: String) -> String {
        var chars = Array(text)
        var capitalizeNext = true
        var afterTerminator = false
        for i in chars.indices {
            let c = chars[i]
            if c == "." || c == "!" || c == "?" {
                afterTerminator = true
                capitalizeNext = false
                continue
            }
            if c.isWhitespace {
                if afterTerminator { capitalizeNext = true }
                afterTerminator = false
                continue
            }
            if capitalizeNext, c.isLetter {
                let up = String(c).uppercased()
                if up.count == 1, let first = up.first { chars[i] = first }
            }
            capitalizeNext = false
            afterTerminator = false
        }
        return String(chars)
    }
}
