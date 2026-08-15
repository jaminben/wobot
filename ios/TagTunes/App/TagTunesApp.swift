import SwiftUI
import CoreNFC

@main
struct TagTunesApp: App {
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                // Custom-scheme launch: iOS read the tag in the background,
                // showed its notification, and the child tapped it.
                .onOpenURL { url in
                    guard let id = TagDeepLink.identifier(from: url) else { return }
                    Task { await environment.handleTag(id) }
                }
                // Universal-link launch. Also the path that carries the raw
                // NDEF payload, which we prefer when it's there because it
                // needs no associated-domain setup to be trustworthy.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    guard let id = Self.identifier(from: activity) else { return }
                    Task { await environment.handleTag(id) }
                }
        }
    }

    /// Pull a tag identity out of a launch activity, preferring the attached
    /// NDEF message over the URL.
    static func identifier(from activity: NSUserActivity) -> TagIdentifier? {
        if let message = activity.ndefMessagePayload as NFCNDEFMessage?,
           !message.records.isEmpty,
           let id = TagReader.identifier(inNDEF: message) {
            return id
        }
        if let url = activity.webpageURL {
            return TagDeepLink.identifier(from: url)
        }
        return nil
    }
}
