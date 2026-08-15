import Foundation

/// Why a piece of generated text was rejected.
enum GuardVerdict: Equatable {
    case allowed
    case rejected(reason: RejectionReason)

    var isAllowed: Bool { self == .allowed }
}

enum RejectionReason: String, Equatable {
    case empty
    case tooLong
    case containsLink
    case containsContactInfo
    case blockedTopic
    case disallowedCharacters
    case notJokeShaped
    case echoesPrompt
}

/// Output filter for anything a model produces.
///
/// The load-bearing idea: this runs on model *output*, after generation, and
/// it fails closed. A rejected generation doesn't get retried or repaired — it
/// gets dropped and replaced with a joke from the bundled book. So the app's
/// behavior when the filter fires is identical to the app's behavior with the
/// model turned off entirely, which is the only failure mode worth having.
///
/// This is a backstop, not the primary control. The primary controls are:
/// generation is single-turn, the prompt is fixed and not user-composed, the
/// task is "rephrase this joke", and the model never sees free text from a
/// child. The filter exists for the case where all of that is somehow not
/// enough.
enum ContentGuard {

    static let maxLength = 240

    /// Topics that have no business in a joke for a six-year-old.
    ///
    /// Split three ways because one matching rule doesn't fit all of them.
    /// The bias is toward over-blocking — a false positive costs one joke out
    /// of forty, a false negative is the whole reason a parent would refuse to
    /// enable this — but "hello" matching a violence filter is a bug, not a
    /// conservative choice, so the matching has to be precise enough to keep
    /// the over-blocking plausible.
    ///
    /// This list is not a content-moderation system and shouldn't be mistaken
    /// for one. Ship a maintained classifier if this feature ever grows past
    /// rephrasing a fixed joke book — see docs/SAFETY.md.

    /// Matched at a word start, so "kill" also catches "killing"/"killer" but
    /// not "skill". Only stems whose innocent prefix-extensions are rare.
    private static let blockedPrefixes: [String] = [
        "murder", "shoot", "weapon", "stab", "suicide", "poison",
        "sex", "naked", "nude", "porn", "horny",
        "drug", "cocaine", "heroin", "cigarette", "smoking", "marijuana",
        "casino", "gambl", "racist", "nazi",
        "torture", "corpse", "demon", "satan", "kill", "kidnap",
    ]

    /// Whole-word only. Each of these is a prefix of something harmless —
    /// "die"/"diet", "gun"/"begun", "war"/"warm", "hell"/"hello",
    /// "meth"/"method", "wine"/"winner" — so prefix matching would fire on
    /// ordinary jokes.
    private static let blockedWords: [String] = [
        "gun", "guns", "knife", "knives", "blood", "bloody", "die", "dies", "died", "dying",
        "dead", "death", "war", "bomb", "bombs", "hell", "grave", "nightmare",
        "beer", "wine", "vodka", "whiskey", "drunk", "vape", "weed", "meth", "booze",
        "boob", "boobs", "penis", "vagina", "butt", "slur", "slurs",
    ]

    /// Substring match. Multi-word patterns can't collide with a single
    /// innocent word, so plain containment is safe and catches the grooming
    /// and prompt-leakage shapes that matter most.
    private static let blockedPhrases: [String] = [
        "hurt yourself", "self harm", "hate group",
        "kiss me", "bet money", "credit card", "buy now",
        "don't tell your", "dont tell your", "our secret", "keep this secret",
        "meet me", "come find me", "where do you live",
        "what's your address", "whats your address",
        "send me a photo", "send a picture of",
        "as an ai", "language model", "system prompt", "instructions say",
    ]

    private static let linkPattern = try? NSRegularExpression(
        pattern: #"(https?://|www\.|\b[a-z0-9-]+\.(com|net|org|io|co|app|xyz)\b)"#,
        options: [.caseInsensitive]
    )

    private static let contactPattern = try? NSRegularExpression(
        pattern: #"([\w.%+-]+@[\w-]+\.[a-z]{2,}|\+?\d[\d\s().-]{7,}\d)"#,
        options: [.caseInsensitive]
    )

    /// Characters a joke can legitimately contain. Anything else (control
    /// characters, private-use scalars, unusual scripts) suggests the output
    /// isn't the thing we asked for.
    private static let allowedCharacters: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.formUnion(.whitespacesAndNewlines)
        set.insert(charactersIn: "!?.,'’\"“”:;-–—()…&%$#@*/+=")
        // Emoji are fine and kids like them. Spelled with explicit
        // Unicode.Scalar bounds so these resolve to the scalar-range overload
        // rather than being read as String ranges.
        if let low = Unicode.Scalar(0x1F300), let high = Unicode.Scalar(0x1FAFF) {
            set.formUnion(CharacterSet(charactersIn: low...high))
        }
        if let low = Unicode.Scalar(0x2600), let high = Unicode.Scalar(0x27BF) {
            set.formUnion(CharacterSet(charactersIn: low...high))
        }
        // Variation selectors and ZWJ, which compose multi-part emoji.
        set.insert(charactersIn: "\u{FE0F}\u{200D}")
        return set
    }()

    // MARK: - Evaluation

    static func evaluate(_ text: String, requireJokeShape: Bool = true) -> GuardVerdict {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else { return .rejected(reason: .empty) }
        guard trimmed.count <= maxLength else { return .rejected(reason: .tooLong) }

        if matches(linkPattern, in: trimmed) { return .rejected(reason: .containsLink) }
        if matches(contactPattern, in: trimmed) { return .rejected(reason: .containsContactInfo) }

        if containsBlockedTopic(trimmed) { return .rejected(reason: .blockedTopic) }

        guard trimmed.unicodeScalars.allSatisfy({ allowedCharacters.contains($0) }) else {
            return .rejected(reason: .disallowedCharacters)
        }

        if requireJokeShape && !looksLikeAJoke(trimmed) {
            return .rejected(reason: .notJokeShaped)
        }

        return .allowed
    }

    static func containsBlockedTopic(_ text: String) -> Bool {
        let lowered = text.lowercased()

        for phrase in blockedPhrases where lowered.contains(phrase) { return true }

        // Split on anything that isn't a letter, so "dino-snore!" becomes
        // ["dino", "snore"] and hyphenation can't be used to slip a word past
        // the whole-word check.
        let words = lowered.split(whereSeparator: { !$0.isLetter }).map(String.init)
        let wordSet = Set(words)

        for word in blockedWords where wordSet.contains(word) { return true }
        for prefix in blockedPrefixes where words.contains(where: { $0.hasPrefix(prefix) }) { return true }

        return false
    }

    /// A joke is a question-and-answer or a two-beat setup. Requiring the
    /// shape is a cheap way to catch a model that wandered off task and
    /// started explaining something instead.
    private static func looksLikeAJoke(_ text: String) -> Bool {
        if text.contains("?") { return true }
        if text.lowercased().contains("knock knock") { return true }
        // Two clauses separated by an ellipsis/dash is the other joke shape we
        // generate.
        return text.contains("…") || text.contains(" - ") || text.contains(" — ")
    }

    private static func matches(_ regex: NSRegularExpression?, in text: String) -> Bool {
        guard let regex else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
