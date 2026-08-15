import AppIntents
import SwiftUI

/// Siri entry points.
///
/// A second, narrower voice path alongside push-to-talk: these work with the
/// phone locked and across the room, but each one is a fixed, declared intent
/// rather than an open request. Siri does the transcription; the app only ever
/// receives one of these three verbs.
struct TellJokeIntent: AppIntent {
    static var title: LocalizedStringResource = "Tell a joke"
    static var description = IntentDescription("Tells a kid-friendly joke from TagTunes.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let settings = SettingsStore()
        let book = JokeBook()
        let assistant = KidSafeAssistant(book: book, settings: settings)

        guard let delivery = await assistant.tellJoke() else {
            return .result(dialog: "I don't have any jokes turned on right now.")
        }
        return .result(dialog: IntentDialog(stringLiteral: delivery.text))
    }
}

struct StopMusicIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop the music"
    static var description = IntentDescription("Stops whatever TagTunes is playing.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        MusicController().stop()
        return .result()
    }
}

struct ScanCardIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan a card"
    static var description = IntentDescription("Opens TagTunes ready to scan a music card.")
    // NFC scanning needs a foreground session, so this one has to open the app.
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        .result()
    }
}

struct TagTunesShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TellJokeIntent(),
            phrases: [
                "Tell me a joke with \(.applicationName)",
                "\(.applicationName) joke",
            ],
            shortTitle: "Tell a joke",
            systemImageName: "face.smiling.fill"
        )
        AppShortcut(
            intent: StopMusicIntent(),
            phrases: [
                "Stop \(.applicationName)",
                "Stop the music with \(.applicationName)",
            ],
            shortTitle: "Stop",
            systemImageName: "stop.fill"
        )
        AppShortcut(
            intent: ScanCardIntent(),
            phrases: [
                "Scan a card with \(.applicationName)",
                "Open \(.applicationName) cards",
            ],
            shortTitle: "Scan a card",
            systemImageName: "wave.3.right"
        )
    }
}
