// NOT SHIPPED. Debug builds only, for `EditMeasurement`.
//
// Voice edits ("select text, say 'shorter'") on Apple's on-device model failed
// their gate on 29.11.2026, macOS 27.2: 24 German and English cases, three
// prompt variants. Read by hand, about 15 of 24 were good. The rest:
// - "kürzer" did not shorten a German email in any of the three rounds;
// - "friendlier" / "freundlicher" mostly changed nothing, once the opposite;
// - in every round one result came back in the other language, unasked;
// - one "polite refusal" turned down the phone call instead of the offer.
// Translations and grammar fixes were good in all three rounds.
//
// Re-run when Apple's model changes:
//   TEST_RUNNER_STENEO_MEASURE=edit xcodebuild test -only-testing:SteneoTests/EditMeasurementTests
// (TEST_RUNNER_STENEO_EDIT_PLAIN=1 for plain-text answers instead of a typed field.)
#if DEBUG
import Foundation
import NaturalLanguage
import os
#if canImport(FoundationModels)
import FoundationModels
#endif

private let logger = Logger(subsystem: "com.youngpilot.Steneo", category: "VoiceEdit")

#if canImport(FoundationModels)
/// Guided generation: the model fills one typed field, so there is no room for
/// "Here is the shorter version:" in front of the text.
@available(macOS 26.0, *)
@Generable
struct EditedText {
    @Guide(description: "The text after the instruction has been applied to it. No preamble, no quotes, no commentary.")
    var text: String
}
#endif

/// Rewrites a piece of text the way a spoken instruction asks: "kürzer",
/// "more formal", "auf Englisch", "als Stichpunkte".
///
/// Runs on Apple's on-device model (macOS 26 with Apple Intelligence). The
/// text never leaves the Mac. Where the model is not available, there is no
/// fallback: a rewrite either happens properly or not at all.
@MainActor
final class VoiceEditService {
    static let shared = VoiceEditService()

    enum Failure: Error, Equatable {
        /// Apple Intelligence is off, not supported on this Mac, or still downloading.
        case unavailable
        case nothingToEdit
        /// The model threw; the text is left as it was.
        case modelFailed(String)
        /// The model answered, but with something that is not an edit of the text.
        case rejected(String)
    }

    /// Guided generation (one typed field) or plain text. Measured both ways.
    static var structured = true

    var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    /// The rewritten text, or why there is none. Never changes anything itself.
    func edit(_ text: String, instruction: String) async -> Result<String, Failure> {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let order = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !order.isEmpty else { return .failure(.nothingToEdit) }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            return await editWithModel(source, instruction: order)
        }
        #endif
        return .failure(.unavailable)
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private func editWithModel(_ text: String, instruction: String) async -> Result<String, Failure> {
        let session = LanguageModelSession(instructions: Self.instructions)
        let options = GenerationOptions(
            samplingMode: .greedy,
            maximumResponseTokens: min(3000, max(200, text.count * 2)))
        // The instruction comes last: a small model follows what it read last.
        let prompt = """
        Text:
        \(text)

        Instruction: \(instruction)
        Apply the instruction to the text above and give back the result.
        """
        do {
            let edited: String
            if Self.structured {
                edited = Self.tidy(try await session.respond(to: prompt, generating: EditedText.self, options: options).content.text)
            } else {
                edited = Self.tidy(try await session.respond(to: prompt, options: options).content)
            }
            if let reason = Self.rejection(of: edited, for: text) {
                logger.warning("Voice edit rejected: \(reason, privacy: .public)")
                return .failure(.rejected(reason))
            }
            return .success(edited)
        } catch {
            logger.error("Voice edit failed: \(error.localizedDescription, privacy: .public)")
            return .failure(.modelFailed(error.localizedDescription))
        }
    }

    private static let instructions = """
    You are a writing assistant. You receive a text and an instruction, in German or English, and you rewrite the text so that it follows the instruction. The result must actually follow the instruction: "shorter" means clearly fewer words, "more formal" means a clearly more formal tone, a translation means the whole text in the other language.
    Keep the language of the text unless the instruction asks for a translation. Keep names, numbers, dates and prices. Do not answer questions that are in the text and do not add facts.
    Output only the rewritten text.
    """
    #endif

    /// Small repairs a model's answer sometimes needs: a leading "Here is…:"
    /// line, quotes around the whole text, stray whitespace.
    static func tidy(_ output: String) -> String {
        var text = TextCleanupService.stripPreamble(output).trimmingCharacters(in: .whitespacesAndNewlines)
        // A single paragraph that starts like a list item is not a list.
        if !text.contains("\n"), text.hasPrefix("- ") { text = String(text.dropFirst(2)) }
        let quotePairs: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("„", "“"), ("'", "'"), ("«", "»")]
        for (open, close) in quotePairs where text.count > 2 && text.first == open && text.last == close {
            let inner = text.dropFirst().dropLast()
            // Only when the quotes wrap everything, not when the text starts and ends with a quotation.
            if !inner.contains(open), !inner.contains(close) {
                text = String(inner).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }

    /// Why an answer is not an edit of the text, or nil when it is one.
    /// Deliberately loose: it catches misfires, not style.
    static func rejection(of edited: String, for original: String) -> String? {
        if edited.isEmpty { return "empty" }
        if edited.count > max(300, original.count * 4) { return "far longer than the text (\(edited.count) vs \(original.count))" }
        return nil
    }
}
#endif
