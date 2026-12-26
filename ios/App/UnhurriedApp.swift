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
                    guard url.host() == "talk" else { return }
                    Task { await center.start(forKeyboard: true) }
                }
                .onChange(of: scenePhase, initial: true) { if scenePhase == .active { center.prepare() } }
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

extension Color {
    /// Conductors mark their scores in blue pencil.
    static let pencil = Color("Pencil")
    static let amber = Color("Amber")
}

/// A fermata: in music, hold this for as long as you like.
struct Fermata: Shape {
    var drawn = 1.0
    var animatableData: Double {
        get { drawn }
        set { drawn = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width / 2, rect.height * 0.62)
        return Path { $0.addArc(center: CGPoint(x: rect.midX, y: rect.midY + radius * 0.55), radius: radius, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * drawn), clockwise: false) }
    }
}
