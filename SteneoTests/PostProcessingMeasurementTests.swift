import XCTest
@testable import Steneo

/// Runs the audit of Cleanup "AI" and Format "Paragraphs"/"Bullets" and prints
/// its report. A measurement, not a test, so it only runs when asked for:
///
///     TEST_RUNNER_STENEO_MEASURE=postprocess xcodebuild test -only-testing:SteneoTests/PostProcessingMeasurementTests
final class PostProcessingMeasurementTests: XCTestCase {
    @MainActor
    func testWhatTheLanguageModelDoesToDictation() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STENEO_MEASURE"] == "postprocess",
                          "a measurement, not a test: run it with TEST_RUNNER_STENEO_MEASURE=postprocess")
        let report = await PostProcessingMeasurement.run()
        print("POSTPROCESS-MEASUREMENT-BEGIN\n\(report)\nPOSTPROCESS-MEASUREMENT-END")
    }
}
