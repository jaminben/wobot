import Foundation
import SwiftUI
import AVFoundation
import Observation
import OSLog

/// Wires the pieces together and owns the "what happens when a tag is tapped"
/// decision. Views stay dumb; this is the only place that knows the app has
/// more than one kind of action.
@Observable
@MainActor
final class AppEnvironment {
    let bindings: BindingStore
    let settings: SettingsStore
    let music: MusicController
    let jokeBook: JokeBook
    let assistant: KidSafeAssistant
    let parentGate: ParentGate
    let speech: SpeechListener
    let tagReader: TagReader

    /// Transient, child-facing status line. Errors here are phrased for a
    /// six-year-old; the detail a parent needs lives in Settings.
    private(set) var statusMessage: String?
    private(set) var currentJoke: JokeDelivery?
    /// A scanned tag with no action yet — the UI offers to set it up.
    private(set) var pendingUnassignedTag: TagIdentifier?

    private let synthesizer = AVSpeechSynthesizer()
    private let logger = Logger(subsystem: "com.example.tagtunes", category: "App")
    private var statusClearTask: Task<Void, Never>?

    init(
        bindings: BindingStore = BindingStore(),
        settings: SettingsStore = SettingsStore()
    ) {
        self.bindings = bindings
        self.settings = settings
        self.music = MusicController()
        let book = JokeBook()
        self.jokeBook = book
        self.assistant = KidSafeAssistant(book: book, settings: settings)
        self.parentGate = ParentGate()
        self.speech = SpeechListener()
        self.tagReader = TagReader()

        speech.onTranscript = { [weak self] transcript in
            Task { @MainActor in await self?.handleTranscript(transcript) }
        }
    }

    // MARK: - Tag handling

    /// Foreground scan, triggered by the big "Scan a card" button.
    func scanTag() async {
        do {
            let result = try await tagReader.scan()
            await handleTag(result.identifier)
        } catch TagScanError.cancelled {
            // Not an error worth showing.
        } catch {
            setStatus(error.localizedDescription)
        }
    }

    /// Entry point shared by foreground scans, background NDEF scans, and
    /// deep links. Everything converges here so a tag behaves identically
    /// however it was read.
    func handleTag(_ id: TagIdentifier) async {
        guard let binding = bindings.binding(for: id) else {
            // An unknown tag is not an error — it's a new card. But setting it
            // up is a parent action, so it waits behind the gate.
            bindings.registerIfNeeded(id)
            pendingUnassignedTag = id
            setStatus("That's a new card! Ask a grown-up to set it up.")
            return
        }

        guard binding.action.isAssigned else {
            pendingUnassignedTag = id
            setStatus("That card doesn't have a song yet.")
            return
        }

        bindings.recordPlay(of: id)
        await perform(binding.action)
    }

    func clearPendingTag() {
        pendingUnassignedTag = nil
    }

    func dismissJoke() {
        currentJoke = nil
        stopSpeaking()
    }

    // MARK: - Actions

    func perform(_ action: TagAction) async {
        switch action {
        case .music(let ref):
            setStatus("Playing \(ref.title)")
            await music.play(ref)
            if let error = music.lastError { setStatus(error) }

        case .libby(let ref):
            guard settings.libbyHandoffEnabled else {
                setStatus("Library books are turned off right now.")
                return
            }
            switch await LibbyBridge.open(ref) {
            case .openedInApp:
                setStatus("Opening \(ref.title) in Libby")
            case .openedInBrowser:
                setStatus("Libby isn't installed, so I opened the website.")
            case .failed(let message):
                setStatus(message)
            }

        case .joke(let category):
            await tellJoke(category: category)

        case .unassigned:
            setStatus("That card doesn't have a song yet.")
        }
    }

    func tellJoke(category: JokeCategory = .any) async {
        guard let delivery = await assistant.tellJoke(category: category) else {
            setStatus("No jokes are turned on right now.")
            return
        }
        currentJoke = delivery
        speak(delivery.text)
    }

    // MARK: - Voice

    func handleTranscript(_ transcript: String) async {
        guard settings.voiceCommandsEnabled else { return }

        guard let command = CommandGrammar.parse(transcript) else {
            // The deliberate dead end. An unmatched phrase is dropped, not
            // forwarded to anything that might try to be helpful about it.
            setStatus("I didn't catch that. Try “play music” or “tell me a joke”.")
            return
        }
        await execute(command)
    }

    func execute(_ command: VoiceCommand) async {
        switch command {
        case .play:
            if music.isPlaying { setStatus("Already playing!") } else { await music.resume() }
        case .pause:
            music.pause()
            setStatus("Paused")
        case .stop:
            music.stop()
            setStatus("Stopped")
        case .next:
            await music.skipToNext()
        case .previous:
            await music.skipToPrevious()
        case .louder:
            SystemVolume.nudge(by: +0.1)
        case .quieter:
            SystemVolume.nudge(by: -0.1)
        case .whatIsPlaying:
            let title = music.nowPlayingTitle ?? "nothing right now"
            setStatus("Playing \(title)")
            speak("This is \(title)")
        case .joke(let category):
            await tellJoke(category: category)
        case .openLibby:
            guard settings.libbyHandoffEnabled else {
                setStatus("Library books are turned off right now.")
                return
            }
            _ = await LibbyBridge.openShelf()
        case .playNamed(let name):
            await playNamed(name)
        case .help:
            setStatus("Try: " + CommandGrammar.examplePhrases.prefix(3).joined(separator: ", "))
        }
    }

    /// Resolve a spoken name against existing cards only.
    ///
    /// Fuzzy in exactly one direction — a spoken phrase can be a prefix or
    /// substring of a card's name — and never a search of the wider music
    /// catalogue. "Play something scary" can only ever match a card a parent
    /// already made.
    private func playNamed(_ name: String) async {
        let needle = CommandGrammar.normalize(name)
        let candidates = bindings.assignedBindings

        let match = candidates.first { binding in
            let haystack = CommandGrammar.normalize(binding.displayName)
            return haystack == needle || haystack.contains(needle) || needle.contains(haystack)
        }

        guard let match else {
            setStatus("I don't have a card called “\(name)”.")
            return
        }
        bindings.recordPlay(of: match.tagID)
        await perform(match.action)
    }

    // MARK: - Speech output

    private func speak(_ text: String) {
        // Jokes read over music are unintelligible; duck the music first.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        utterance.postUtteranceDelay = 0.2
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    // MARK: - Status

    func setStatus(_ message: String?) {
        statusMessage = message
        statusClearTask?.cancel()
        guard message != nil else { return }
        statusClearTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self.statusMessage = nil
        }
    }
}
