import Foundation

/// The pairing of a physical sticker to an action.
struct TagBinding: Codable, Hashable, Identifiable {
    /// Stable identity of the physical tag. See `TagIdentifier`.
    var tagID: TagIdentifier
    var action: TagAction
    /// Parent-chosen name, e.g. "Dinosaur card". Falls back to the action name.
    var nickname: String?
    var createdAt: Date
    var lastPlayedAt: Date?
    var playCount: Int

    var id: TagIdentifier { tagID }

    init(
        tagID: TagIdentifier,
        action: TagAction = .unassigned,
        nickname: String? = nil,
        createdAt: Date = .now,
        lastPlayedAt: Date? = nil,
        playCount: Int = 0
    ) {
        self.tagID = tagID
        self.action = action
        self.nickname = nickname
        self.createdAt = createdAt
        self.lastPlayedAt = lastPlayedAt
        self.playCount = playCount
    }

    var displayName: String {
        if let nickname, !nickname.trimmingCharacters(in: .whitespaces).isEmpty {
            return nickname
        }
        return action.displayName
    }
}
