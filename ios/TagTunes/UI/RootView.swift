import SwiftUI

struct RootView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showingSettings = false
    @State private var showingGateSheet = false

    var body: some View {
        NavigationStack {
            HomeView()
                .navigationTitle("TagTunes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Task { await openSettings() }
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .accessibilityLabel("Grown-up settings")
                        }
                        // Small on purpose. Everything a child touches is big;
                        // everything they shouldn't is small and gated.
                        .font(.body)
                    }
                }
        }
        .sheet(isPresented: $showingSettings) {
            ParentSettingsView()
        }
        .sheet(isPresented: $showingGateSheet) {
            ParentGateView { unlocked in
                showingGateSheet = false
                if unlocked { showingSettings = true }
            }
            .presentationDetents([.medium])
        }
    }

    private func openSettings() async {
        guard env.settings.requireGateForEditing else {
            showingSettings = true
            return
        }
        switch await env.parentGate.requestUnlock(reason: "Open TagTunes settings") {
        case .unlocked:
            showingSettings = true
        case .needsChallenge:
            showingGateSheet = true
        case .cancelled:
            break
        }
    }
}

/// Arithmetic fallback gate. Presented only when the device can't do
/// biometric/passcode auth, or that check didn't succeed.
struct ParentGateView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var answer = ""
    @FocusState private var focused: Bool

    let onFinish: (Bool) -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.fill")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)

            Text("Grown-ups only")
                .font(.title2.bold())

            Text(env.parentGate.challenge?.question ?? "")
                .font(.title)
                .monospacedDigit()

            TextField("Answer", text: $answer)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.title2)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 160)
                .focused($focused)

            if let error = env.parentGate.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            HStack(spacing: 16) {
                Button("Cancel", role: .cancel) {
                    env.parentGate.cancelChallenge()
                    onFinish(false)
                    dismiss()
                }
                Button("Unlock") { submit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(answer.isEmpty)
            }

            Text("This keeps small hands out of settings. It isn't a password — set a device passcode for real protection.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .onAppear { focused = true }
    }

    private func submit() {
        if env.parentGate.submit(answer: answer) {
            onFinish(true)
            dismiss()
        }
        answer = ""
    }
}
