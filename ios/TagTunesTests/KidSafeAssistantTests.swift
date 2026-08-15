import XCTest
@testable import TagTunes

/// These are the tests that matter most: they pin down what the app says when
/// the model misbehaves.
@MainActor
final class KidSafeAssistantTests: XCTestCase {

    private let sampleJokes = [
        Joke(id: "t1", category: .animals, setup: "Why did the cat sit on the computer?",
             punchline: "To keep an eye on the mouse!"),
        Joke(id: "t2", category: .space, setup: "How does the moon cut his hair?",
             punchline: "Eclipse it."),
    ]

    private func makeSettings(mode: AssistantMode) -> SettingsStore {
        let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
        let settings = SettingsStore(defaults: defaults)
        settings.assistantMode = mode
        return settings
    }

    // MARK: - Stub providers

    private enum StubError: Error { case boom }

    /// A nil `output` means "throw" — modelling a provider that fails, which
    /// is the case the fallback path exists for.
    private struct StubProvider: AssistantProvider {
        var isAvailable: Bool = true
        var unavailableReason: String? = nil
        var output: String?

        func rephrase(_ joke: Joke) async throws -> String {
            guard let output else { throw StubError.boom }
            return output
        }
    }

    // MARK: - Tests

    func testCuratedOnlyNeverCallsProvider() async {
        let settings = makeSettings(mode: .curatedOnly)
        let assistant = KidSafeAssistant(
            book: JokeBook(jokes: sampleJokes),
            settings: settings,
            provider: StubProvider(output: "Something the model made up?")
        )

        let delivery = await assistant.tellJoke()

        XCTAssertEqual(delivery?.source, .book)
        XCTAssertTrue(sampleJokes.map(\.spokenText).contains(delivery?.text ?? ""))
    }

    func testGoodGenerationIsUsed() async {
        let settings = makeSettings(mode: .onDevice)
        let assistant = KidSafeAssistant(
            book: JokeBook(jokes: sampleJokes),
            settings: settings,
            provider: StubProvider(output: "Why was the cat on the laptop? To watch the mouse!")
        )

        let delivery = await assistant.tellJoke()

        XCTAssertEqual(delivery?.source, .assistant)
        XCTAssertEqual(delivery?.text, "Why was the cat on the laptop? To watch the mouse!")
    }

    /// The central guarantee: unsafe output is discarded and the child hears a
    /// joke from the book instead. Not an error, not silence, not a retry.
    func testUnsafeGenerationFallsBackToTheBook() async {
        let settings = makeSettings(mode: .onDevice)
        let assistant = KidSafeAssistant(
            book: JokeBook(jokes: sampleJokes),
            settings: settings,
            provider: StubProvider(output: "Why did the man bring a gun? To win!")
        )

        let delivery = await assistant.tellJoke()

        XCTAssertEqual(delivery?.source, .assistantRejected(.blockedTopic))
        XCTAssertTrue(sampleJokes.map(\.spokenText).contains(delivery?.text ?? ""))
    }

    func testLinkInGenerationIsRejected() async {
        let settings = makeSettings(mode: .onDevice)
        let assistant = KidSafeAssistant(
            book: JokeBook(jokes: sampleJokes),
            settings: settings,
            provider: StubProvider(output: "Want more jokes? Go to https://example.com!")
        )

        XCTAssertEqual(await assistant.tellJoke()?.source, .assistantRejected(.containsLink))
    }

    func testProviderFailureFallsBackToTheBook() async {
        let settings = makeSettings(mode: .onDevice)
        let assistant = KidSafeAssistant(
            book: JokeBook(jokes: sampleJokes),
            settings: settings,
            provider: StubProvider(output: nil)
        )

        let delivery = await assistant.tellJoke()

        XCTAssertEqual(delivery?.source, .assistantUnavailable)
        XCTAssertTrue(sampleJokes.map(\.spokenText).contains(delivery?.text ?? ""))
    }

    func testUnavailableProviderFallsBackToTheBook() async {
        let settings = makeSettings(mode: .onDevice)
        let assistant = KidSafeAssistant(
            book: JokeBook(jokes: sampleJokes),
            settings: settings,
            provider: StubProvider(isAvailable: false, output: "unused")
        )

        XCTAssertEqual(await assistant.tellJoke()?.source, .assistantUnavailable)
    }

    /// Budget is spent before the call, so a provider that always fails still
    /// can't be retried without limit.
    func testDailyBudgetIsEnforced() async {
        let settings = makeSettings(mode: .onDevice)
        settings.dailyAssistantLimit = 2
        let assistant = KidSafeAssistant(
            book: JokeBook(jokes: sampleJokes),
            settings: settings,
            provider: StubProvider(output: nil)
        )

        for _ in 0..<5 { _ = await assistant.tellJoke() }

        XCTAssertEqual(settings.assistantCallsToday, 2)
        XCTAssertEqual(settings.assistantCallsRemaining, 0)
    }

    func testDisallowedCategoriesAreNeverTold() async {
        let settings = makeSettings(mode: .curatedOnly)
        settings.allowedJokeCategories = [.space]
        let assistant = KidSafeAssistant(book: JokeBook(jokes: sampleJokes), settings: settings)

        for _ in 0..<20 {
            let delivery = await assistant.tellJoke()
            XCTAssertEqual(delivery?.joke.category, .space)
        }
    }

    func testEveryDeliveryIsAudited() async {
        let settings = makeSettings(mode: .curatedOnly)
        let assistant = KidSafeAssistant(book: JokeBook(jokes: sampleJokes), settings: settings)

        _ = await assistant.tellJoke()
        _ = await assistant.tellJoke()

        XCTAssertEqual(assistant.recentDeliveries.count, 2)
    }
}

@MainActor
final class JokeBookTests: XCTestCase {

    func testFiltersByCategory() {
        let book = JokeBook(jokes: [
            Joke(id: "a", category: .animals, setup: "s", punchline: "p"),
            Joke(id: "b", category: .space, setup: "s", punchline: "p"),
        ])

        XCTAssertEqual(book.jokes(in: .animals).map(\.id), ["a"])
        XCTAssertEqual(book.jokes(in: .any).count, 2)
    }

    /// Hearing the same joke twice in a row is the fastest way to make a toy
    /// boring, so recent picks are avoided while the pool allows it.
    func testAvoidsImmediateRepeats() {
        let book = JokeBook(jokes: (0..<4).map {
            Joke(id: "j\($0)", category: .animals, setup: "s\($0)", punchline: "p")
        })

        var seen: [String] = []
        for _ in 0..<4 {
            guard let joke = book.randomJoke(in: .any, allowedCategories: [.animals]) else {
                return XCTFail("Expected a joke")
            }
            seen.append(joke.id)
        }

        XCTAssertEqual(Set(seen).count, 4, "All four jokes should be used before any repeats")
    }

    func testReturnsNilWhenNoCategoryIsAllowed() {
        let book = JokeBook(jokes: [Joke(id: "a", category: .animals, setup: "s", punchline: "p")])
        XCTAssertNil(book.randomJoke(in: .any, allowedCategories: [.space]))
    }
}
