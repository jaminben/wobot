import Foundation

enum AssistantProviderError: LocalizedError {
    case unavailable(String)
    case generationFailed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let reason): return reason
        case .generationFailed(let reason): return reason
        }
    }
}

/// The only thing a model is ever asked to do in this app.
///
/// Note what this protocol does *not* have: no `chat`, no `respond(to:)`, no
/// free-text entry point. The single method takes a `Joke` that already exists
/// in the bundled book and returns a re-wording of it. The model cannot
/// introduce a new topic because it is never asked an open question — the
/// surface area is the constraint, not the prompt.
protocol AssistantProvider: Sendable {
    var isAvailable: Bool { get }
    var unavailableReason: String? { get }
    func rephrase(_ joke: Joke) async throws -> String
}

/// Used whenever the assistant is switched off — which is the default, and
/// what every failure path degrades to.
struct DisabledProvider: AssistantProvider {
    var isAvailable: Bool { false }
    var unavailableReason: String? { "The on-device assistant is turned off." }

    func rephrase(_ joke: Joke) async throws -> String {
        throw AssistantProviderError.unavailable("Assistant disabled")
    }
}
