import Foundation
import NaturalLanguage
import os
#if canImport(Translation)
import Translation
#endif

private let logger = Logger(subsystem: "com.youngpilot.Steneo", category: "Translation")

/// The language a dictation is inserted in.
enum TranslationTarget: String, Codable, CaseIterable, Identifiable {
    case none, english, german
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "As spoken"
        case .english: return "English"
        case .german: return "German"
        }
    }

    /// The ISO code Steneo works with, nil for `.none`.
    var code: String? {
        switch self {
        case .none: return nil
        case .english: return "en"
        case .german: return "de"
        }
    }
}

/// Translates a finished dictation, on this Mac, with Apple's translation
/// models (the ones the Translate app uses). A translation model, not a
/// language model: it translates a question instead of answering it, and an
/// instruction instead of carrying it out.
@MainActor
final class DictationTranslator {
    static let shared = DictationTranslator()

    enum Failure: Error, Equatable {
        /// Needs macOS 26.
        case unsupportedSystem
        /// The language pair is not downloaded (System Settings → General →
        /// Language & Region → Translation Languages).
        case languageNotInstalled
        case failed(String)
    }

    // MARK: - Deciding (pure)

    /// The two languages Steneo translates between.
    nonisolated static let languages = ["de", "en"]

    /// Which of the two languages a text is in, when that is clear. Short
    /// texts ("OK", "Danke") are often not: nil then.
    nonisolated static func language(of text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.german, .english]
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        guard let (best, probability) = hypotheses.max(by: { $0.value < $1.value }), probability >= 0.8 else { return nil }
        return best.rawValue
    }

    /// Where a translation starts from: the other of the two languages. A
    /// dictation that is already in the target language is left alone, so an
    /// English sentence spoken into an "English" app comes through untouched.
    nonisolated static func source(for text: String, target: String) -> String? {
        if language(of: text) == target { return nil }
        return languages.first { $0 != target }
    }

    /// Stretches that must come through untranslated: the names on the names
    /// list. Only those. Measured on 29.11.2026: the translation model keeps
    /// code (RecordingManager, release.sh), addresses and links by itself, and
    /// marking them broke a sentence ("fügen … hinzu" lost its "hinzu"). What
    /// it does translate are names that are also words: "Mülllotse" became
    /// "garbage collector".
    nonisolated static func protectedRanges(in text: String, names: [String]) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        for name in NameList.usable(names) {
            guard let regex = try? NSRegularExpression(
                pattern: "\\b" + NSRegularExpression.escapedPattern(for: name) + "\\b", options: .caseInsensitive)
            else { continue }
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let range = Range(match.range, in: text) { ranges.append(range) }
            }
        }
        // Overlaps merged ("Spielvibe" inside "Spielvibe Pro"), so every stretch is marked once.
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = []
        for range in sorted {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    // MARK: - Translating

    /// Whether `target` can be translated into right now, from the other language.
    func isReady(for target: TranslationTarget) async -> Bool {
        guard let code = target.code, let from = Self.languages.first(where: { $0 != code }) else { return false }
        #if canImport(Translation)
        if #available(macOS 26.0, *) {
            let status = await LanguageAvailability().status(
                from: Locale.Language(identifier: from), to: Locale.Language(identifier: code))
            return status == .installed
        }
        #endif
        return false
    }

    /// Start loading the model for `target`, so the translation at the end of
    /// a recording does not pay for it. Call when a recording starts.
    func prewarm(_ target: TranslationTarget) {
        guard let code = target.code, let from = Self.languages.first(where: { $0 != code }) else { return }
        #if canImport(Translation)
        if #available(macOS 26.0, *) {
            Task { @MainActor in
                guard await self.isReady(for: target) else { return }
                _ = try? await Self.run(".", from: from, to: code, protecting: [])
            }
        }
        #endif
    }

    /// The dictation in `target`, or why there is none. The original is never
    /// lost: on any failure the caller inserts what was said.
    func translate(_ text: String, to target: TranslationTarget, names: [String], protect: Bool = true) async -> Result<String, Failure> {
        guard let code = target.code else { return .success(text) }
        // Fillers out first: a translation has no use for them, and "Ähm, also"
        // came back as "Um, so". Measured: it changes nothing else.
        let trimmed = TextCleanupService.deterministicCleanup(text)
        guard !trimmed.isEmpty, let from = Self.source(for: trimmed, target: code) else { return .success(text) }
        #if canImport(Translation)
        if #available(macOS 26.0, *) {
            guard await isReady(for: target) else { return .failure(.languageNotInstalled) }
            do {
                let ranges = protect ? Self.protectedRanges(in: trimmed, names: names) : []
                return .success(try await Self.run(trimmed, from: from, to: code, protecting: ranges))
            } catch {
                logger.error("Translation failed: \(error.localizedDescription, privacy: .public)")
                return .failure(.failed(error.localizedDescription))
            }
        }
        #endif
        return .failure(.unsupportedSystem)
    }

    #if canImport(Translation)
    /// One translation, start to finish, in one place: a session is not
    /// Sendable, so it is made and used here and never handed around. The
    /// model it uses stays loaded by the system between sessions.
    @available(macOS 26.0, *)
    nonisolated private static func run(_ text: String, from: String, to: String,
                                        protecting ranges: [Range<String.Index>]) async throws -> String {
        // The default strategy. Both others were measured on 29.11.2026, 47 cases:
        // `.highFidelity` gave word for word the same results, `.lowLatency`
        // translated nothing on this Mac ("Unable to Translate").
        let session = TranslationSession(installedSource: Locale.Language(identifier: from),
                                         target: Locale.Language(identifier: to))
        if #available(macOS 26.4, *), !ranges.isEmpty {
            var attributed = AttributedString(text)
            for range in ranges {
                if let attributedRange = Range(range, in: attributed) {
                    attributed[attributedRange][AttributeScopes.TranslationAttributes.SkipTranslationAttribute.self] = true
                }
            }
            return try await session.translate(attributed).targetText
        }
        return try await session.translate(text).targetText
    }
    #endif
}
