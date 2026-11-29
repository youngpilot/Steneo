import FluidAudio
import XCTest
@testable import Steneo

/// Which speech model loads, depending on what is on disk.
final class SpeechModelTests: XCTestCase {

    /// The update case: someone coming from 1.9 has v3 on disk, not Ultra.
    /// They must keep dictating at once and get Ultra without noticing.
    func testAnUpdateKeepsThePreviousModelUntilTheBetterOneIsThere() {
        let plan = TranscriptionService.modelPlan(preferredOnDisk: false, previousOnDisk: true)
        XCTAssertEqual(plan, .init(now: .v3, later: .ultra))
    }

    func testAFreshInstallDownloadsTheBetterModelDirectly() {
        XCTAssertEqual(TranscriptionService.modelPlan(preferredOnDisk: false, previousOnDisk: false),
                       .init(now: .ultra, later: nil), "nobody should download v3 first and Ultra afterwards")
    }

    func testOnceTheBetterModelIsThereNothingElseIsLoaded() {
        XCTAssertEqual(TranscriptionService.modelPlan(preferredOnDisk: true, previousOnDisk: true), .init(now: .ultra, later: nil))
        XCTAssertEqual(TranscriptionService.modelPlan(preferredOnDisk: true, previousOnDisk: false), .init(now: .ultra, later: nil))
    }

    func testTheSettingsNameTheModel() {
        XCTAssertEqual(TranscriptionService.displayName(of: .ultra), "Parakeet Ultra")
        XCTAssertEqual(TranscriptionService.displayName(of: .v3), "Parakeet v3")
    }

    // MARK: - The switch itself, with the real models

    /// The update path for real: v3 first, Ultra in the background, and a
    /// transcription in between that must work. Both models have to be on this
    /// Mac already; nothing is downloaded and nothing on disk is touched.
    @MainActor
    func testTheSwitchHappensWhileDictationKeepsWorking() async throws {
        try XCTSkipUnless(
            AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3), version: .v3)
                && AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .ultra), version: .ultra),
            "needs both speech models on this Mac")
        let service = TranscriptionService()
        service.modelPlanForTesting = .init(now: .v3, later: .ultra)
        try await service.loadModel()
        XCTAssertEqual(service.speechModelName, "Parakeet v3", "the previous model answers at once")
        XCTAssertTrue(service.isUpgradingSpeechModel)

        // Dictating during the switch: 2 s of a tone, no words, through the path a recording takes.
        service.beginCapturing()
        await service.startTranscription()
        let tone = (0..<32_000).map { sinf(Float($0) * 0.03) * 0.05 }
        _ = await service.stopTranscription(rawSamples: tone, rate: 16_000)
        XCTAssertNotEqual(service.lastFailure, .asrError, "the model must answer during the switch")

        let deadline = Date().addingTimeInterval(60)
        while service.isUpgradingSpeechModel, Date() < deadline {
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertFalse(service.isUpgradingSpeechModel, "the switch did not finish within a minute")
        XCTAssertEqual(service.speechModelName, "Parakeet Ultra")

        service.beginCapturing()
        await service.startTranscription()
        _ = await service.stopTranscription(rawSamples: tone, rate: 16_000)
        XCTAssertNotEqual(service.lastFailure, .asrError, "and the new model must answer after it")
    }
}
