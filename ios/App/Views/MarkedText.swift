import SwiftUI

extension [Said] {
    var hasMarks: Bool { contains { $0.again != nil || $0.held != nil || $0.pause != nil } }
}

/// How something was said: a curve over repeats, a line over held sounds, a fermata for each silence.
struct MarkedText: View {
    let said: [Said]

    private enum Piece: Hashable {
        case word(Said)
        case tie([Said])
        case pause(Double)
    }

    var body: some View {
        Flow(spacing: 5, lineSpacing: 9) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .word(let item): word(item)
                case .pause(let seconds): pause(seconds)
                case .tie(let items):
                    HStack(spacing: 5) { ForEach(Array(items.enumerated()), id: \.offset) { _, item in item.pause.map { AnyView(pause($0)) } ?? AnyView(word(item)) } }
                        .overlay(alignment: .top) { Tie().stroke(Color.pencil, style: StrokeStyle(lineWidth: 1.8, lineCap: .round)).frame(height: 7).offset(y: -6) }
                }
            }
        }
        .font(.system(.subheadline, design: .serif))
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    /// Repeats belong with the word they led up to. Ums stand on their own.
    private var pieces: [Piece] {
        var pieces: [Piece] = []
        var run: [Said] = []
        func close(with word: Said? = nil) {
            if run.contains(where: { $0.again != nil && $0.again != "filler" }) {
                pieces.append(.tie(run + (word.map { [$0] } ?? [])))
            } else {
                for item in run { pieces.append(item.pause.map(Piece.pause) ?? .word(item)) }
                if let word { pieces.append(.word(word)) }
            }
            run = []
        }
        for item in said {
            if let pause = item.pause {
                if run.isEmpty { pieces.append(.pause(pause)) } else { run.append(item) }
            } else if item.again != nil {
                run.append(item)
            } else {
                close(with: item)
            }
        }
        close()
        return pieces
    }

    private func word(_ item: Said) -> some View {
        Text(item.text ?? "")
            .foregroundStyle(item.again == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.pencil))
            .overlay(alignment: .top) { if item.held != nil { Capsule().fill(Color.pencil).frame(height: 1.8).offset(y: -2) } }
            .accessibilityLabel(spoken(item))
    }

    private func spoken(_ item: Said) -> String {
        var words = item.text ?? ""
        if let held = item.held { words += ", held for \(held.formatted()) seconds" }
        if item.again != nil { words += ", repeated" }
        return words
    }

    private func pause(_ seconds: Double) -> some View {
        HStack(spacing: 3) {
            ZStack {
                Fermata().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                Circle().frame(width: 3.4, height: 3.4).offset(y: 3)
            }
            .frame(width: 16, height: 13)
            Text("\(seconds.formatted()) s").font(.caption)
        }
        .foregroundStyle(Color.pencil)
        .accessibilityElement()
        .accessibilityLabel("\(seconds.formatted()) seconds of silence")
    }
}

private struct Tie: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + 2, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - 2, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.6))
        }
    }
}

/// Lays words out in lines, like text.
struct Flow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let places = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for (subview, place) in zip(subviews, arrange(subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var at = CGPoint.zero
        var line: CGFloat = 0
        return subviews.map { subview in
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if at.x > 0, at.x + size.width > width {
                at = CGPoint(x: 0, y: at.y + line + lineSpacing)
                line = 0
            }
            defer {
                at.x += size.width + spacing
                line = max(line, size.height)
            }
            return CGRect(origin: at, size: size)
        }
    }
}
