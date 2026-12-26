import SwiftUI

struct SettingsView: View {
    @Environment(Center.self) private var center
    @State private var isAskingToDelete = false

    var body: some View {
        @Bindable var settings = center.settings
        NavigationStack {
            Form {
                Section {
                    NavigationLink("Set up the keyboard") { KeyboardHelp() }
                    Picker("Stay awake for it", selection: $settings.readyHours) {
                        Text("No").tag(0)
                        Text("1 hour").tag(1)
                        Text("4 hours").tag(4)
                        Text("Until I close the app").tag(24 * 365)
                    }
                    .onChange(of: settings.readyHours) { center.stayReady() }
                } header: {
                    Text("Keyboard")
                } footer: {
                    Text("The keyboard records, and this app writes it down. Awake, it does that behind the app you are in, and uses a little battery. Otherwise the keyboard opens it when you tap Done. The microphone is only on while you talk.")
                }

                Section("Speech") {
                    Toggle("Understand Sinhala too", isOn: $settings.sinhala)
                        .onChange(of: settings.sinhala) { center.reopen() }
                    Toggle("Leave out repeats", isOn: $settings.takeOutRepeats)
                    Toggle("Leave out um and uh", isOn: $settings.takeOutFillers).disabled(!settings.takeOutRepeats)
                }

                Section {
                    Toggle("Keep my dictations", isOn: $settings.keepHistory)
                    Button("Delete all dictations", role: .destructive) { isAskingToDelete = true }
                        .disabled(center.history.entries.isEmpty)
                        .confirmationDialog("Delete every dictation on this iPhone?", isPresented: $isAskingToDelete, titleVisibility: .visible) {
                            Button("Delete all", role: .destructive) { center.history.removeAll() }
                        }
                } header: {
                    Text("Your words")
                } footer: {
                    Text("They stay on this iPhone. The sound is never kept or sent anywhere.")
                }

                Section("Credits") {
                    Text("English recognition uses NVIDIA's Parakeet model (CC BY 4.0), converted by the sherpa-onnx project. Sinhala recognition is sinhala-stt by shanaka95 (CC BY-NC 4.0), taught from Meta's omniASR. That licence is for non-commercial use only, so this app may not be sold.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

/// The way to the keyboard. Every step ticks itself off once the iPhone says that it is done.
struct KeyboardHelp: View {
    @State private var isAdded = false
    @State private var isWorking = false
    @State private var tried = ""
    @FocusState private var isTrying: Bool

    var body: some View {
        List {
            Section {
                step(1, "Tap Open Settings, then Keyboards, and switch on Unhurried.", isDone: isAdded)
                step(2, "Allow Full Access there too. The keyboard can't record or reach this app without it, and it sends nothing anywhere.", isDone: isWorking)
                step(3, "In any app, hold the globe key and choose Unhurried.", isDone: isWorking)
                step(4, "Tap Talk, take as long as you need, and tap Done.", isDone: !tried.isEmpty && isWorking)
                Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            }
            Section("Try it here") {
                TextField("Hold the globe key, and choose Unhurried", text: $tried, axis: .vertical)
                    .font(.system(.title3, design: .serif))
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("try")
                    .focused($isTrying)
            }
        }
        .navigationTitle("Keyboard")
        .navigationBarTitleDisplayMode(.inline)
#if targetEnvironment(simulator)
        .task {
            guard Recording.showsKeyboard else { return }
            try? await Task.sleep(for: .seconds(1))
            isTrying = true
        }
#endif
        .task {
            while !Task.isCancelled {
                isAdded = Self.isSwitchedOn
                isWorking = Channel.shared.hasKeyboard
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func step(_ number: Int, _ text: String, isDone: Bool) -> some View {
        Label {
            Text(text).foregroundStyle(isDone ? .secondary : .primary)
        } icon: {
            if isDone {
                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.pencil).transition(.scale.combined(with: .opacity))
            } else {
                Text("\(number)").font(.system(.title3, design: .serif)).foregroundStyle(Color.pencil)
            }
        }
        .padding(.vertical, 4)
        .animation(.spring(duration: 0.4), value: isDone)
        .accessibilityValue(isDone ? "Done" : "")
    }

    /// The iPhone's own list of keyboards that are switched on.
    private static var isSwitchedOn: Bool {
        guard let app = Bundle.main.bundleIdentifier, let keyboards = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String] else { return false }
        return keyboards.contains { $0.hasPrefix(app) }
    }
}
