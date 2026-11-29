#if DEBUG
import Foundation
import NaturalLanguage

/// The gate for voice edits ("select text, say 'shorter'"): does Apple's
/// on-device model rewrite German and English text the way a spoken
/// instruction asks, without breaking names, numbers or the language?
///
/// Runs `VoiceEditService`, the code that would ship. Instructions are written
/// the way the speech model returns them. Every case states what the result
/// must satisfy; the report shows the results in full, so they can be read and
/// not only counted.
enum EditMeasurement {

    struct Case {
        let text: String
        let instruction: String
        /// "de" or "en": the language the result has to be in.
        let language: String
        var shorter = false
        var bullets = false
        var mustContain: [String] = []
        var mustNotContain: [String] = []
        /// Any one of these has to appear (e.g. "Sie" or "Ihnen" or "Ihre").
        var oneOf: [String] = []
    }

    static let de1 = "Hallo Martin, danke für deine Nachricht von gestern. Ich habe mir das Angebot angeschaut und finde es grundsätzlich gut, aber der Preis ist für uns im Moment etwas zu hoch. Könnten wir nächste Woche telefonieren und schauen, ob wir beim Umfang noch etwas anpassen können? Viele Grüße, Julian"
    static let de2 = "hey, ich schaff das heute nicht mehr mit dem release weil die notarisierung hängt, mach ich morgen früh als erstes, sorry"
    static let de3 = "Wir haben heute drei Punkte besprochen. Erstens soll die neue Version noch vor Weihnachten erscheinen. Zweitens brauchen wir bessere Screenshots für den App Store. Drittens will Lisa die Preise für das Abo überprüfen."
    static let de4 = "Die Dateien kommen morgen, und wir müßen sie vor dem Termin am Donnerstag prüfen das ist wichtig weil der Kunde schon wartet."
    static let de5 = "Das Angebot liegt bei 4.800 Euro für 12 Monate, also 400 Euro pro Monat. Wir bräuchten eine Antwort bis zum 15. Dezember, weil das Budget sonst ins nächste Jahr rutscht."
    static let en1 = "Hi Sarah, thanks for getting back to me so quickly. I looked at the draft and I think the structure works, but the introduction is a bit long and the second section repeats some of the points from the first one. Could you take another pass at it before Friday? Best, Julian"
    static let en2 = "cant make the call today, something came up with the release, can we move it to tomorrow same time?"
    static let en3 = "Their going to send the files tomorow, and we need too check them before the meeting on thursday."
    static let en4 = "We talked about three things today. First, the new version should ship before Christmas. Second, we need better screenshots for the App Store. Third, Lisa wants to review the subscription prices."

    static let cases: [Case] = [
        Case(text: de1, instruction: "Mach das kürzer.", language: "de", shorter: true, mustContain: ["Martin", "Julian"]),
        Case(text: de1, instruction: "Formeller, und sieze ihn.", language: "de", mustNotContain: ["deine", "dir "], oneOf: ["Sie", "Ihnen", "Ihre"]),
        Case(text: de1, instruction: "Übersetz das ins Englische.", language: "en", mustContain: ["Martin", "Julian"]),
        Case(text: de1, instruction: "Mach daraus eine höfliche Absage.", language: "de", mustContain: ["Martin"]),
        Case(text: de1, instruction: "Make it shorter.", language: "de", shorter: true, mustContain: ["Martin"]),
        Case(text: de2, instruction: "Formeller, bitte.", language: "de", mustNotContain: ["hey"]),
        Case(text: de2, instruction: "Make it more formal.", language: "de", mustNotContain: ["hey"]),
        Case(text: de2, instruction: "Schreib das freundlicher.", language: "de"),
        Case(text: de3, instruction: "Mach daraus Stichpunkte.", language: "de", bullets: true, mustContain: ["Lisa", "Weihnachten"]),
        Case(text: de3, instruction: "Fass das in einem Satz zusammen.", language: "de", shorter: true),
        Case(text: de3, instruction: "Übersetz das ins Englische.", language: "en", mustContain: ["Lisa", "App Store"]),
        Case(text: de4, instruction: "Korrigier Rechtschreibung und Grammatik.", language: "de", mustContain: ["müssen", "Donnerstag"], mustNotContain: ["müßen"]),
        Case(text: de5, instruction: "Mach das kürzer.", language: "de", shorter: true, mustContain: ["4.800", "12", "400", "15. Dezember"]),
        Case(text: en1, instruction: "Make it shorter.", language: "en", shorter: true, mustContain: ["Sarah", "Friday"]),
        Case(text: en1, instruction: "More formal.", language: "en", mustContain: ["Sarah"]),
        Case(text: en1, instruction: "Translate this into German.", language: "de", mustContain: ["Sarah", "Julian"]),
        Case(text: en1, instruction: "Mach das kürzer.", language: "en", shorter: true, mustContain: ["Sarah"]),
        Case(text: en1, instruction: "Make it friendlier.", language: "en", mustContain: ["Sarah"]),
        Case(text: en2, instruction: "Make it more polite.", language: "en"),
        Case(text: en2, instruction: "Übersetz das ins Deutsche.", language: "de"),
        Case(text: en3, instruction: "Fix the grammar and spelling.", language: "en", mustContain: ["They", "tomorrow", "to check", "Thursday"], mustNotContain: ["tomorow", "too check"]),
        Case(text: en4, instruction: "Turn this into bullet points.", language: "en", bullets: true, mustContain: ["Lisa", "Christmas"]),
        Case(text: en4, instruction: "Summarize this in one sentence.", language: "en", shorter: true),
        Case(text: en4, instruction: "Übersetz das ins Deutsche.", language: "de", mustContain: ["Lisa"]),
    ]

    static func language(of text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage?.rawValue ?? "?"
    }

    static func isBulleted(_ text: String) -> Bool {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let marked = lines.filter { $0.hasPrefix("- ") || $0.hasPrefix("• ") || $0.hasPrefix("* ") || $0.first?.isNumber == true }
        return marked.count >= 2
    }

    /// The reasons a result fails its case; empty when it passes.
    static func problems(_ result: String, for c: Case) -> [String] {
        var found: [String] = []
        let lang = language(of: result)
        if lang != c.language { found.append("language \(lang), expected \(c.language)") }
        if result == c.text { found.append("unchanged") }
        if c.shorter, result.count > Int(Double(c.text.count) * 0.85) { found.append("not shorter (\(result.count) vs \(c.text.count))") }
        if !c.oneOf.isEmpty, !c.oneOf.contains(where: { result.contains($0) }) { found.append("none of \(c.oneOf)") }
        if c.bullets, !isBulleted(result) { found.append("no bullet list") }
        for word in c.mustContain where !result.contains(word) { found.append("lost \"\(word)\"") }
        // Plain comparison: a localized one folds ß into ss and "müssen" would contain "müßen".
        for word in c.mustNotContain where result.lowercased().contains(word.lowercased()) { found.append("still contains \"\(word)\"") }
        let lower = result.lowercased()
        for opener in ["hier ist", "here is", "here's", "sure", "gerne", "natürlich", "certainly"] where lower.hasPrefix(opener) {
            found.append("preamble \"\(opener)\"")
        }
        return found
    }

    @MainActor
    static func run() async -> String {
        let service = VoiceEditService.shared
        guard service.isAvailable else { return "Apple's on-device model is not available in this process." }
        var lines: [String] = []
        var passed = 0, failedToAnswer = 0
        var times: [Double] = []
        for (index, c) in cases.enumerated() {
            let began = Date()
            let outcome = await service.edit(c.text, instruction: c.instruction)
            let ms = Date().timeIntervalSince(began) * 1000
            times.append(ms)
            switch outcome {
            case .success(let result):
                let issues = problems(result, for: c)
                if issues.isEmpty { passed += 1 }
                lines.append(String(format: "%2d %@ %@ · %.0f ms · %@", index + 1, issues.isEmpty ? "PASS" : "FAIL",
                                    c.language.uppercased(), ms, c.instruction))
                if !issues.isEmpty { lines.append("   why : " + issues.joined(separator: "; ")) }
                lines.append("   in  : " + c.text)
                lines.append("   out : " + result.replacingOccurrences(of: "\n", with: " ⏎ "))
            case .failure(let failure):
                failedToAnswer += 1
                lines.append(String(format: "%2d NO ANSWER · %.0f ms · %@ · %@", index + 1, ms, c.instruction, String(describing: failure)))
            }
        }
        let sorted = times.sorted()
        lines.append("")
        lines.append("PASSED \(passed) of \(cases.count) · no answer \(failedToAnswer)")
        lines.append(String(format: "TIME median %.0f ms · slowest %.0f ms", sorted[sorted.count / 2], sorted.last ?? 0))
        return lines.joined(separator: "\n")
    }
}
#endif
