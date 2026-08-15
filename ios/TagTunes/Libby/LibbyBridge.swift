import Foundation
import UIKit

/// Hands off to the Libby app.
///
/// ## What this can and cannot do
///
/// OverDrive publishes no third-party API for Libby. There is no way for
/// another app to start an audiobook, query a loan, read a bookmark, or move
/// playback position. Anyone claiming otherwise is scraping an internal
/// endpoint that will break, and doing it with a library-card credential.
///
/// So this is a handoff, not an integration: tapping a Libby card opens Libby
/// on the right title, and the child presses play there. One extra tap, no
/// credentials stored, nothing to break when OverDrive ships an update.
///
/// The link comes from Libby's own share sheet — a parent copies it once while
/// setting the card up. We can't search Libby's catalogue to build one
/// ourselves, which is why the setup flow asks for a paste instead of offering
/// a search box.
///
/// If OverDrive ever ships a public API or an x-callback-url interface, the
/// place to add it is `open(_:)` — everything above this layer is already
/// expressed as "play this thing", not "open this URL".
enum LibbyBridge {

    /// Libby's universal-link host. A `https://libbyapp.com/...` URL opens the
    /// app when it's installed and the website when it isn't, which is the
    /// right behavior in both cases.
    static let webHost = "libbyapp.com"

    /// Undocumented custom scheme, used only to detect whether Libby is
    /// installed so the UI can say "Libby isn't installed" instead of dumping
    /// the child into Safari. Never used to construct a deep link, because an
    /// undocumented scheme's *paths* are not something to depend on.
    private static let probeURL = URL(string: "libby://")

    @MainActor
    static var isLibbyInstalled: Bool {
        guard let probeURL else { return false }
        return UIApplication.shared.canOpenURL(probeURL)
    }

    enum OpenResult: Equatable {
        case openedInApp
        case openedInBrowser
        case failed(String)
    }

    @MainActor
    static func open(_ ref: LibbyRef) async -> OpenResult {
        let url = ref.shareURL ?? searchURL(for: ref)
        guard let url else {
            return .failed("This card doesn't have a Libby link yet. A grown-up can add one in Settings.")
        }
        guard UIApplication.shared.canOpenURL(url) else {
            return .failed("Couldn't open Libby.")
        }

        let opened = await UIApplication.shared.open(url)
        guard opened else { return .failed("Couldn't open Libby.") }
        return isLibbyInstalled ? .openedInApp : .openedInBrowser
    }

    /// Best-effort fallback when no share link was captured: Libby's web
    /// search. It lands the reader on a search results page rather than the
    /// book, which is why the setup flow pushes hard for a real share link.
    static func searchURL(for ref: LibbyRef) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = webHost
        components.path = "/search/libraries"
        var query = ref.title
        if let author = ref.author, !author.isEmpty {
            query += " \(author)"
        }
        components.queryItems = [URLQueryItem(name: "query", value: query)]
        return components.url
    }

    /// Validate a link a parent pasted, so a typo is caught at setup rather
    /// than at bedtime.
    static func validate(_ string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let host = url.host()?.lowercased(),
              url.scheme?.lowercased() == "https" else { return nil }
        // Dot-prefixed suffix checks, so "libbyapp.com.evil.example" and
        // "notoverdrive.com" don't sneak past as subdomains.
        let allowed = [webHost, "overdrive.com"]
        guard allowed.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) else {
            return nil
        }
        return url
    }

    /// Just open the app to whatever the reader had going. Used by the
    /// "Open Libby" voice command.
    @MainActor
    static func openShelf() async -> OpenResult {
        guard let url = URL(string: "https://\(webHost)/shelf") else {
            return .failed("Couldn't open Libby.")
        }
        let opened = await UIApplication.shared.open(url)
        guard opened else { return .failed("Couldn't open Libby.") }
        return isLibbyInstalled ? .openedInApp : .openedInBrowser
    }
}
