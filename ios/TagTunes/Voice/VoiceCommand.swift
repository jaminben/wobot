import Foundation

/// The complete set of things a child can say to this app.
///
/// This being an enum rather than a string is the entire security model for
/// voice. Speech is transcribed on-device, matched against a fixed grammar,
/// and either becomes one of these cases or is discarded. There is no path
/// from a microphone to a language model, so there is nothing to jailbreak by
/// talking to it.
enum VoiceCommand: Equatable {
    case play
    case pause
    case stop
    case next
    case previous
    case louder
    case quieter
    case whatIsPlaying
    case joke(JokeCategory)
    case openLibby
    /// "Play the dinosaur one" — resolved against existing tag nicknames only.
    /// Never a free-text search, so it can't be used to summon arbitrary
    /// content.
    case playNamed(String)
    case help
}
