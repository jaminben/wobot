import Foundation
import CoreNFC
import OSLog

enum TagScanError: LocalizedError {
    case unavailable
    case cancelled
    case unsupportedTag
    case unreadable(String)
    case notWritable

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "This iPhone can't scan tags. (NFC scanning needs an iPhone 7 or newer, and doesn't work in the Simulator.)"
        case .cancelled:
            return "Scan cancelled."
        case .unsupportedTag:
            return "That sticker isn't a kind TagTunes understands. NTAG213, NTAG215, and NTAG216 all work."
        case .unreadable(let detail):
            return "Couldn't read the sticker: \(detail)"
        case .notWritable:
            return "That sticker is locked and can't be set up. It'll still work if you pair it by its serial number instead."
        }
    }
}

struct TagScanResult {
    let identifier: TagIdentifier
    /// True when the identity came from an NDEF payload we wrote, meaning
    /// background scanning will work for this tag.
    let supportsBackgroundScan: Bool
}

/// Wraps `NFCTagReaderSession` in an async API.
///
/// One session type covers both jobs: an ISO14443 session exposes the tag's
/// factory UID *and* its NDEF payload, so we can prefer a written identity and
/// fall back to the UID in a single tap rather than making the user scan twice.
@MainActor
final class TagReader: NSObject {
    static var isAvailable: Bool { NFCTagReaderSession.readingAvailable }

    private var session: NFCTagReaderSession?
    private var continuation: CheckedContinuation<TagScanResult, Error>?
    private var pendingWrite: TagIdentifier?
    private let logger = Logger(subsystem: "com.example.tagtunes", category: "NFC")

    /// Scan and return whatever identity the tag already has.
    func scan(prompt: String = "Hold your iPhone near the card") async throws -> TagScanResult {
        try await run(prompt: prompt, write: nil)
    }

    /// Scan and program the tag with a fresh identity, so background taps work.
    /// Falls back to the hardware UID when the tag is locked or too small —
    /// a sticker that can't be written is still perfectly usable.
    func scanAndProgram(prompt: String = "Hold your iPhone near the new card") async throws -> TagScanResult {
        try await run(prompt: prompt, write: TagIdentifier.written(id: UUID()))
    }

    private func run(prompt: String, write: TagIdentifier?) async throws -> TagScanResult {
        guard Self.isAvailable else { throw TagScanError.unavailable }
        guard continuation == nil else { throw TagScanError.unreadable("A scan is already in progress.") }

        pendingWrite = write
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let session = NFCTagReaderSession(pollingOption: [.iso14443], delegate: self, queue: nil)
            session?.alertMessage = prompt
            self.session = session
            if session == nil {
                finish(.failure(TagScanError.unavailable))
            } else {
                session?.begin()
            }
        }
    }

    /// Single funnel for resuming the continuation. Core NFC is generous about
    /// calling back more than once (a failed connect followed by an
    /// invalidation, say), and resuming a continuation twice is a crash.
    private func finish(_ result: Result<TagScanResult, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        self.session = nil
        self.pendingWrite = nil
        continuation.resume(with: result)
    }

    private func handle(tag: NFCTag, session: NFCTagReaderSession) async {
        guard case .miFare(let mifare) = tag else {
            session.invalidate(errorMessage: TagScanError.unsupportedTag.localizedDescription)
            finish(.failure(TagScanError.unsupportedTag))
            return
        }

        do {
            try await session.connect(to: tag)
        } catch {
            session.invalidate(errorMessage: "Move the card a little closer and try again.")
            finish(.failure(TagScanError.unreadable(error.localizedDescription)))
            return
        }

        // Identity we'd fall back to if there's no usable NDEF payload.
        let hardwareID = TagIdentifier(uidBytes: mifare.identifier)

        if let desired = pendingWrite {
            await program(mifare, with: desired, hardwareFallback: hardwareID, session: session)
            return
        }

        // Reading: prefer a payload we wrote, because that identity survives
        // even if we later can't get a UID, and it's what background scans
        // report.
        if let written = await readWrittenIdentity(from: mifare) {
            session.alertMessage = "Got it!"
            session.invalidate()
            finish(.success(TagScanResult(identifier: written, supportsBackgroundScan: true)))
            return
        }

        guard let hardwareID else {
            session.invalidate(errorMessage: TagScanError.unsupportedTag.localizedDescription)
            finish(.failure(TagScanError.unsupportedTag))
            return
        }

        session.alertMessage = "Got it!"
        session.invalidate()
        finish(.success(TagScanResult(identifier: hardwareID, supportsBackgroundScan: false)))
    }

    private func readWrittenIdentity(from tag: NFCNDEFTag) async -> TagIdentifier? {
        guard let message = try? await tag.readNDEF() else { return nil }
        return Self.identifier(inNDEF: message)
    }

    /// Pull our identifier out of an NDEF message.
    ///
    /// Only a `tagtunes://tag/<id>` URI counts. Every other record — a text
    /// note, a link to a website, a payload from some other app — is ignored,
    /// which is what keeps a stranger's tag from meaning anything here.
    static func identifier(inNDEF message: NFCNDEFMessage) -> TagIdentifier? {
        for record in message.records {
            guard let url = record.wellKnownTypeURIPayload() else { continue }
            if let identifier = TagDeepLink.identifier(from: url) { return identifier }
        }
        return nil
    }

    private func program(
        _ tag: NFCNDEFTag,
        with identifier: TagIdentifier,
        hardwareFallback: TagIdentifier?,
        session: NFCTagReaderSession
    ) async {
        guard let url = TagDeepLink.url(for: identifier),
              let record = NFCNDEFPayload.wellKnownTypeURIPayload(url: url) else {
            session.invalidate(errorMessage: "Something went wrong preparing the card.")
            finish(.failure(TagScanError.unreadable("Could not build the tag payload.")))
            return
        }
        let message = NFCNDEFMessage(records: [record])

        let status: (NFCNDEFStatus, Int)
        do {
            status = try await tag.queryNDEFStatus()
        } catch {
            await fallBackToHardware(hardwareFallback, session: session, reason: error.localizedDescription)
            return
        }

        // A read-only or undersized sticker isn't a failure — pair it by UID.
        guard status.0 == .readWrite else {
            await fallBackToHardware(hardwareFallback, session: session, reason: "tag is not writable")
            return
        }
        guard status.1 >= message.length else {
            await fallBackToHardware(
                hardwareFallback,
                session: session,
                reason: "tag capacity \(status.1) < \(message.length)"
            )
            return
        }

        do {
            try await tag.writeNDEF(message)
            session.alertMessage = "Card is ready!"
            session.invalidate()
            finish(.success(TagScanResult(identifier: identifier, supportsBackgroundScan: true)))
        } catch {
            await fallBackToHardware(hardwareFallback, session: session, reason: error.localizedDescription)
        }
    }

    private func fallBackToHardware(
        _ hardwareID: TagIdentifier?,
        session: NFCTagReaderSession,
        reason: String
    ) async {
        logger.info("Falling back to hardware UID: \(reason, privacy: .public)")
        guard let hardwareID else {
            session.invalidate(errorMessage: TagScanError.notWritable.localizedDescription)
            finish(.failure(TagScanError.notWritable))
            return
        }
        session.alertMessage = "Card is ready!"
        session.invalidate()
        finish(.success(TagScanResult(identifier: hardwareID, supportsBackgroundScan: false)))
    }
}

extension TagReader: NFCTagReaderSessionDelegate {
    nonisolated func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    nonisolated func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        let mapped: TagScanError
        if let readerError = error as? NFCReaderError,
           readerError.code == .readerSessionInvalidationErrorUserCanceled {
            mapped = .cancelled
        } else {
            mapped = .unreadable(error.localizedDescription)
        }
        Task { @MainActor in
            // No-op if we already resolved; invalidation always follows a
            // successful read.
            self.finish(.failure(mapped))
        }
    }

    nonisolated func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard let tag = tags.first else { return }
        if tags.count > 1 {
            session.alertMessage = "Please scan one card at a time."
            session.restartPolling()
            return
        }
        Task { @MainActor in
            await self.handle(tag: tag, session: session)
        }
    }
}
