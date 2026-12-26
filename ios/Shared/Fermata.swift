import SwiftUI

extension Color {
    /// Conductors mark their scores in blue pencil.
    static let pencil = Color("Pencil")
    static let amber = Color("Amber")
    /// For words on blue, which is dark by day and light by night.
    static let onPencil = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.07, alpha: 1) : .white })
}

/// A fermata: in music, hold this for as long as you like.
struct Fermata: Shape {
    var drawn = 1.0
    var animatableData: Double {
        get { drawn }
        set { drawn = newValue }
    }

    static func radius(in size: CGSize) -> CGFloat { min(size.width / 2, size.height * 0.62) }

    func path(in rect: CGRect) -> Path {
        let radius = Self.radius(in: rect.size)
        return Path { $0.addArc(center: CGPoint(x: rect.midX, y: rect.midY + radius * 0.55), radius: radius, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * drawn), clockwise: false) }
    }
}

/// The app's mark, which shows what is going on. The dot is the voice, and the curve is the time it may take.
struct FermataMark: View {
    enum Mood: Equatable {
        case resting
        /// The dot moves with the voice.
        case listening
        /// The person is quiet, so the curve comes back: hold this for as long as you like.
        case waiting
        /// The dot follows the curve from side to side.
        case writing
    }

    var width: CGFloat
    var mood = Mood.resting
    /// How loud the voice is, from 0 to 1.
    var voice = 0.0
    /// How much of the curve is there, for a download.
    var drawn = 1.0
    @State private var began = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let swing = 2.4
    private var scale: CGFloat { width / 220 }
    private var isTalking: Bool { mood == .listening || mood == .waiting }

    var body: some View {
        ZStack {
            Fermata(drawn: mood == .listening ? 0 : drawn)
                .stroke(.primary, style: StrokeStyle(lineWidth: 9 * scale, lineCap: .round))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.7), value: mood)
            TimelineView(.animation(paused: mood != .writing || reduceMotion)) { now in
                let seconds = now.date.timeIntervalSince(began)
                let turn: Double = sin(seconds * 2 * Double.pi / Self.swing) * Double.pi / 3
                ZStack {
                    dot.opacity(isTalking ? 0.22 : 0)
                        .scaleEffect(isTalking ? 1.15 + voice * 2.2 : 1)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.5), value: voice)
                    dot.scaleEffect(isTalking ? 1 + voice * 1.1 : 1)
                        .animation(reduceMotion ? nil : .linear(duration: 0.1), value: voice)
                }
                .modifier(UnderTheCurve(turn: turn, reach: mood == .writing && !reduceMotion ? 1 : 0, scale: scale))
                .animation(reduceMotion ? nil : .spring(duration: 0.5), value: mood)
            }
        }
        .frame(width: width, height: 170 * scale)
        .onChange(of: mood) { if mood == .writing { began = Date() } }
        .accessibilityHidden(true)
    }

    private var dot: some View { Circle().fill(Color.amber).frame(width: 34 * scale, height: 34 * scale) }
}

/// Takes the dot from its place in the middle to its way along the inside of the curve.
private struct UnderTheCurve: GeometryEffect {
    let turn: Double
    var reach: Double
    let scale: CGFloat
    var animatableData: Double {
        get { reach }
        set { reach = newValue }
    }

    func effectValue(size _: CGSize) -> ProjectionTransform {
        // Measured from the middle of the mark, whose curve has its own middle 58 lower.
        let rest = CGPoint(x: 0, y: 26)
        let along = CGPoint(x: sin(turn) * 66, y: 58 - cos(turn) * 66)
        return ProjectionTransform(CGAffineTransform(translationX: (rest.x + (along.x - rest.x) * reach) * scale, y: (rest.y + (along.y - rest.y) * reach) * scale))
    }
}
