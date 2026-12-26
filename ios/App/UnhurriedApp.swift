import SwiftUI

@main
struct UnhurriedApp: App {
    @State private var center = Center()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(center)
                .tint(Color.pencil)
                .onOpenURL { url in
                    // The keyboard also opens the app to write down what it recorded. That happens by itself.
                    if url.host() == "talk" { Task { await center.listenForKeyboard() } }
                }
                .onChange(of: scenePhase, initial: true) { if scenePhase == .active { center.wake() } }
                .onChange(of: center.models.isReady) { center.wake() }
        }
    }
}

struct ContentView: View {
    @Environment(Center.self) private var center

    var body: some View {
        if center.models.isReady {
            TabView {
                Tab("Talk", systemImage: "mic") { TalkView() }
                Tab("Dictations", systemImage: "text.alignleft") { HistoryView() }
                Tab("Your speech", systemImage: "waveform") { SpeechView() }
                Tab("Settings", systemImage: "gearshape") { SettingsView() }
            }
        } else {
            WelcomeView()
        }
    }
}
