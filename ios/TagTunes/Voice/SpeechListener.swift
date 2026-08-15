import Foundation
import Speech
import AVFoundation
import Observation
import OSLog

enum SpeechError: LocalizedError {
    case notAuthorized
    case onDeviceUnavailable
    case engineFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            return "TagTunes needs permission to use the microphone and speech recognition."
        case .onDeviceUnavailable:
            return "Offline speech recognition isn't ready. Open Settings › General › Keyboard › Dictation and download the language, then try again."
        case .engineFailed(let detail):
            return "Listening failed: \(detail)"
        }
    }
}

/// Push-to-talk speech capture, on-device only.
///
/// Two deliberate constraints:
///
/// 1. `requiresOnDeviceRecognition = true`, always. If a device can't do
///    offline recognition we disable the feature rather than quietly shipping
///    a child's voice to a server. That's why there's no fallback path here.
/// 2. It only listens while a button is held. No wake word, no always-on
///    microphone — an ambient mic in a kid's room is a thing you should have
///    to opt into loudly, and this app doesn't offer it at all.
@Observable
@MainActor
final class SpeechListener {
    private(set) var isListening = false
    private(set) var partialTranscript = ""
    private(set) var lastError: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let logger = Logger(subsystem: "com.example.tagtunes", category: "Speech")

    /// Called with the final transcript when listening stops.
    var onTranscript: ((String) -> Void)?

    var isSupported: Bool {
        recognizer?.isAvailable == true && recognizer?.supportsOnDeviceRecognition == true
    }

    // MARK: - Permissions

    func requestPermissions() async -> Bool {
        let speechGranted = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speechGranted else { return false }

        return await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - Listening

    func startListening() async {
        guard !isListening else { return }
        lastError = nil
        partialTranscript = ""

        guard await requestPermissions() else {
            lastError = SpeechError.notAuthorized.localizedDescription
            return
        }
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            lastError = SpeechError.onDeviceUnavailable.localizedDescription
            return
        }

        do {
            try configureAudioSession()
        } catch {
            lastError = SpeechError.engineFailed(error.localizedDescription).localizedDescription
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        // Nothing here should be retained to improve Apple's models.
        request.taskHint = .search
        self.request = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                if let result {
                    self.partialTranscript = result.bestTranscription.formattedString
                }
                if error != nil || result?.isFinal == true {
                    self.finishListening()
                }
            }
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
            isListening = true
        } catch {
            lastError = SpeechError.engineFailed(error.localizedDescription).localizedDescription
            teardown()
        }
    }

    func stopListening() {
        guard isListening else { return }
        // End audio and let the recognizer deliver its final result; the
        // callback above funnels back into finishListening().
        request?.endAudio()
        audioEngine.stop()
        isListening = false
    }

    private func finishListening() {
        let transcript = partialTranscript
        teardown()
        guard !transcript.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        onTranscript?(transcript)
    }

    private func teardown() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        task?.cancel()
        task = nil
        request = nil
        isListening = false
        // Hand the audio route back so music resumes at full volume.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        // Duck rather than interrupt: ending the music to ask for the next
        // song is a worse experience than talking over it briefly.
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }
}
