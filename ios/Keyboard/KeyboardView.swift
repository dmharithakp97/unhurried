import SwiftUI

private let keyColour = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.2) : .white })

/// The mark says what is going on, and everything keeps its place while it does.
struct KeyboardView: View {
    let model: KeyboardModel
    let globe: () -> UIView

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                FermataMark(width: 84, mood: mood, voice: model.voice)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(.title3, design: .serif)).contentTransition(.opacity)
                    if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.3), value: title)
            TalkButtons(name: "keyboard", isTalking: model.phase == .listening, height: 54,
                        talk: { model.talk() }, done: { model.finish() }, drop: { model.cancel() })
                .disabled(!model.hasFullAccess || model.phase == .opening || model.phase == .writing)
            HStack(spacing: 6) {
                if model.needsGlobe { Wrapped(make: globe).frame(width: 48, height: 46).background(keyColour, in: .rect(cornerRadius: 9)) }
                Key(label: "Space") { model.press(" ") } face: { Text("space") }
                Key(label: "Return") { model.press("\n") } face: { Image(systemName: "return") }.frame(width: 72)
                Key(label: "Delete") { model.delete() } face: { Image(systemName: "delete.left") }.frame(width: 72).buttonRepeatBehavior(.enabled)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .tint(.pencil)
    }

    private var mood: FermataMark.Mood {
        switch model.phase {
        case .idle: .resting
        case .opening: .listening
        case .listening: model.isWaiting ? .waiting : .listening
        case .writing: .writing
        }
    }

    private var title: String {
        guard model.hasFullAccess else { return "Allow Full Access" }
        return switch model.phase {
        case .idle: "Take as long as you need."
        case .opening: "One moment"
        case .listening: model.isWaiting ? "Take your time" : "Listening"
        case .writing: "Writing it down"
        }
    }

    private var note: String? {
        guard model.hasFullAccess else { return "In Settings, under Apps, Unhurried, Keyboards. It can't record without it." }
        return model.phase == .idle ? model.problem : nil
    }
}

private struct Key<Face: View>: View {
    let label: String
    let press: () -> Void
    @ViewBuilder let face: () -> Face

    var body: some View {
        Button(action: press) {
            face().frame(maxWidth: .infinity).frame(height: 46).background(keyColour, in: .rect(cornerRadius: 9)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct Wrapped: UIViewRepresentable {
    let make: () -> UIView
    func makeUIView(context _: Context) -> UIView { make() }
    func updateUIView(_: UIView, context _: Context) {}
}
