import SwiftUI

/// Assign a card to an action. Parent-only, reached from Settings.
struct TagEditorView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    let tagID: TagIdentifier

    @State private var nickname = ""
    @State private var kind: ActionKind = .music
    @State private var selectedMusic: MusicRef?
    @State private var jokeCategory: JokeCategory = .any
    @State private var libbyTitle = ""
    @State private var libbyAuthor = ""
    @State private var libbyLink = ""
    @State private var libbyLinkError: String?
    @State private var loaded = false

    enum ActionKind: String, CaseIterable, Identifiable {
        case music, libby, joke
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .music: return "Music"
            case .libby: return "Library book"
            case .joke: return "Joke"
            }
        }
    }

    var body: some View {
        Form {
            Section("Card name") {
                TextField("e.g. Dinosaur card", text: $nickname)
            }

            Section("What it does") {
                Picker("Action", selection: $kind) {
                    ForEach(ActionKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            }

            switch kind {
            case .music: musicSection
            case .libby: libbySection
            case .joke: jokeSection
            }

            Section {
                Button("Save") { save() }
                    .disabled(!canSave)
                Button("Test it now") {
                    Task { if let action = buildAction() { await env.perform(action) } }
                }
                .disabled(!canSave)
            } footer: {
                Text("Card \(tagID.shortDisplay)"
                     + (isBackgroundCapable ? " · a tap starts this even when the app is closed"
                                            : " · matched by serial number, so the app has to be open"))
            }
        }
        .navigationTitle("Set up card")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadExisting)
    }

    private var isBackgroundCapable: Bool {
        if case .written = tagID { return true }
        return false
    }

    // MARK: - Sections

    @ViewBuilder
    private var musicSection: some View {
        Section("Music") {
            NavigationLink {
                MusicPickerView(selection: $selectedMusic)
            } label: {
                if let selectedMusic {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedMusic.title)
                        if let subtitle = selectedMusic.subtitle {
                            Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        if !selectedMusic.isLibraryItem {
                            Text("Needs an Apple Music subscription")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                } else {
                    Text("Choose a playlist, album, or song")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var libbySection: some View {
        Section {
            TextField("Book title", text: $libbyTitle)
            TextField("Author (optional)", text: $libbyAuthor)
            TextField("Libby share link", text: $libbyLink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: libbyLink) { _, newValue in
                    libbyLinkError = newValue.isEmpty || LibbyBridge.validate(newValue) != nil
                        ? nil
                        : "That doesn't look like a Libby link."
                }
            if let libbyLinkError {
                Text(libbyLinkError).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Library book")
        } footer: {
            Text("In Libby, open the book, tap the ⋯ menu, choose Share, and copy the link. Without a link this card opens a Libby search instead, which takes an extra tap or two.")
        }
    }

    @ViewBuilder
    private var jokeSection: some View {
        Section("Joke topic") {
            Picker("Topic", selection: $jokeCategory) {
                ForEach(JokeCategory.allCases, id: \.self) { category in
                    Text(category.displayName).tag(category)
                }
            }
        }
    }

    // MARK: - State

    private var canSave: Bool {
        switch kind {
        case .music: return selectedMusic != nil
        case .libby: return !libbyTitle.trimmingCharacters(in: .whitespaces).isEmpty && libbyLinkError == nil
        case .joke: return true
        }
    }

    private func loadExisting() {
        guard !loaded else { return }
        loaded = true
        guard let binding = env.bindings.binding(for: tagID) else { return }
        nickname = binding.nickname ?? ""

        switch binding.action {
        case .music(let ref):
            kind = .music
            selectedMusic = ref
        case .libby(let ref):
            kind = .libby
            libbyTitle = ref.title
            libbyAuthor = ref.author ?? ""
            libbyLink = ref.shareURL?.absoluteString ?? ""
        case .joke(let category):
            kind = .joke
            jokeCategory = category
        case .unassigned:
            break
        }
    }

    private func buildAction() -> TagAction? {
        switch kind {
        case .music:
            guard let selectedMusic else { return nil }
            return .music(selectedMusic)
        case .libby:
            let title = libbyTitle.trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { return nil }
            return .libby(LibbyRef(
                title: title,
                author: libbyAuthor.isEmpty ? nil : libbyAuthor,
                shareURL: LibbyBridge.validate(libbyLink)
            ))
        case .joke:
            return .joke(category: jokeCategory)
        }
    }

    private func save() {
        guard let action = buildAction() else { return }
        env.bindings.setAction(action, for: tagID)
        let trimmed = nickname.trimmingCharacters(in: .whitespaces)
        env.bindings.setNickname(trimmed.isEmpty ? nil : trimmed, for: tagID)
        dismiss()
    }
}
