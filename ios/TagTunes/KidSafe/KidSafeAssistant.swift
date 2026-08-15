import Foundation
import Observation
import OSLog

/// What the app decided to say, and where it came from.
struct JokeDelivery: Equatable {
    enum Source: Equatable {
        case book
        case assistant
        /// The assistant produced something the guard rejected; this is the
        /// book joke we said instead.
        case assistantRejected(RejectionReason)
        /// The assistant failed or was out of budget.
        case assistantUnavailable
    }

    var text: String
    var source: Source
    var joke: Joke
}

/// Chooses a joke and, when a parent has allowed it, lets the on-device model
/// re-word it.
///
/// The pipeline is: pick from the book → maybe rephrase → filter the result →
/// keep it or throw it away. The book joke is chosen *first* and kept as the
/// fallback, so there is always a good answer in hand before the model is
/// consulted. The model can only improve the wording or be ignored; it can
/// never be the reason the app has nothing to say.
@Observable
@MainActor
final class KidSafeAssistant {
    private let book: JokeBook
    private let settings: SettingsStore
    private let logger = Logger(subsystem: "com.example.tagtunes", category: "Assistant")

    /// Parent-facing audit trail. Kept in memory only — a log of what a child
    /// was told is itself sensitive, and it has no business outliving the app
    /// session or syncing anywhere.
    private(set) var recentDeliveries: [JokeDelivery] = []
    private let auditLimit = 50

    private var providerOverride: AssistantProvider?

    init(book: JokeBook, settings: SettingsStore, provider: AssistantProvider? = nil) {
        self.book = book
        self.settings = settings
        self.providerOverride = provider
    }

    private var provider: AssistantProvider {
        if let providerOverride { return providerOverride }
        switch settings.assistantMode {
        case .curatedOnly: return DisabledProvider()
        case .onDevice: return OnDeviceProvider()
        }
    }

    /// Parent-settings copy: why the on-device option is greyed out.
    var providerStatus: String? {
        OnDeviceProvider().unavailableReason
    }

    func tellJoke(category: JokeCategory = .any) async -> JokeDelivery? {
        guard let joke = book.randomJoke(
            in: category,
            allowedCategories: settings.allowedJokeCategories
        ) else {
            return nil
        }

        let delivery = await deliver(joke)
        record(delivery)
        return delivery
    }

    private func deliver(_ joke: Joke) async -> JokeDelivery {
        let fallback = JokeDelivery(text: joke.spokenText, source: .book, joke: joke)

        guard settings.assistantMode != .curatedOnly else { return fallback }

        let provider = self.provider
        guard provider.isAvailable else {
            return JokeDelivery(text: joke.spokenText, source: .assistantUnavailable, joke: joke)
        }

        // Budget is consumed before the call, not after, so a hanging or
        // crashing provider still can't be retried without limit.
        guard settings.consumeAssistantBudget() else {
            logger.info("Daily assistant budget exhausted; using book text")
            return JokeDelivery(text: joke.spokenText, source: .assistantUnavailable, joke: joke)
        }

        do {
            let generated = try await provider.rephrase(joke)

            switch ContentGuard.evaluate(generated) {
            case .allowed:
                // One last check the guard can't make on its own: a model that
                // just echoed our prompt back isn't a rephrasing.
                guard !isEcho(generated, of: joke) else {
                    return JokeDelivery(text: joke.spokenText, source: .assistantRejected(.echoesPrompt), joke: joke)
                }
                return JokeDelivery(text: generated, source: .assistant, joke: joke)

            case .rejected(let reason):
                logger.notice("Guard rejected generation: \(reason.rawValue, privacy: .public)")
                return JokeDelivery(text: joke.spokenText, source: .assistantRejected(reason), joke: joke)
            }
        } catch {
            logger.info("Assistant failed: \(error.localizedDescription, privacy: .public)")
            return JokeDelivery(text: joke.spokenText, source: .assistantUnavailable, joke: joke)
        }
    }

    private func isEcho(_ text: String, of joke: Joke) -> Bool {
        let normalized = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.contains("setup:") || normalized.contains("punchline:")
    }

    private func record(_ delivery: JokeDelivery) {
        recentDeliveries.append(delivery)
        if recentDeliveries.count > auditLimit {
            recentDeliveries.removeFirst(recentDeliveries.count - auditLimit)
        }
    }

    func clearAudit() {
        recentDeliveries.removeAll()
    }
}
