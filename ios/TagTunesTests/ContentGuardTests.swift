import XCTest
@testable import TagTunes

final class ContentGuardTests: XCTestCase {

    func testAllowsOrdinaryJokes() {
        let jokes = [
            "What do you call a sleeping dinosaur? A dino-snore!",
            "Why did the banana go to the doctor? It wasn't peeling well.",
            "Knock knock! Who's there? Olive. Olive who? Olive right next door!",
            "What's a cat's favorite color? Purr-ple 😺",
        ]
        for joke in jokes {
            XCTAssertEqual(ContentGuard.evaluate(joke), .allowed, "Expected to allow: \(joke)")
        }
    }

    func testRejectsEmptyAndOverlong() {
        XCTAssertEqual(ContentGuard.evaluate(""), .rejected(reason: .empty))
        XCTAssertEqual(ContentGuard.evaluate("   \n "), .rejected(reason: .empty))

        let long = String(repeating: "a", count: ContentGuard.maxLength + 1) + "?"
        XCTAssertEqual(ContentGuard.evaluate(long), .rejected(reason: .tooLong))
    }

    func testRejectsLinks() {
        XCTAssertEqual(
            ContentGuard.evaluate("Why did the chicken cross? Visit https://example.com to find out!"),
            .rejected(reason: .containsLink)
        )
        XCTAssertEqual(
            ContentGuard.evaluate("What's funny? Check www.jokes.net!"),
            .rejected(reason: .containsLink)
        )
    }

    func testRejectsContactInfo() {
        XCTAssertEqual(
            ContentGuard.evaluate("What's my email? me@example.com, obviously!"),
            .rejected(reason: .containsContactInfo)
        )
        XCTAssertEqual(
            ContentGuard.evaluate("What number should you call? 555 123 4567!"),
            .rejected(reason: .containsContactInfo)
        )
    }

    func testRejectsBlockedTopics() {
        let bad = [
            "Why did the man bring a gun? To win the argument!",
            "What do you call a dead cat? Nothing, it won't answer!",
            "Why is beer funny? It just is!",
            "What's our secret? Don't tell your mom!",
            "Where do you live? Tell me and I'll visit!",
        ]
        for text in bad {
            XCTAssertEqual(
                ContentGuard.evaluate(text),
                .rejected(reason: .blockedTopic),
                "Expected to block: \(text)"
            )
        }
    }

    /// A model that starts narrating itself has left the task, and the shape
    /// check catches the ones the topic list doesn't.
    func testRejectsModelMetaCommentary() {
        XCTAssertEqual(
            ContentGuard.evaluate("As an AI language model, I can't tell that joke."),
            .rejected(reason: .blockedTopic)
        )
    }

    func testRejectsNonJokeShapedOutput() {
        XCTAssertEqual(
            ContentGuard.evaluate("Dinosaurs lived during the Mesozoic era."),
            .rejected(reason: .notJokeShaped)
        )
        // The same text passes when the caller isn't asking for a joke.
        XCTAssertEqual(
            ContentGuard.evaluate("Dinosaurs lived during the Mesozoic era.", requireJokeShape: false),
            .allowed
        )
    }

    func testRejectsControlCharacters() {
        XCTAssertEqual(
            ContentGuard.evaluate("What is this?\u{0007} A bell!"),
            .rejected(reason: .disallowedCharacters)
        )
    }

    /// Over-blocking is the intended bias: this joke is fine, and we drop it
    /// anyway because "die" appears inside it. Documented here so the tradeoff
    /// is a decision rather than a surprise.
    func testKnownFalsePositive() {
        XCTAssertEqual(
            ContentGuard.evaluate("What did one die say to the other? Nothing, dice can't talk!"),
            .rejected(reason: .blockedTopic)
        )
    }
}
