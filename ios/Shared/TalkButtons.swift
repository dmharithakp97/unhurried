import SwiftUI

/// One button to talk, which splits in two while someone does.
struct TalkButtons: View {
    /// Tells the app's buttons from the keyboard's.
    let name: String
    var isTalking: Bool
    var height: CGFloat = 60
    let talk: () -> Void
    let done: () -> Void
    let drop: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            if isTalking {
                Button("Don't type it", action: drop)
                    .buttonStyle(PillStyle(height: height, isMain: false))
                    .transition(.scale(scale: 0.5, anchor: .trailing).combined(with: .opacity))
            }
            Button(action: isTalking ? done : talk) {
                HStack(spacing: 8) {
                    if !isTalking { Image(systemName: "mic.fill") }
                    Text(isTalking ? "Done" : "Talk").contentTransition(.opacity)
                }
            }
            .buttonStyle(PillStyle(height: height))
            .accessibilityIdentifier(name + (isTalking ? "-done" : "-talk"))
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.2), value: isTalking)
        .sensoryFeedback(.impact, trigger: isTalking)
    }
}

struct PillStyle: ButtonStyle {
    var height: CGFloat = 60
    /// There is one main button on a screen.
    var isMain = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(isMain ? .title3.weight(.semibold) : .body)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isMain ? Color.onPencil : Color.pencil)
            .padding(.horizontal, 20)
            .frame(maxWidth: isMain ? .infinity : nil)
            .frame(height: height)
            .background(Color.pencil.opacity(isMain ? 1 : 0.14), in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
