import XCTest
@testable import Steneo

/// Runs the translation measurement and prints its report. A measurement, not a
/// test, so it only runs when asked for:
///
///     TEST_RUNNER_STENEO_MEASURE=translate xcodebuild test -only-testing:SteneoTests/TranslationMeasurementTests
final class TranslationMeasurementTests: XCTestCase {
    @MainActor
    func testTranslatingDictation() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STENEO_MEASURE"] == "translate",
                          "a measurement, not a test: run it with TEST_RUNNER_STENEO_MEASURE=translate")
        let report = await TranslationMeasurement.run()
        print("TRANSLATE-MEASUREMENT-BEGIN\n\(report)\nTRANSLATE-MEASUREMENT-END")
    }
}
