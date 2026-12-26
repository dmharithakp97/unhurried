import SwiftUI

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

/// The app's mark. Its dot moves with the voice, and its curve comes back whenever the person is quiet.
struct FermataMark: View {
    var width: CGFloat
    var isListening = false
    var isWaiting = false
    var voice = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var scale: CGFloat { width / 220 }

    var body: some View {
        ZStack {
            Fermata(drawn: isListening && !isWaiting ? 0 : 1)
                .stroke(.primary, style: StrokeStyle(lineWidth: 9 * scale, lineCap: .round))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.7), value: isWaiting)
            Circle()
                .fill(Color.amber)
                .frame(width: 34 * scale, height: 34 * scale)
                .scaleEffect(isListening ? 1 + voice * 1.4 : 1)
                .offset(y: 26 * scale)
                .animation(reduceMotion ? nil : .linear(duration: 0.1), value: voice)
        }
        .frame(width: width, height: 170 * scale)
    }
}
