import Foundation

struct Joke: Codable, Hashable, Identifiable {
    var id: String
    var category: JokeCategory
    var setup: String
    var punchline: String

    var spokenText: String {
        "\(setup) … \(punchline)"
    }
}

/// The bundled joke book.
///
/// Every joke the app can tell in `curatedOnly` mode is in this file, written
/// by a person and shipped in the binary. That means the worst-case output of
/// the joke feature is a joke a reviewer already read — which is a much
/// stronger guarantee than any amount of prompt engineering.
@MainActor
final class JokeBook {
    private(set) var jokes: [Joke] = []
    private(set) var loadError: String?

    /// Recently told, so the same joke doesn't come back three taps later.
    private var recentlyTold: [String] = []
    private let recentWindow = 12

    init(bundle: Bundle = .main, resource: String = "jokes") {
        load(from: bundle, resource: resource)
    }

    /// Test seam — build a book from a literal list.
    init(jokes: [Joke]) {
        self.jokes = jokes
    }

    private func load(from bundle: Bundle, resource: String) {
        guard let url = bundle.url(forResource: resource, withExtension: "json") else {
            loadError = "jokes.json missing from the app bundle"
            return
        }
        do {
            let data = try Data(contentsOf: url)
            jokes = try JSONDecoder().decode([Joke].self, from: data)
        } catch {
            loadError = error.localizedDescription
        }
    }

    func jokes(in category: JokeCategory) -> [Joke] {
        category == .any ? jokes : jokes.filter { $0.category == category }
    }

    /// Pick a joke, avoiding recent repeats and respecting the categories a
    /// parent left switched on.
    func randomJoke(in category: JokeCategory, allowedCategories: Set<JokeCategory>) -> Joke? {
        var pool = jokes(in: category).filter {
            allowedCategories.contains($0.category) || allowedCategories.contains(.any)
        }
        guard !pool.isEmpty else { return nil }

        let unheard = pool.filter { !recentlyTold.contains($0.id) }
        if !unheard.isEmpty { pool = unheard }

        guard let pick = pool.randomElement() else { return nil }
        remember(pick.id)
        return pick
    }

    private func remember(_ id: String) {
        recentlyTold.append(id)
        if recentlyTold.count > recentWindow {
            recentlyTold.removeFirst(recentlyTold.count - recentWindow)
        }
    }
}
