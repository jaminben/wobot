import Foundation

/// Stable identity of a physical tag.
///
/// Two ways a sticker can identify itself, and we support both because they
/// have opposite tradeoffs:
///
/// - `.hardware` — the factory UID burned into the chip. Works on a blank
///   sticker straight out of the bag, cannot be cloned by a kid with a phone,
///   but is only readable in a foreground `NFCTagReaderSession`, so the app
///   must already be open.
/// - `.written` — a UUID we wrote into an NDEF record as a `tagtunes://` URL.
///   Requires a one-time write, but iOS will scan it in the background and
///   launch the app, so a tap on a locked phone starts the music.
///
/// The setup flow writes an NDEF payload when the tag allows it and falls back
/// to the hardware UID when it doesn't, so both kinds coexist in one box.
enum TagIdentifier: Codable, Hashable, Comparable {
    case hardware(uid: String)
    case written(id: UUID)
}

extension TagIdentifier {
    /// Canonical string form. Also what we write into the tag's URL, and the
    /// dictionary key in the on-disk store — so its stability matters.
    var rawValue: String {
        switch self {
        case .hardware(let uid): return "uid:\(uid)"
        case .written(let id): return "tag:\(id.uuidString)"
        }
    }

    init?(rawValue: String) {
        if rawValue.hasPrefix("uid:") {
            let uid = String(rawValue.dropFirst(4))
            guard let normalized = TagIdentifier.normalizeUID(uid) else { return nil }
            self = .hardware(uid: normalized)
        } else if rawValue.hasPrefix("tag:") {
            guard let uuid = UUID(uuidString: String(rawValue.dropFirst(4))) else { return nil }
            self = .written(id: uuid)
        } else {
            return nil
        }
    }

    /// Build from the raw bytes Core NFC hands back for a tag's UID.
    init?(uidBytes: Data) {
        // NTAG21x are 7 bytes; older MIFARE Classic are 4. Anything outside
        // that range is not a tag we know how to identify, and guessing would
        // mean two different stickers could collide onto one binding.
        guard (4...10).contains(uidBytes.count) else { return nil }
        let hex = uidBytes.map { String(format: "%02X", $0) }.joined()
        self = .hardware(uid: hex)
    }

    /// Uppercase, strip the separators people paste in from tag-reader apps.
    static func normalizeUID(_ uid: String) -> String? {
        let stripped = uid
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .uppercased()
        guard !stripped.isEmpty, stripped.count % 2 == 0 else { return nil }
        guard stripped.allSatisfy({ $0.isHexDigit }) else { return nil }
        return stripped
    }

    /// Short form for the UI — a full 14-character hex string is noise on a
    /// settings row.
    var shortDisplay: String {
        switch self {
        case .hardware(let uid): return String(uid.suffix(6))
        case .written(let id): return String(id.uuidString.prefix(6))
        }
    }

    static func < (lhs: TagIdentifier, rhs: TagIdentifier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - Deep links

/// The `tagtunes://tag/<rawValue>` URL we write onto tags and register in
/// `CFBundleURLTypes`, so a background scan launches straight into playback.
enum TagDeepLink {
    static let scheme = "tagtunes"

    static func url(for identifier: TagIdentifier) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "tag"
        components.path = "/\(identifier.rawValue)"
        return components.url
    }

    /// Parse a URL that arrived from a background NFC scan or a deep link.
    ///
    /// Anything we don't recognize returns nil and is dropped. A URL is
    /// untrusted input — it came off a sticker that anyone could have written
    /// — so it may only ever name a binding, never describe one.
    static func identifier(from url: URL) -> TagIdentifier? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        guard url.host?.lowercased() == "tag" else { return nil }
        let raw = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        guard !raw.isEmpty else { return nil }
        return TagIdentifier(rawValue: raw)
    }
}
