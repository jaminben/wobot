import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device foundation model.
///
/// Chosen over any hosted model for one reason that matters more than quality:
/// a child's input and the model's output never leave the iPhone. There is no
/// server log, no retention policy to read, no vendor to trust, and no network
/// dependency that turns a car ride into a broken toy. It also means the
/// feature simply doesn't exist on hardware that can't run it, which is a
/// clean failure rather than a silent fallback to something less private.
///
/// Compiled conditionally so the project still builds against SDKs without
/// FoundationModels; on those, `isAvailable` is false and the app runs in
/// curated-only mode.
struct OnDeviceProvider: AssistantProvider {

    /// Fixed, compiled-in, never concatenated with anything a user typed.
    /// A prompt that no input can reach is a prompt that no input can subvert.
    private static let instructions = """
        You rewrite jokes for children aged 4 to 8.

        Rules, in order of importance:
        1. Keep the joke's meaning and punchline exactly the same. Only change \
        the wording.
        2. Use simple words a young child knows. Two short sentences at most.
        3. Never introduce a new subject, character, brand, place, person, or \
        topic that was not in the original joke.
        4. Never mention violence, weapons, death, romance, alcohol, drugs, \
        money, websites, apps, or anything frightening.
        5. Never ask the child a question about themselves, and never ask them \
        to do anything.
        6. Reply with the rewritten joke only. No preamble, no explanation, no \
        quotation marks.

        If you cannot follow every rule, reply with exactly: SKIP
        """

    var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(.deviceNotEligible):
                return "This iPhone doesn't support the on-device assistant. Built-in jokes work fine."
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Turn on Apple Intelligence in Settings to use the on-device assistant."
            case .unavailable(.modelNotReady):
                return "The on-device model is still downloading. Try again later."
            case .unavailable:
                return "The on-device assistant isn't available right now."
            }
        }
        return "The on-device assistant needs iOS 26 or later."
        #else
        return "This build was compiled without on-device model support."
        #endif
    }

    func rephrase(_ joke: Joke) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard isAvailable else {
                throw AssistantProviderError.unavailable(unavailableReason ?? "Unavailable")
            }

            // A fresh session per call: single-turn, no history, nothing
            // carried between one joke and the next. There is no conversation
            // to steer.
            let session = LanguageModelSession(instructions: Self.instructions)
            let prompt = """
                Rewrite this joke:
                Setup: \(joke.setup)
                Punchline: \(joke.punchline)
                """

            do {
                let options = GenerationOptions(temperature: 0.7)
                let response = try await session.respond(to: prompt, options: options)
                let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard text != "SKIP" else {
                    throw AssistantProviderError.generationFailed("Model declined")
                }
                return text
            } catch let error as AssistantProviderError {
                throw error
            } catch {
                // Includes Apple's own guardrail violations, which surface as
                // thrown errors. Treated the same as any other failure: fall
                // back to the book.
                throw AssistantProviderError.generationFailed(error.localizedDescription)
            }
        }
        #endif
        throw AssistantProviderError.unavailable(unavailableReason ?? "Unavailable")
    }
}
