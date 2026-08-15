import Foundation
import LocalAuthentication
import Observation

/// Keeps small hands out of settings.
///
/// Face ID / device passcode first, because it's the only thing here that's
/// actually an authentication check. The arithmetic challenge is the fallback
/// for devices with no passcode set — it's a speed bump, not security, and the
/// UI says as much rather than implying otherwise.
@Observable
@MainActor
final class ParentGate {
    private(set) var isUnlocked = false
    private(set) var challenge: Challenge?
    private(set) var lastError: String?

    /// How long an unlock lasts. Long enough to set up a stack of cards,
    /// short enough that handing the phone back doesn't hand over settings.
    private let unlockDuration: TimeInterval = 5 * 60
    private var unlockExpiry: Date?
    private var expiryTask: Task<Void, Never>?

    struct Challenge: Equatable {
        let question: String
        let answer: Int

        /// Two-digit multiplication: trivial for an adult, out of reach for
        /// the age group this app is for.
        static func make() -> Challenge {
            let a = Int.random(in: 6...12)
            let b = Int.random(in: 6...12)
            return Challenge(question: "What is \(a) × \(b)?", answer: a * b)
        }
    }

    /// Three outcomes, not two. Collapsing these into a Bool is what makes a
    /// cancelled Face ID prompt turn into an arithmetic quiz the parent never
    /// asked for.
    enum UnlockOutcome {
        case unlocked
        /// The parent dismissed the prompt. Do nothing.
        case cancelled
        /// No passcode set, or biometry is locked out. `challenge` is now
        /// populated and the caller should present it.
        case needsChallenge
    }

    func requestUnlock(reason: String = "Confirm you're a grown-up") async -> UnlockOutcome {
        refreshExpiry()
        if isUnlocked { return .unlocked }
        lastError = nil

        let context = LAContext()
        context.localizedFallbackTitle = ""
        var error: NSError?

        // .deviceOwnerAuthentication rather than ...WithBiometrics: it falls
        // back to the passcode automatically, which is what we want when a
        // parent's face isn't the one in front of the phone.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            presentChallenge()
            return .needsChallenge
        }

        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            if success {
                unlock()
                return .unlocked
            }
            return .cancelled
        } catch let laError as LAError {
            switch laError.code {
            case .userCancel, .appCancel, .systemCancel:
                return .cancelled
            default:
                // Biometry locked out, no enrolment, and similar — offer the
                // fallback rather than leaving settings unreachable.
                presentChallenge()
                return .needsChallenge
            }
        } catch {
            presentChallenge()
            return .needsChallenge
        }
    }

    func presentChallenge() {
        challenge = Challenge.make()
    }

    /// Check an answer to the arithmetic fallback.
    @discardableResult
    func submit(answer: String) -> Bool {
        guard let challenge else { return false }
        guard let value = Int(answer.trimmingCharacters(in: .whitespaces)), value == challenge.answer else {
            lastError = "Not quite. Try again."
            // New question each time, so repeated guessing gains nothing.
            self.challenge = Challenge.make()
            return false
        }
        unlock()
        return true
    }

    func cancelChallenge() {
        challenge = nil
        lastError = nil
    }

    func lock() {
        isUnlocked = false
        unlockExpiry = nil
        challenge = nil
        expiryTask?.cancel()
        expiryTask = nil
    }

    private func unlock() {
        isUnlocked = true
        challenge = nil
        lastError = nil
        unlockExpiry = Date().addingTimeInterval(unlockDuration)
        scheduleExpiry()
    }

    private func scheduleExpiry() {
        expiryTask?.cancel()
        expiryTask = Task { [weak self, unlockDuration] in
            try? await Task.sleep(for: .seconds(unlockDuration))
            guard !Task.isCancelled else { return }
            self?.refreshExpiry()
        }
    }

    private func refreshExpiry() {
        guard let unlockExpiry else { return }
        if Date() >= unlockExpiry { lock() }
    }
}
