import Foundation
import MusicKit
import Observation
import OSLog

enum MusicError: LocalizedError {
    case notAuthorized
    case subscriptionRequired(title: String)
    case notFound(title: String)
    case playbackFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            return "TagTunes needs permission to use Apple Music. A grown-up can turn it on in Settings."
        case .subscriptionRequired(let title):
            return "“\(title)” needs an Apple Music subscription to play."
        case .notFound(let title):
            return "Couldn't find “\(title)” anymore. A grown-up may need to set this card up again."
        case .playbackFailed(let detail):
            return "Couldn't start playing: \(detail)"
        }
    }
}

/// Drives playback.
///
/// Uses `SystemMusicPlayer`, not `ApplicationMusicPlayer`, on purpose: the ask
/// was for music to play "in the Music app". `SystemMusicPlayer` hands the
/// queue to Music itself, so the Lock Screen controls, CarPlay, HomePod
/// handoff, and the Music app's own Now Playing all show the right thing, and
/// playback survives TagTunes being killed. The cost is that we're sharing a
/// queue with whatever else the user does in Music — which is the correct
/// trade for a device the whole family uses.
@Observable
@MainActor
final class MusicController {
    private(set) var authorizationStatus: MusicAuthorization.Status = MusicAuthorization.currentStatus
    private(set) var hasActiveSubscription: Bool = false
    private(set) var nowPlayingTitle: String?
    private(set) var lastError: String?

    private let player = SystemMusicPlayer.shared
    private let logger = Logger(subsystem: "com.example.tagtunes", category: "Music")
    /// Lives for the app's lifetime. Not cancelled in `deinit` — a
    /// MainActor-isolated property can't be touched from a non-isolated
    /// `deinit`, and this controller is never torn down anyway.
    private var subscriptionTask: Task<Void, Never>?

    var isPlaying: Bool {
        player.state.playbackStatus == .playing
    }

    init() {
        observeSubscription()
    }

    // MARK: - Authorization

    @discardableResult
    func requestAuthorization() async -> MusicAuthorization.Status {
        let status = await MusicAuthorization.request()
        authorizationStatus = status
        return status
    }

    private func observeSubscription() {
        subscriptionTask = Task { [weak self] in
            for await subscription in MusicSubscription.subscriptionUpdates {
                guard let self else { return }
                await MainActor.run {
                    self.hasActiveSubscription = subscription.canPlayCatalogContent
                }
            }
        }
    }

    // MARK: - Playback

    func play(_ ref: MusicRef) async {
        lastError = nil

        guard authorizationStatus == .authorized || await requestAuthorization() == .authorized else {
            lastError = MusicError.notAuthorized.localizedDescription
            return
        }

        // Catalog content on a lapsed subscription fails deep inside MusicKit
        // with an opaque error. Check first so we can say something a parent
        // can act on.
        if !ref.isLibraryItem && !hasActiveSubscription {
            lastError = MusicError.subscriptionRequired(title: ref.title).localizedDescription
            return
        }

        do {
            try await enqueueAndPlay(ref)
            nowPlayingTitle = ref.title
        } catch let error as MusicError {
            lastError = error.localizedDescription
            logger.error("Playback failed: \(error.localizedDescription, privacy: .public)")
        } catch {
            lastError = MusicError.playbackFailed(error.localizedDescription).localizedDescription
            logger.error("Playback failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Resolve and enqueue.
    ///
    /// Spelled out per item kind rather than generically. MusicKit's request
    /// types have different generic constraints (`MusicLibraryRequest` wants
    /// `MusicLibraryRequestable`, the catalogue request wants
    /// `MusicCatalogResource`) and the search responses expose one concrete
    /// collection per kind, so a generic version ends up a pile of casts that
    /// is harder to read and easier to break than three explicit branches.
    private func enqueueAndPlay(_ ref: MusicRef) async throws {
        let id = MusicItemID(ref.identifier)

        switch ref.kind {
        case .song:
            guard let song = try await resolveSong(id: id, ref: ref) else {
                throw MusicError.notFound(title: ref.title)
            }
            player.queue = [song]
        case .album:
            guard let album = try await resolveAlbum(id: id, ref: ref) else {
                throw MusicError.notFound(title: ref.title)
            }
            player.queue = [album]
        case .playlist:
            guard let playlist = try await resolvePlaylist(id: id, ref: ref) else {
                throw MusicError.notFound(title: ref.title)
            }
            player.queue = [playlist]
        }

        try await player.prepareToPlay()
        try await player.play()
    }

    // Each resolver tries the stored ID first, then a title search.
    //
    // The fallback matters more than it looks: library IDs are not stable
    // across an Apple Music account change or a library re-sync, and a stale ID
    // would silently brick every card in the box at once. One extra request on
    // the unhappy path is a cheap way to keep a shoebox of cards working.

    private func resolveSong(id: MusicItemID, ref: MusicRef) async throws -> Song? {
        if ref.isLibraryItem {
            var request = MusicLibraryRequest<Song>()
            request.filter(matching: \.id, equalTo: id)
            if let match = try await request.response().items.first { return match }

            var search = MusicLibrarySearchRequest(term: ref.title, types: [Song.self])
            search.limit = 1
            return try await search.response().songs.first
        } else {
            let request = MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: [id])
            if let match = try await request.response().items.first { return match }

            var search = MusicCatalogSearchRequest(term: ref.title, types: [Song.self])
            search.limit = 1
            return try await search.response().songs.first
        }
    }

    private func resolveAlbum(id: MusicItemID, ref: MusicRef) async throws -> Album? {
        if ref.isLibraryItem {
            var request = MusicLibraryRequest<Album>()
            request.filter(matching: \.id, equalTo: id)
            if let match = try await request.response().items.first { return match }

            var search = MusicLibrarySearchRequest(term: ref.title, types: [Album.self])
            search.limit = 1
            return try await search.response().albums.first
        } else {
            let request = MusicCatalogResourceRequest<Album>(matching: \.id, memberOf: [id])
            if let match = try await request.response().items.first { return match }

            var search = MusicCatalogSearchRequest(term: ref.title, types: [Album.self])
            search.limit = 1
            return try await search.response().albums.first
        }
    }

    private func resolvePlaylist(id: MusicItemID, ref: MusicRef) async throws -> Playlist? {
        if ref.isLibraryItem {
            var request = MusicLibraryRequest<Playlist>()
            request.filter(matching: \.id, equalTo: id)
            if let match = try await request.response().items.first { return match }

            var search = MusicLibrarySearchRequest(term: ref.title, types: [Playlist.self])
            search.limit = 1
            return try await search.response().playlists.first
        } else {
            let request = MusicCatalogResourceRequest<Playlist>(matching: \.id, memberOf: [id])
            if let match = try await request.response().items.first { return match }

            var search = MusicCatalogSearchRequest(term: ref.title, types: [Playlist.self])
            search.limit = 1
            return try await search.response().playlists.first
        }
    }

    // MARK: - Transport

    func pause() {
        player.pause()
    }

    func resume() async {
        do { try await player.play() } catch {
            lastError = MusicError.playbackFailed(error.localizedDescription).localizedDescription
        }
    }

    func stop() {
        player.stop()
        nowPlayingTitle = nil
    }

    func skipToNext() async {
        try? await player.skipToNextEntry()
    }

    func skipToPrevious() async {
        try? await player.skipToPreviousEntry()
    }
}
