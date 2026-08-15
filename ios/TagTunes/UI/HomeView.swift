import SwiftUI

/// The only screen a child sees.
///
/// Design rules, all of them deliberate:
/// - Every control is at least 88pt. Pre-readers aim badly.
/// - Icons carry the meaning, text is a label not an instruction.
/// - Nothing destructive is reachable. No delete, no edit, no settings.
/// - Errors are one short sentence, never a code.
struct HomeView: View {
    @Environment(AppEnvironment.self) private var env

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                scanButton

                if let joke = env.currentJoke {
                    JokeCard(delivery: joke) { env.dismissJoke() }
                }

                if !env.bindings.assignedBindings.isEmpty {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(env.bindings.assignedBindings) { binding in
                            CardTile(binding: binding) {
                                Task {
                                    env.bindings.recordPlay(of: binding.tagID)
                                    await env.perform(binding.action)
                                }
                            }
                        }
                    }
                } else {
                    emptyState
                }

                transportRow
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                if let status = env.statusMessage {
                    StatusBanner(text: status)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if env.settings.voiceCommandsEnabled {
                    TalkButton()
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
            .background(.bar)
        }
        .animation(.snappy, value: env.statusMessage)
        .animation(.snappy, value: env.currentJoke)
        .alert(
            "New card!",
            isPresented: Binding(
                get: { env.pendingUnassignedTag != nil },
                set: { if !$0 { env.clearPendingTag() } }
            )
        ) {
            Button("OK") { env.clearPendingTag() }
        } message: {
            Text("Ask a grown-up to give this card a song. They can do it in Settings.")
        }
    }

    private var scanButton: some View {
        Button {
            Task { await env.scanTag() }
        } label: {
            VStack(spacing: 12) {
                Image(systemName: "wave.3.right.circle.fill")
                    .font(.system(size: 64))
                Text("Tap a card")
                    .font(.title2.bold())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .disabled(!TagReader.isAvailable)
        .overlay(alignment: .bottom) {
            if !TagReader.isAvailable {
                Text("Card scanning isn't available on this device.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.stack.3d.up.slash")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("No cards yet")
                .font(.headline)
            Text("A grown-up can add cards in Settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    private var transportRow: some View {
        HStack(spacing: 20) {
            TransportButton(symbol: "backward.fill", label: "Back") {
                Task { await env.music.skipToPrevious() }
            }
            TransportButton(
                symbol: env.music.isPlaying ? "pause.fill" : "play.fill",
                label: env.music.isPlaying ? "Pause" : "Play"
            ) {
                Task {
                    if env.music.isPlaying { env.music.pause() } else { await env.music.resume() }
                }
            }
            TransportButton(symbol: "forward.fill", label: "Next") {
                Task { await env.music.skipToNext() }
            }
        }
        .padding(.top, 8)
    }
}

// MARK: - Pieces

struct CardTile: View {
    let binding: TagBinding
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: binding.action.symbolName)
                    .font(.system(size: 40))
                    .foregroundStyle(Color.accentColor)
                Text(binding.displayName)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 140)
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(binding.displayName)")
    }
}

struct TransportButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 30))
                .frame(width: 88, height: 88)
                .background(Color(.secondarySystemBackground), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Push-to-talk. Held, never latched — the microphone is open exactly as long
/// as a finger is on the button, and the UI shows it.
struct TalkButton: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: env.speech.isListening ? "waveform.circle.fill" : "mic.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(env.speech.isListening ? Color.red : Color.accentColor)
                .symbolEffect(.pulse, isActive: env.speech.isListening)

            Text(env.speech.isListening ? (env.speech.partialTranscript.isEmpty ? "Listening…" : env.speech.partialTranscript) : "Hold to talk")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !env.speech.isListening else { return }
                    Task { await env.speech.startListening() }
                }
                .onEnded { _ in
                    env.speech.stopListening()
                }
        )
        .accessibilityLabel("Hold to talk")
        .accessibilityHint("Say a command like play music or tell me a joke")
    }
}

struct StatusBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(12)
            .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct JokeCard: View {
    let delivery: JokeDelivery
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "face.smiling.fill")
                .font(.system(size: 36))
                .foregroundStyle(.yellow)
            Text(delivery.text)
                .font(.title3)
                .multilineTextAlignment(.center)
            Button("Done", action: onDismiss)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}
