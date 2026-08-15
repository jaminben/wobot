import Foundation
import MusicKit
import Observation

/// Content picker backing the parent's "what should this card play?" screen.
///
/// Library-first, catalogue-second. A playlist a parent already curated is
/// almost always the right answer for a kid's card, and it plays without a
/// subscription — so it's what we show before any search box.
@Observable
@MainActor
final class MusicLibraryBrowser {
    private(set) var playlists: [MusicRef] = []
    private(set) var albums: [MusicRef] = []
    private(set) var searchResults: [MusicRef] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private var searchTask: Task<Void, Never>?

    func loadLibrary() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        guard await MusicAuthorization.request() == .authorized else {
            errorMessage = MusicError.notAuthorized.localizedDescription
            return
        }

        do {
            var playlistRequest = MusicLibraryRequest<Playlist>()
            playlistRequest.limit = 100
            let playlistResponse = try await playlistRequest.response()
            playlists = playlistResponse.items.map { playlist in
                MusicRef(
                    kind: .playlist,
                    identifier: playlist.id.rawValue,
                    title: playlist.name,
                    subtitle: playlist.curatorName,
                    artworkURL: playlist.artwork?.url(width: 200, height: 200),
                    isLibraryItem: true
                )
            }

            var albumRequest = MusicLibraryRequest<Album>()
            albumRequest.limit = 100
            let albumResponse = try await albumRequest.response()
            albums = albumResponse.items.map { album in
                MusicRef(
                    kind: .album,
                    identifier: album.id.rawValue,
                    title: album.title,
                    subtitle: album.artistName,
                    artworkURL: album.artwork?.url(width: 200, height: 200),
                    isLibraryItem: true
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Debounced catalogue search. Cancels in flight so fast typing doesn't
    /// queue up a request per keystroke.
    func search(_ term: String) {
        searchTask?.cancel()
        let trimmed = term.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            searchResults = []
            return
        }

        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            await self.performSearch(trimmed)
        }
    }

    private func performSearch(_ term: String) async {
        do {
            var request = MusicCatalogSearchRequest(term: term, types: [Song.self, Album.self, Playlist.self])
            request.limit = 15
            let response = try await request.response()
            guard !Task.isCancelled else { return }

            var results: [MusicRef] = []
            results += response.playlists.map {
                MusicRef(kind: .playlist, identifier: $0.id.rawValue, title: $0.name,
                         subtitle: $0.curatorName, artworkURL: $0.artwork?.url(width: 200, height: 200),
                         isLibraryItem: false)
            }
            results += response.albums.map {
                MusicRef(kind: .album, identifier: $0.id.rawValue, title: $0.title,
                         subtitle: $0.artistName, artworkURL: $0.artwork?.url(width: 200, height: 200),
                         isLibraryItem: false)
            }
            results += response.songs.map {
                MusicRef(kind: .song, identifier: $0.id.rawValue, title: $0.title,
                         subtitle: $0.artistName, artworkURL: $0.artwork?.url(width: 200, height: 200),
                         isLibraryItem: false)
            }
            searchResults = results
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}
