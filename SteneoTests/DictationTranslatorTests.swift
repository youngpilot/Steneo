import XCTest
@testable import Steneo

/// The rules around translating a dictation. The translation itself is
/// Apple's and is measured, not unit-tested (`TranslationMeasurement`).
final class DictationTranslatorTests: XCTestCase {

    func testAGermanDictationIsTranslatedIntoEnglish() {
        XCTAssertEqual(DictationTranslator.source(for: "Ich bin in zehn Minuten da, fang ruhig schon ohne mich an.", target: "en"), "de")
    }

    /// An English sentence spoken into an "English" app is not translated again.
    func testTextAlreadyInTheTargetLanguageIsLeftAlone() {
        XCTAssertNil(DictationTranslator.source(for: "Let's pick this up again next week, once the numbers are in.", target: "en"))
        XCTAssertNil(DictationTranslator.source(for: "Wir sehen uns morgen im Büro, dann besprechen wir alles.", target: "de"))
    }

    /// "OK" is not clearly either language: it goes through the translator,
    /// which leaves it as it is, rather than being guessed at here.
    func testAnUnclearShortTextIsTranslatedFromTheOtherLanguage() {
        XCTAssertNil(DictationTranslator.language(of: "OK"))
        XCTAssertEqual(DictationTranslator.source(for: "OK", target: "en"), "de")
    }

    func testOnlyListedNamesAreProtected() {
        let text = "Der Mülllotse und RecordingManager laufen auf steneo.app."
        let protected = DictationTranslator.protectedRanges(in: text, names: ["Mülllotse"]).map { String(text[$0]) }
        XCTAssertEqual(protected, ["Mülllotse"], "code and addresses are kept by the translator itself; marking them broke a sentence")
    }

    func testNamesAreFoundInAnyCapitalsAndOverlapsAreMergedOnce() {
        let text = "spielvibe pro empfiehlt Spielvibe Pro."
        let protected = DictationTranslator.protectedRanges(in: text, names: ["Spielvibe", "Spielvibe Pro"]).map { String(text[$0]) }
        XCTAssertEqual(protected, ["spielvibe pro", "Spielvibe Pro"])
    }

    func testTheTargetsAndTheirCodes() {
        XCTAssertNil(TranslationTarget.none.code)
        XCTAssertEqual(TranslationTarget.english.code, "en")
        XCTAssertEqual(TranslationTarget.german.code, "de")
    }

    /// Profiles saved by 1.9 have no language. They must load, as "as spoken",
    /// and not throw the user's whole profile list away.
    func testAProfileFromAnEarlierVersionLoadsAsSpoken() throws {
        let old = #"{"name":"Email","cleanupMode":"ai","formatMode":"paragraphs","insertionMode":"auto","prefixText":"","suffixText":""}"#
        let profile = try JSONDecoder().decode(OutputProfile.self, from: Data(old.utf8))
        XCTAssertEqual(profile.translateTo, .none)
        XCTAssertEqual(profile.cleanupMode, .ai)
    }

    func testALanguageSurvivesSavingAndLoading() throws {
        let profile = OutputProfile(name: "Slack", cleanupMode: .rules, formatMode: .none, insertionMode: .auto, translateTo: .english)
        let loaded = try JSONDecoder().decode(OutputProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(loaded.translateTo, .english)
    }

    func testEveryFailureSaysTheDictationWasNotLost() {
        for failure in [DictationTranslator.Failure.languageNotInstalled, .unsupportedSystem, .failed("x")] {
            XCTAssertTrue(RecordingManager.translationFailureMessage(failure).hasPrefix("Not translated"))
        }
    }
}
