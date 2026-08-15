import Foundation

/// Deterministic transcript -> command matching.
///
/// No model, no embeddings, no fuzzy scoring that can drift. A phrase either
/// appears in the table below or the app says it didn't catch that. This is
/// the difference between "voice control" and "an open microphone wired to an
/// assistant", and it's the property that makes the feature safe to leave on
/// for a six-year-old.
enum CommandGrammar {

    // MARK: - Phrase tables

    /// Order matters. Longer, more specific phrases are checked before the
    /// short ones they contain, so "next song" doesn't get eaten by "song".
    private static let exactish: [(phrases: [String], command: VoiceCommand)] = [
        (["what is playing", "whats playing", "what song is this", "what is this song",
          "who is this", "what are we listening to"], .whatIsPlaying),

        (["next song", "next track", "skip this", "skip song", "next one", "next", "skip"], .next),

        (["previous song", "last song", "go back", "play it again", "again", "previous", "back"], .previous),

        (["turn it up", "turn up", "louder", "volume up", "more volume"], .louder),
        (["turn it down", "turn down", "quieter", "softer", "volume down", "less volume"], .quieter),

        (["stop the music", "stop music", "turn it off", "stop", "quiet", "shh", "shush", "be quiet"], .stop),
        (["pause the music", "pause music", "pause", "hold on", "wait"], .pause),

        (["keep playing", "start the music", "start music", "play music", "play", "go", "resume"], .play),

        (["open libby", "libby", "my library book", "library book", "read my book",
          "story time", "audiobook", "audio book"], .openLibby),

        (["what can you do", "what can i say", "help", "commands"], .help),
    ]

    /// Joke phrasing, split out because each one carries a category.
    private static let jokeCategories: [(phrases: [String], category: JokeCategory)] = [
        (["knock knock joke", "knock knock"], .knockKnock),
        (["animal joke", "joke about animals", "joke about an animal"], .animals),
        (["food joke", "joke about food"], .food),
        (["space joke", "joke about space", "joke about planets"], .space),
        (["school joke", "joke about school"], .school),
        (["tell me a joke", "tell me another joke", "another joke", "say something funny",
          "make me laugh", "tell a joke", "joke"], .any),
    ]

    /// Words that follow "play" but mean a transport command, not a title.
    private static let transportWords: Set<String> = [
        "music", "it", "something", "some", "songs", "song", "a", "the", "more", "again", "please",
    ]

    // MARK: - Parsing

    /// Match a transcript to a command, or return nil.
    ///
    /// `nil` is a first-class outcome: the app tells the child it didn't
    /// understand and stops. It never guesses, and it never escalates to
    /// anything smarter.
    static func parse(_ transcript: String) -> VoiceCommand? {
        let text = normalize(transcript)
        guard !text.isEmpty else { return nil }

        // Jokes first, longest phrase wins, so "joke about space" picks the
        // space category rather than the generic "joke" row.
        var bestJoke: (length: Int, category: JokeCategory)?
        for entry in jokeCategories {
            for phrase in entry.phrases where contains(text, phrase) {
                if bestJoke == nil || phrase.count > bestJoke!.length {
                    bestJoke = (phrase.count, entry.category)
                }
            }
        }
        if let bestJoke { return .joke(bestJoke.category) }

        // "play <something>" where <something> names a card.
        if let named = namedPlayTarget(in: text) {
            return .playNamed(named)
        }

        // Longest matching phrase across the whole table wins, so "next song"
        // beats "next" regardless of which row it sits in.
        var best: (length: Int, command: VoiceCommand)?
        for entry in exactish {
            for phrase in entry.phrases where contains(text, phrase) {
                if best == nil || phrase.count > best!.length {
                    best = (phrase.count, entry.command)
                }
            }
        }
        return best?.command
    }

    /// Extract the title-ish remainder of a "play X" utterance.
    private static func namedPlayTarget(in text: String) -> String? {
        let leadIns = ["play the", "play me the", "play me", "put on the", "put on", "i want to hear", "play"]
        for leadIn in leadIns {
            guard text == leadIn || text.hasPrefix(leadIn + " ") else { continue }
            var remainder = String(text.dropFirst(leadIn.count))
                .trimmingCharacters(in: .whitespaces)

            // "play the dinosaur one" -> "dinosaur"
            for suffix in [" one", " card", " song", " please"] where remainder.hasSuffix(suffix) {
                remainder = String(remainder.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            }

            let words = remainder.split(separator: " ").map(String.init)
            guard !words.isEmpty else { return nil }
            // Every word being filler means this was a bare "play some music".
            guard !words.allSatisfy({ transportWords.contains($0) }) else { return nil }
            return remainder
        }
        return nil
    }

    // MARK: - Normalization

    /// Lowercase, drop punctuation, collapse whitespace, and fold the
    /// contractions and homophones on-device dictation reliably produces.
    static func normalize(_ input: String) -> String {
        var text = input.lowercased()

        let substitutions: [(String, String)] = [
            ("’", "'"),
            ("what's", "whats"),
            ("let's", "lets"),
            ("don't", "dont"),
            ("nocking", "knocking"),
            ("nock nock", "knock knock"),
            ("libbie", "libby"),
            ("liby", "libby"),
        ]
        for (from, to) in substitutions {
            text = text.replacingOccurrences(of: from, with: to)
        }

        let allowed = CharacterSet.alphanumerics.union(.whitespaces)
        text = String(String.UnicodeScalarView(text.unicodeScalars.filter { allowed.contains($0) }))

        return text
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Whole-phrase containment. Substring matching alone would let "stop"
    /// fire on "stopwatch".
    private static func contains(_ text: String, _ phrase: String) -> Bool {
        if text == phrase { return true }
        let haystack = " \(text) "
        return haystack.contains(" \(phrase) ")
    }

    // MARK: - Help text

    static let examplePhrases = [
        "Play music",
        "Stop",
        "Next song",
        "Tell me a joke",
        "Knock knock",
        "What's playing?",
        "Open Libby",
    ]
}
