import XCTest
@testable import Steneo

/// Tests for the deterministic (non-AI) cleanup path — the rule-based fallback
/// used when Apple Foundation Models isn't available. The Foundation Models path
/// needs the on-device model and isn't unit-tested here.
@MainActor
final class TextCleanupTests: XCTestCase {
    func testRemovesFillerWords() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup("um hello uh world"), "Hello world")
    }

    func testKeepsRealWordsLikeAndGermanEr() {
        // "like" and German "er" (= he) carry meaning — must never be dropped.
        XCTAssertEqual(TextCleanupService.deterministicCleanup("I like it"), "I like it")
        XCTAssertEqual(TextCleanupService.deterministicCleanup("er ähm geht"), "Er geht")
    }

    func testCapitalizesSentences() {
        XCTAssertEqual(
            TextCleanupService.deterministicCleanup("hello. world! how are you?"),
            "Hello. World! How are you?")
    }

    func testCollapsesWhitespace() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup("hello    world"), "Hello world")
    }

    func testTrimsSpaceBeforePunctuation() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup("hello , world ."), "Hello, world.")
    }

    func testFillerWithTrailingComma() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup("well um, that works"), "Well that works")
    }

    func testEmptyAndWhitespaceOnly() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup(""), "")
        XCTAssertEqual(TextCleanupService.deterministicCleanup("   "), "")
    }

    func testAlreadyCleanTextUnchanged() {
        XCTAssertEqual(
            TextCleanupService.deterministicCleanup("This is already clean."),
            "This is already clean.")
    }

    func testCapitalizingSentencesIdempotent() {
        let s = "Hello world. This is fine."
        XCTAssertEqual(TextCleanupService.capitalizingSentences(s), s)
    }

    // MARK: - Found by the translation measurement, 29.11.2026

    /// "um" is a filler in English and a word in German.
    func testGermanUmIsAWordNotAFiller() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup("Der Termin ist am 15. Dezember um 14:30 Uhr."),
                       "Der Termin ist am 15. Dezember um 14:30 Uhr.")
        XCTAssertEqual(TextCleanupService.deterministicCleanup("Ich rufe an, um das zu klären."),
                       "Ich rufe an, um das zu klären.")
        XCTAssertEqual(TextCleanupService.deterministicCleanup("Ähm, es geht um die Rechnung."),
                       "Es geht um die Rechnung.", "the German filler goes, the German word stays")
    }

    func testEnglishUmIsStillAFiller() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup("Um, I think we should ship it today."),
                       "I think we should ship it today.")
    }

    /// A dot inside an address or a file name does not end a sentence.
    func testAddressesAndFileNamesKeepTheirCapitals() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup("Schick es an julian@example.com bitte."),
                       "Schick es an julian@example.com bitte.")
        XCTAssertEqual(TextCleanupService.deterministicCleanup("Unsere Website ist steneo.app, schau sie dir an."),
                       "Unsere Website ist steneo.app, schau sie dir an.")
        XCTAssertEqual(TextCleanupService.deterministicCleanup("Ändere release.sh auf 1.10."),
                       "Ändere release.sh auf 1.10.")
    }

    /// Counter-check: a real sentence end still gets its capital.
    func testASentenceEndStillCapitalizes() {
        XCTAssertEqual(TextCleanupService.capitalizingSentences("Das passt. und dann gehen wir."),
                       "Das passt. Und dann gehen wir.")
        XCTAssertEqual(TextCleanupService.capitalizingSentences("Wirklich?ja"), "Wirklich?ja",
                       "no space, no new sentence")
    }

    // MARK: - Settings from before 1.10

    /// "ai" (Apple's language model, removed in 1.10) becomes filler removal:
    /// whoever had it wanted cleanup and keeps the safe part of it.
    func testStoredCleanupValuesMap() {
        XCTAssertEqual(CleanupMode(stored: "ai"), .rules)
        XCTAssertEqual(CleanupMode(stored: "rules"), .rules)
        XCTAssertEqual(CleanupMode(stored: "off"), .off)
        XCTAssertEqual(CleanupMode(stored: "something else"), .off, "unknown means leave the text alone")
    }

    /// Decoding goes through the same mapping, so a stored "ai" never throws.
    func testDecodingTheRemovedModeDoesNotThrow() throws {
        let decoded = try JSONDecoder().decode([CleanupMode].self, from: Data(#"["ai","rules","off"]"#.utf8))
        XCTAssertEqual(decoded, [.rules, .rules, .off])
    }

    func testOnlyTwoModesAreOffered() {
        XCTAssertEqual(CleanupMode.allCases.map(\.label), ["Off", "Remove fillers"])
    }

    func testRemovesExpandedAndRepeatedFillers() {
        XCTAssertEqual(TextCleanupService.deterministicCleanup("erm okay, öhm done"), "Okay, done")
        XCTAssertEqual(TextCleanupService.deterministicCleanup("uh uh hello"), "Hello")
    }
}
