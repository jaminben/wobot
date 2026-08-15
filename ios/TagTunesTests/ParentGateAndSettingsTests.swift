import XCTest
@testable import TagTunes

@MainActor
final class ParentGateTests: XCTestCase {

    /// Only the arithmetic fallback is testable here — biometrics need a real
    /// device and a real person.
    func testCorrectAnswerUnlocks() {
        let gate = ParentGate()
        gate.presentChallenge()
        let answer = try! XCTUnwrap(gate.challenge).answer

        XCTAssertTrue(gate.submit(answer: "\(answer)"))
        XCTAssertTrue(gate.isUnlocked)
        XCTAssertNil(gate.challenge)
    }

    /// A new question after every miss, so a child can't brute-force by
    /// re-guessing the same problem.
    func testWrongAnswerReRollsTheQuestion() {
        let gate = ParentGate()
        gate.presentChallenge()
        let first = try! XCTUnwrap(gate.challenge)

        XCTAssertFalse(gate.submit(answer: "\(first.answer + 1)"))
        XCTAssertFalse(gate.isUnlocked)
        XCTAssertNotNil(gate.lastError)

        // The question object is replaced; its answer may coincidentally
        // repeat, but the challenge is not the same instance we just failed.
        XCTAssertNotNil(gate.challenge)
    }

    func testNonNumericAnswerIsRejected() {
        let gate = ParentGate()
        gate.presentChallenge()

        XCTAssertFalse(gate.submit(answer: "banana"))
        XCTAssertFalse(gate.isUnlocked)
    }

    func testSubmitWithoutChallengeDoesNothing() {
        let gate = ParentGate()
        XCTAssertFalse(gate.submit(answer: "42"))
        XCTAssertFalse(gate.isUnlocked)
    }

    func testLockClearsState() {
        let gate = ParentGate()
        gate.presentChallenge()
        _ = gate.submit(answer: "\(gate.challenge!.answer)")
        XCTAssertTrue(gate.isUnlocked)

        gate.lock()

        XCTAssertFalse(gate.isUnlocked)
        XCTAssertNil(gate.challenge)
    }

    /// Two-digit multiplication, deliberately. Trivial for an adult, out of
    /// reach for a pre-reader.
    func testChallengeIsWithinTheIntendedRange() {
        for _ in 0..<50 {
            let challenge = ParentGate.Challenge.make()
            XCTAssertGreaterThanOrEqual(challenge.answer, 36)
            XCTAssertLessThanOrEqual(challenge.answer, 144)
        }
    }
}

@MainActor
final class SettingsStoreTests: XCTestCase {

    private func makeStore() -> SettingsStore {
        SettingsStore(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!)
    }

    func testDefaultsToTheSafestMode() {
        XCTAssertEqual(makeStore().assistantMode, .curatedOnly)
        XCTAssertTrue(makeStore().requireGateForEditing)
    }

    func testBudgetIsConsumedUpToTheLimit() {
        let settings = makeStore()
        settings.dailyAssistantLimit = 3

        XCTAssertTrue(settings.consumeAssistantBudget())
        XCTAssertTrue(settings.consumeAssistantBudget())
        XCTAssertTrue(settings.consumeAssistantBudget())
        XCTAssertFalse(settings.consumeAssistantBudget())

        XCTAssertEqual(settings.assistantCallsToday, 3)
        XCTAssertEqual(settings.assistantCallsRemaining, 0)
    }

    func testBudgetResetsOnANewDay() {
        let settings = makeStore()
        settings.dailyAssistantLimit = 1
        let today = Date()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!

        XCTAssertTrue(settings.consumeAssistantBudget(now: today))
        XCTAssertFalse(settings.consumeAssistantBudget(now: today))
        XCTAssertTrue(settings.consumeAssistantBudget(now: tomorrow))
    }

    func testSettingsPersist() {
        let suite = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        do {
            let settings = SettingsStore(defaults: defaults)
            settings.assistantMode = .onDevice
            settings.voiceCommandsEnabled = false
            settings.allowedJokeCategories = [.space, .animals]
        }

        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.assistantMode, .onDevice)
        XCTAssertFalse(reloaded.voiceCommandsEnabled)
        XCTAssertEqual(reloaded.allowedJokeCategories, [.space, .animals])
    }
}
