import SwiftUI

struct TalkView: View {
    @Environment(Center.self) private var center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isListening: Bool { center.phase == .listening }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            Button(action: tap) { mark }
                .buttonStyle(.plain)
                .disabled(center.phase == .writing || center.phase == .opening)
                .accessibilityLabel(isListening ? "Done" : "Talk")
                .sensoryFeedback(.impact, trigger: isListening)
            Text(title)
                .font(.system(.title, design: .serif))
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: title)
                .padding(.top, 20)
            Text(detail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
                .padding(.horizontal, 32)
            controls.padding(.top, 24)
            Spacer(minLength: 24)
            if let latest = center.latest, center.phase == .idle { LatestView(entry: latest) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var mark: some View {
        ZStack {
            Fermata(drawn: isListening && !center.isWaiting ? 0 : 1)
                .stroke(.primary, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.7), value: center.isWaiting)
            Circle()
                .fill(Color.amber)
                .frame(width: 34, height: 34)
                .scaleEffect(isListening ? 1 + center.voice * 1.4 : 1)
                .offset(y: 26)
                .animation(reduceMotion ? nil : .linear(duration: 0.1), value: center.voice)
        }
        .frame(width: 220, height: 170)
        .contentShape(.rect)
    }

    private var title: String {
        switch center.phase {
        case .idle: "Talk"
        case .opening: "One moment"
        case .listening: center.isWaiting ? "Take your time" : "Listening"
        case .writing: "Writing it down"
        }
    }

    private var detail: String {
        if let problem = center.problem { return problem }
        switch center.phase {
        case .idle: return "Tap, and take as long as you need."
        case .listening where center.isForKeyboard: return "Swipe back to your app. It keeps listening."
        case .listening: return "Tap again when you've finished."
        default: return " "
        }
    }

    @ViewBuilder private var controls: some View {
        if isListening {
            HStack(spacing: 12) {
                Button("Don't type it") { Task { await center.finish(cancelled: true) } }.buttonStyle(.bordered)
                Button("Done") { Task { await center.finish() } }.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
    }

    private func tap() {
        Task { if isListening { await center.finish() } else { await center.start() } }
    }
}

/// What was just said, ready to copy.
private struct LatestView: View {
    @Environment(Center.self) private var center
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                Text(entry.text)
                    .font(.system(.title3, design: .serif))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if center.settings.showMarks, let said = entry.said, said.hasMarks { MarkedText(said: said).padding(.top, 6) }
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                CopyButton(text: entry.text)
                ShareLink(item: entry.text).labelStyle(.titleAndIcon)
            }
            .buttonStyle(.bordered)
        }
        .padding(18)
        .background(.background.secondary, in: .rect(cornerRadius: 22))
        .padding(16)
    }
}

struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
            UIPasteboard.general.string = text
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        }
    }
}
