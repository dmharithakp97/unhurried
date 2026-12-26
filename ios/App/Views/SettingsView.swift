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

struct KeyboardHelp: View {
    private let steps = [
        "Open iPhone Settings, then Apps, Unhurried, Keyboards.",
        "Switch on Unhurried, and Allow Full Access. The keyboard needs it to pass notes to this app. It doesn't record what you type.",
        "In any app, hold the globe key and choose Unhurried.",
        "Tap Talk, take as long as you need, and tap Done.",
    ]
    @State private var tried = ""

    var body: some View {
        List {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                Label { Text(step) } icon: { Text("\(i + 1)").font(.system(.title3, design: .serif)).foregroundStyle(Color.pencil) }
                    .padding(.vertical, 4)
            }
            Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            TextField("Try it here", text: $tried, axis: .vertical).font(.system(.title3, design: .serif)).padding(.vertical, 4)
        }
        .navigationTitle("Keyboard")
        .navigationBarTitleDisplayMode(.inline)
    }
}
