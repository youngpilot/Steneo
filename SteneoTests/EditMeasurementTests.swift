import XCTest
@testable import Steneo

/// Runs the voice-edit measurement and prints its report. A measurement, not a
/// test, so it only runs when asked for:
///
///     TEST_RUNNER_STENEO_MEASURE=edit xcodebuild test -only-testing:SteneoTests/EditMeasurementTests
final class EditMeasurementTests: XCTestCase {
    @MainActor
    func testVoiceEditsInGermanAndEnglish() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STENEO_MEASURE"] == "edit",
                          "a measurement, not a test: run it with TEST_RUNNER_STENEO_MEASURE=edit")
        VoiceEditService.structured = ProcessInfo.processInfo.environment["STENEO_EDIT_PLAIN"] != "1"
        let report = await EditMeasurement.run()
        print("EDIT-MEASUREMENT-BEGIN\n\(report)\nEDIT-MEASUREMENT-END")
    }
}
