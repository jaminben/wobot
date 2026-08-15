import Foundation
import Observation
import OSLog

/// Persistent map of tag -> action.
///
/// Deliberately a plain JSON file rather than SwiftData/CloudKit: the whole
/// dataset is a few dozen rows a parent typed in once, and a corrupt store
/// means every card in the house stops working. A file we can read, back up,
/// and hand-repair is worth more here than sync.
@Observable
@MainActor
final class BindingStore {
    private(set) var bindings: [TagIdentifier: TagBinding] = [:]
    private(set) var loadError: String?

    private let fileURL: URL
    private let logger = Logger(subsystem: "com.example.tagtunes", category: "BindingStore")

    /// Sorted for stable display — dictionary order would reshuffle the list
    /// on every launch.
    var sortedBindings: [TagBinding] {
        bindings.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.tagID < rhs.tagID
        }
    }

    var assignedBindings: [TagBinding] {
        sortedBindings.filter { $0.action.isAssigned }
    }

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? BindingStore.defaultFileURL()
        load()
    }

    static func defaultFileURL() -> URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("bindings.json")
    }

    // MARK: - Reads

    func binding(for id: TagIdentifier) -> TagBinding? {
        bindings[id]
    }

    // MARK: - Writes

    @discardableResult
    func upsert(_ binding: TagBinding) -> TagBinding {
        bindings[binding.tagID] = binding
        save()
        return binding
    }

    /// Record a scan of a tag we've never seen. Returns the existing binding
    /// if there is one, so scanning is idempotent.
    @discardableResult
    func registerIfNeeded(_ id: TagIdentifier) -> TagBinding {
        if let existing = bindings[id] { return existing }
        return upsert(TagBinding(tagID: id))
    }

    func setAction(_ action: TagAction, for id: TagIdentifier) {
        var binding = bindings[id] ?? TagBinding(tagID: id)
        binding.action = action
        upsert(binding)
    }

    func setNickname(_ nickname: String?, for id: TagIdentifier) {
        guard var binding = bindings[id] else { return }
        binding.nickname = nickname
        upsert(binding)
    }

    func recordPlay(of id: TagIdentifier, at date: Date = .now) {
        guard var binding = bindings[id] else { return }
        binding.lastPlayedAt = date
        binding.playCount += 1
        upsert(binding)
    }

    func remove(_ id: TagIdentifier) {
        bindings.removeValue(forKey: id)
        save()
    }

    func removeAll() {
        bindings.removeAll()
        save()
    }

    // MARK: - Persistence

    /// On-disk shape. Keyed by `TagIdentifier.rawValue` because JSON object
    /// keys must be strings, and because a readable key makes the file
    /// hand-repairable.
    private struct Payload: Codable {
        var version: Int
        var bindings: [String: TagBinding]
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let payload = try decoder.decode(Payload.self, from: data)

            var loaded: [TagIdentifier: TagBinding] = [:]
            for (key, binding) in payload.bindings {
                // A key we can't parse means a store written by a newer
                // version, or a corrupted row. Skip the row rather than
                // failing the whole load — one bad card should not take the
                // other twenty with it.
                guard let id = TagIdentifier(rawValue: key) else {
                    logger.warning("Skipping unparseable tag key: \(key, privacy: .public)")
                    continue
                }
                loaded[id] = binding
            }
            bindings = loaded
            loadError = nil
        } catch {
            // Keep the unreadable file around so it can be recovered; starting
            // empty and overwriting it would destroy the only copy.
            logger.error("Failed to load bindings: \(error.localizedDescription, privacy: .public)")
            loadError = error.localizedDescription
            archiveCorruptStore()
        }
    }

    private func save() {
        do {
            let payload = Payload(
                version: 1,
                bindings: Dictionary(uniqueKeysWithValues: bindings.map { ($0.key.rawValue, $0.value) })
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(payload)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            logger.error("Failed to save bindings: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func archiveCorruptStore() {
        let backup = fileURL.deletingLastPathComponent()
            .appendingPathComponent("bindings.corrupt.json")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: fileURL, to: backup)
    }
}
