import Foundation

/// What a scanned tag does.
///
/// Deliberately a closed set. A tag can never carry a free-form instruction —
/// the payload on the sticker is only an identifier, and the identifier is
/// looked up against bindings a parent created in the app. That means a tag
/// someone else wrote and slipped into the toy box cannot make this app do
/// anything except fail to match.
enum TagAction: Codable, Hashable {
    /// Play something from the Apple Music library or catalog.
    case music(MusicRef)

    /// Hand off to Libby. We can open a title; we cannot drive its playback.
    /// See `LibbyBridge` for why.
    case libby(LibbyRef)

    /// Pull a joke from the bundled joke book, optionally letting the
    /// on-device assistant phrase a fresh one when a parent has enabled it.
    case joke(category: JokeCategory)

    /// A tag that has been scanned but not yet given a job. Scanning one opens
    /// the editor (behind the parent gate) instead of playing anything.
    case unassigned
}

extension TagAction {
    var isAssigned: Bool {
        if case .unassigned = self { return false }
        return true
    }

    /// Short, child-readable label. Used on the big buttons and on the
    /// "now playing" banner.
    var displayName: String {
        switch self {
        case .music(let ref): return ref.title
        case .libby(let ref): return ref.title
        case .joke(let category): return category.displayName
        case .unassigned: return "Not set up yet"
        }
    }

    var symbolName: String {
        switch self {
        case .music: return "music.note"
        case .libby: return "books.vertical.fill"
        case .joke: return "face.smiling.fill"
        case .unassigned: return "questionmark.circle"
        }
    }
}

// MARK: - Music

/// A reference to something playable.
///
/// We store the stable MusicKit identifier *and* the human title. The
/// identifier is what we play; the title is what we show, and what we fall
/// back to searching for if the identifier stops resolving (library items get
/// re-issued IDs when a user switches Apple Music accounts, which otherwise
/// silently bricks every card in the box).
struct MusicRef: Codable, Hashable {
    enum Kind: String, Codable {
        case song
        case album
        case playlist
    }

    var kind: Kind
    var identifier: String
    var title: String
    var subtitle: String?
    var artworkURL: URL?

    /// Whether the item came from the user's library rather than the catalog.
    /// Library items are playable without an active subscription; catalog
    /// items are not, and we want to say so plainly rather than fail silently.
    var isLibraryItem: Bool
}

// MARK: - Libby

struct LibbyRef: Codable, Hashable {
    var title: String
    var author: String?
    /// Libby "share" URL, e.g. https://libbyapp.com/library/<library>/... .
    /// Captured by a parent using the share sheet inside Libby; we cannot
    /// synthesize these, because there is no public catalog API.
    var shareURL: URL?
}

// MARK: - Jokes

enum JokeCategory: String, Codable, CaseIterable, Hashable {
    case animals
    case food
    case space
    case knockKnock
    case school
    case any

    var displayName: String {
        switch self {
        case .animals: return "Animal jokes"
        case .food: return "Food jokes"
        case .space: return "Space jokes"
        case .knockKnock: return "Knock knock"
        case .school: return "School jokes"
        case .any: return "Any joke"
        }
    }
}
