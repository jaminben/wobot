import Foundation
import Observation

/// How much freedom the assistant gets. Ordered least to most capable, and
/// the default is the least capable one that still works.
enum AssistantMode: String, Codable, CaseIterable, Identifiable {
    /// No model in the loop at all. Jokes come from the bundled book, voice
    /// commands are matched by grammar. This is the default, and the app is
    /// fully functional here — the model is an enhancement, not a dependency.
    case curatedOnly

    /// Apple's on-device foundation model, used only to *rephrase* or select
    /// from bundled material. Nothing leaves the device. Requires a parent to
    /// turn it on explicitly.
    case onDevice

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .curatedOnly: return "Built-in jokes only"
        case .onDevice: return "On-device assistant"
        }
    }

    var explanation: String {
        switch self {
        case .curatedOnly:
            return "Jokes come from a fixed list that ships with the app. No AI, nothing sent anywhere."
        case .onDevice:
            return "Apple's on-device model can word jokes differently. It runs on this iPhone, works offline, and can only talk about the topics you allow below."
        }
    }
}

@Observable
@MainActor
final class SettingsStore {
    // MARK: Stored settings

    var assistantMode: AssistantMode = .curatedOnly { didSet { save() } }
    var voiceCommandsEnabled: Bool = true { didSet { save() } }
    var libbyHandoffEnabled: Bool = true { didSet { save() } }
    var allowedJokeCategories: Set<JokeCategory> = Set(JokeCategory.allCases) { didSet { save() } }

    /// Hard ceiling on assistant calls per day. Not a cost control — a blast
    /// radius control. If something in the pipeline misbehaves, it misbehaves
    /// a bounded number of times before falling back to the joke book.
    var dailyAssistantLimit: Int = 40 { didSet { save() } }

    /// Require the parent gate before the tag editor opens. On by default:
    /// otherwise a kid holding the phone can repoint every card.
    var requireGateForEditing: Bool = true { didSet { save() } }

    // MARK: Rolling counters

    private(set) var assistantCallsToday: Int = 0
    private var counterDate: Date = .now

    var assistantCallsRemaining: Int {
        max(0, dailyAssistantLimit - assistantCallsToday)
    }

    private let defaults: UserDefaults
    private static let storageKey = "settings.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: - Budget

    /// Consume one unit of the daily assistant budget. Returns false when the
    /// budget is spent, and the caller falls back to curated content.
    func consumeAssistantBudget(now: Date = .now) -> Bool {
        rollCounterIfNeeded(now: now)
        guard assistantCallsToday < dailyAssistantLimit else { return false }
        assistantCallsToday += 1
        save()
        return true
    }

    private func rollCounterIfNeeded(now: Date) {
        if !Calendar.current.isDate(counterDate, inSameDayAs: now) {
            assistantCallsToday = 0
            counterDate = now
        }
    }

    // MARK: - Persistence

    private struct Payload: Codable {
        var assistantMode: AssistantMode
        var voiceCommandsEnabled: Bool
        var libbyHandoffEnabled: Bool
        var allowedJokeCategories: [JokeCategory]
        var dailyAssistantLimit: Int
        var requireGateForEditing: Bool
        var assistantCallsToday: Int
        var counterDate: Date
    }

    private var isLoading = false

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = defaults.data(forKey: Self.storageKey),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return }
        assistantMode = payload.assistantMode
        voiceCommandsEnabled = payload.voiceCommandsEnabled
        libbyHandoffEnabled = payload.libbyHandoffEnabled
        allowedJokeCategories = Set(payload.allowedJokeCategories)
        dailyAssistantLimit = payload.dailyAssistantLimit
        requireGateForEditing = payload.requireGateForEditing
        assistantCallsToday = payload.assistantCallsToday
        counterDate = payload.counterDate
    }

    private func save() {
        guard !isLoading else { return }
        let payload = Payload(
            assistantMode: assistantMode,
            voiceCommandsEnabled: voiceCommandsEnabled,
            libbyHandoffEnabled: libbyHandoffEnabled,
            allowedJokeCategories: Array(allowedJokeCategories),
            dailyAssistantLimit: dailyAssistantLimit,
            requireGateForEditing: requireGateForEditing,
            assistantCallsToday: assistantCallsToday,
            counterDate: counterDate
        )
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
