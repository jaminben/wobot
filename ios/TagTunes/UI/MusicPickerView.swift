import SwiftUI

struct MusicPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: MusicRef?

    @State private var browser = MusicLibraryBrowser()
    @State private var searchText = ""

    var body: some View {
        List {
            if let error = browser.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            if !searchText.isEmpty {
                Section("Apple Music") {
                    ForEach(browser.searchResults, id: \.identifier) { ref in
                        row(ref)
                    }
                }
            } else {
                if !browser.playlists.isEmpty {
                    Section("Your playlists") {
                        ForEach(browser.playlists, id: \.identifier) { row($0) }
                    }
                }
                if !browser.albums.isEmpty {
                    Section("Your albums") {
                        ForEach(browser.albums, id: \.identifier) { row($0) }
                    }
                }
                if browser.playlists.isEmpty && browser.albums.isEmpty && !browser.isLoading {
                    ContentUnavailableView(
                        "Nothing in your library",
                        systemImage: "music.note.list",
                        description: Text("Search Apple Music above, or add some music to your library in the Music app.")
                    )
                }
            }
        }
        .navigationTitle("Choose music")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search Apple Music")
        .onChange(of: searchText) { _, newValue in browser.search(newValue) }
        .overlay {
            if browser.isLoading { ProgressView() }
        }
        .task { await browser.loadLibrary() }
    }

    private func row(_ ref: MusicRef) -> some View {
        Button {
            selection = ref
            dismiss()
        } label: {
            HStack(spacing: 12) {
                artwork(for: ref)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ref.title)
                        .foregroundStyle(.primary)
                    if let subtitle = ref.subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if selection?.identifier == ref.identifier {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }

    @ViewBuilder
    private func artwork(for ref: MusicRef) -> some View {
        AsyncImage(url: ref.artworkURL) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Image(systemName: ref.kind == .playlist ? "music.note.list" : "music.note")
                .foregroundStyle(.secondary)
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
