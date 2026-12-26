import SwiftUI

struct TalkView: View {
    @Environment(Center.self) private var center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShowingKeyboardHelp = false

    private var isListening: Bool { center.phase == .listening }
    private var isBusy: Bool { center.phase == .opening || center.phase == .writing }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)
            FermataMark(width: 220, mood: mood, voice: center.voice)
                .contentShape(.rect)
                .onTapGesture { if !isBusy { tap() } }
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
            if center.phase == .idle, !Channel.shared.hasKeyboard {
                Button("Use it in other apps") { isShowingKeyboardHelp = true }.buttonStyle(PillStyle(height: 40, isMain: false)).padding(.top, 20)
            }
            Spacer(minLength: 16)
            if let latest = center.latest, center.phase == .idle {
                LatestView(entry: latest).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            TalkButtons(name: "app", isTalking: isListening, talk: { tap() }, done: { tap() }, drop: { Task { await center.finish(cancelled: true) } })
                .disabled(isBusy)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.15), value: center.phase)
        .sensoryFeedback(.success, trigger: center.latest?.id)
        .sheet(isPresented: $isShowingKeyboardHelp) { NavigationStack { KeyboardHelp() } }
#if targetEnvironment(simulator)
        .onAppear { isShowingKeyboardHelp = Recording.showsKeyboard }
#endif
    }

    private var mood: FermataMark.Mood {
        switch center.phase {
        case .idle: .resting
        case .opening: .listening
        case .listening: center.isWaiting ? .waiting : .listening
        case .writing: .writing
        }
    }

    private var title: String {
        switch center.phase {
        case .idle: "Take as long as you need."
        case .opening: "One moment"
        case .listening: center.isWaiting ? "Take your time" : "Listening"
        case .writing: "Writing it down"
        }
    }

    private var detail: String {
        if let problem = center.problem { return problem }
        switch center.phase {
        case .idle where center.isForKeyboard && center.latest != nil: return "Swipe back, and the keyboard types it."
        case .idle: return "Tap Talk, in English, Sinhala or both."
        case .listening where center.isForKeyboard: return "Swipe back to your app. It keeps listening."
        case .listening: return "It only stops when you tap Done."
        default: return " "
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
                    .accessibilityIdentifier("latest")
                    .frame(maxWidth: .infinity, alignment: .leading)
                if center.settings.showMarks, let said = entry.said, said.hasMarks { MarkedText(said: said).padding(.top, 6) }
            }
            .frame(maxHeight: 300)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                CopyButton(text: entry.text)
                ShareLink(item: entry.text).labelStyle(.titleAndIcon)
            }
            .buttonStyle(PillStyle(height: 40, isMain: false))
        }
        .padding(18)
        .background(.background.secondary, in: .rect(cornerRadius: 22))
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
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
