import SwiftUI

private let keyColour = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.2) : .white })

struct KeyboardView: View {
    let model: KeyboardModel
    let globe: () -> UIView

    var body: some View {
        VStack(spacing: 10) {
            main.frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .sensoryFeedback(.impact, trigger: model.phase == .listening)
    }

    @ViewBuilder private var main: some View {
        switch model.phase {
        case .idle: idle
        case .opening: Text("One moment").font(.system(.title2, design: .serif))
        case .listening: listening
        case .writing: Text("Writing it down").font(.system(.title2, design: .serif))
        }
    }

    private var idle: some View {
        VStack(spacing: 10) {
            Button { model.talk() } label: {
                Label("Talk", systemImage: "mic.fill").font(.title2.weight(.semibold)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.hasFullAccess)
            .accessibilityIdentifier("keyboard-talk")
            Text(note).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private var note: String {
        guard model.hasFullAccess else { return "Allow Full Access for this keyboard, in Settings under Apps, Unhurried, Keyboards. It can't record without it." }
        return model.problem ?? "Take as long as you need."
    }

    private var listening: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                FermataMark(width: 76, isListening: true, isWaiting: model.isWaiting, voice: model.voice)
                Text(model.isWaiting ? "Take your time" : "Listening").font(.system(.title2, design: .serif)).contentTransition(.opacity)
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 10) {
                Button("Don't type it") { model.cancel() }.buttonStyle(.bordered)
                Button { model.finish() } label: { Text("Done").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).accessibilityIdentifier("keyboard-done")
            }
            .controlSize(.large)
        }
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
