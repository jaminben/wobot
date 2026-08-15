import SwiftUI

struct ParentSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var showingNewCard = false
    @State private var scanError: String?

    var body: some View {
        NavigationStack {
            Form {
                cardsSection
                voiceSection
                jokesSection
                libbySection
                diagnosticsSection
            }
            .navigationTitle("Grown-up settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        env.parentGate.lock()
                        dismiss()
                    }
                }
            }
            .alert("Couldn't add that card", isPresented: Binding(
                get: { scanError != nil },
                set: { if !$0 { scanError = nil } }
            )) {
                Button("OK") { scanError = nil }
            } message: {
                Text(scanError ?? "")
            }
        }
    }

    // MARK: - Cards

    @ViewBuilder
    private var cardsSection: some View {
        Section {
            ForEach(env.bindings.sortedBindings) { binding in
                NavigationLink {
                    TagEditorView(tagID: binding.tagID)
                } label: {
                    HStack {
                        Image(systemName: binding.action.symbolName)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(binding.displayName)
                            Text(binding.action.isAssigned ? "Card \(binding.tagID.shortDisplay)" : "Needs setting up")
                                .font(.caption)
                                .foregroundStyle(binding.action.isAssigned ? .secondary : .orange)
                        }
                        Spacer()
                        if binding.playCount > 0 {
                            Text("\(binding.playCount)×")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .onDelete { indexSet in
                let items = env.bindings.sortedBindings
                for index in indexSet where items.indices.contains(index) {
                    env.bindings.remove(items[index].tagID)
                }
            }

            Button {
                Task { await addCard() }
            } label: {
                Label("Add a new card", systemImage: "plus.circle.fill")
            }
            .disabled(!TagReader.isAvailable)
        } header: {
            Text("Cards")
        } footer: {
            if TagReader.isAvailable {
                Text("Hold a blank NFC sticker to the top of the iPhone. TagTunes writes a code to it so a tap starts the music even when the app is closed. Locked stickers still work — they're matched by serial number instead, but the app has to be open.")
            } else {
                Text("This device can't scan NFC tags, so cards can't be added here. NFC needs a physical iPhone 7 or newer.")
            }
        }
    }

    private func addCard() async {
        do {
            let result = try await env.tagReader.scanAndProgram()
            env.bindings.registerIfNeeded(result.identifier)
        } catch TagScanError.cancelled {
            return
        } catch {
            scanError = error.localizedDescription
        }
    }

    // MARK: - Voice

    @ViewBuilder
    private var voiceSection: some View {
        @Bindable var settings = env.settings
        Section {
            Toggle("Voice commands", isOn: $settings.voiceCommandsEnabled)
            if settings.voiceCommandsEnabled {
                DisclosureGroup("What it understands") {
                    ForEach(CommandGrammar.examplePhrases, id: \.self) { phrase in
                        Text("“\(phrase)”")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Voice")
        } footer: {
            Text("Speech is recognized on this iPhone and never sent to a server. The microphone is only on while the talk button is held — there's no wake word. Anything outside the list above is ignored rather than guessed at.")
        }
    }

    // MARK: - Jokes

    @ViewBuilder
    private var jokesSection: some View {
        @Bindable var settings = env.settings
        Section {
            Picker("Jokes come from", selection: $settings.assistantMode) {
                ForEach(AssistantMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.inline)

            if settings.assistantMode == .onDevice {
                if let reason = env.assistant.providerStatus {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Stepper(
                    "Daily limit: \(settings.dailyAssistantLimit)",
                    value: $settings.dailyAssistantLimit,
                    in: 5...200,
                    step: 5
                )
                LabeledContent("Used today", value: "\(settings.assistantCallsToday)")
            }

            DisclosureGroup("Joke topics") {
                ForEach(JokeCategory.allCases.filter { $0 != .any }, id: \.self) { category in
                    Toggle(category.displayName, isOn: Binding(
                        get: { settings.allowedJokeCategories.contains(category) },
                        set: { isOn in
                            if isOn {
                                settings.allowedJokeCategories.insert(category)
                            } else {
                                settings.allowedJokeCategories.remove(category)
                            }
                        }
                    ))
                }
            }
        } header: {
            Text("Jokes")
        } footer: {
            Text(settings.assistantMode.explanation
                 + "\n\nEither way, every joke starts from the built-in list. The assistant can only reword one of those jokes — it can't invent a new topic, and if what it produces fails the safety check, the app tells the original joke instead.")
        }
    }

    // MARK: - Libby

    @ViewBuilder
    private var libbySection: some View {
        @Bindable var settings = env.settings
        Section {
            Toggle("Library book cards", isOn: $settings.libbyHandoffEnabled)
            LabeledContent("Libby installed", value: LibbyBridge.isLibbyInstalled ? "Yes" : "No")
        } header: {
            Text("Libby")
        } footer: {
            Text("Libby has no public interface for other apps, so a Libby card opens the book in Libby and your child presses play there. To set one up, find the title in Libby, use its Share button, and paste the link into the card.")
        }
    }

    // MARK: - Diagnostics

    @ViewBuilder
    private var diagnosticsSection: some View {
        @Bindable var settings = env.settings
        Section {
            Toggle("Require unlock to open settings", isOn: $settings.requireGateForEditing)

            NavigationLink("Recent jokes told") {
                JokeAuditView()
            }

            if let error = env.bindings.loadError {
                Label("Card file problem: \(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            LabeledContent("Apple Music", value: musicStatusText)
        } header: {
            Text("Grown-up controls")
        }
    }

    private var musicStatusText: String {
        switch env.music.authorizationStatus {
        case .authorized: return env.music.hasActiveSubscription ? "Connected" : "Library only"
        case .denied: return "Denied — enable in Settings"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not set up yet"
        @unknown default: return "Unknown"
        }
    }
}

/// What the app has actually said out loud, and where each line came from.
/// The point is that a parent can verify the assistant is doing what the
/// settings claim, rather than taking it on faith.
struct JokeAuditView: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        List {
            if env.assistant.recentDeliveries.isEmpty {
                ContentUnavailableView("Nothing yet", systemImage: "text.bubble")
            } else {
                // Newest first. `enumerated()` isn't bidirectional, so it has
                // to be materialized before it can be reversed.
                ForEach(Array(env.assistant.recentDeliveries.enumerated()).reversed(), id: \.offset) { _, delivery in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(delivery.text)
                        Text(label(for: delivery.source))
                            .font(.caption)
                            .foregroundStyle(color(for: delivery.source))
                    }
                }
            }
        }
        .navigationTitle("Recent jokes")
        .toolbar {
            if !env.assistant.recentDeliveries.isEmpty {
                Button("Clear") { env.assistant.clearAudit() }
            }
        }
    }

    private func label(for source: JokeDelivery.Source) -> String {
        switch source {
        case .book: return "From the built-in list"
        case .assistant: return "Reworded on this iPhone"
        case .assistantRejected(let reason): return "Assistant output blocked (\(reason.rawValue)) — told the built-in joke instead"
        case .assistantUnavailable: return "Assistant unavailable — told the built-in joke"
        }
    }

    private func color(for source: JokeDelivery.Source) -> Color {
        switch source {
        case .book, .assistantUnavailable: return .secondary
        case .assistant: return .blue
        case .assistantRejected: return .orange
        }
    }
}
