import SwiftUI
import UIKit

/// A keyboard with one job. The app listens and writes; this shows what it's doing and types the result.
final class KeyboardViewController: UIInputViewController {
    private let model = KeyboardModel()
    private var following: Task<Void, Never>?
    private var checking: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        model.type = { [weak self] text in self?.textDocumentProxy.insertText(text) }
        model.delete = { [weak self] in self?.textDocumentProxy.deleteBackward() }
        model.open = { [weak self] url in self?.open(url) }

        let host = UIHostingController(rootView: KeyboardView(model: model, globe: { [weak self] in self?.globe() }))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            view.heightAnchor.constraint(equalToConstant: 250),
        ])
        host.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.needsGlobe = needsInputModeSwitchKey
        model.look()
        following = Task { [model] in for await _ in Channel.shared.signals([.changed]) { await model.look() } }
        // The app may be closed by iOS without a word, so its last sign of life is checked too.
        checking = Task { [model] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await model.look()
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        following?.cancel()
        checking?.cancel()
    }

    private func globe() -> UIView {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "globe"), for: .normal)
        button.tintColor = .label
        button.accessibilityLabel = "Next keyboard"
        button.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        return button
    }

    /// Keyboards have no official way to open their own app, so this asks whatever above it can open a link.
    private func open(_ url: URL) {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var next: UIResponder? = self
        while let responder = next {
            if responder.responds(to: selector), let method = responder.method(for: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                unsafeBitCast(method, to: Open.self)(responder, selector, url as NSURL, [:], nil)
                return
            }
            next = responder.next
        }
        model.couldNotOpen = true
    }
}

@MainActor @Observable
final class KeyboardModel {
    private(set) var status = Channel.Status()
    var needsGlobe = true
    var couldNotOpen = false
    @ObservationIgnored var type: (String) -> Void = { _ in }
    @ObservationIgnored var delete: () -> Void = {}
    @ObservationIgnored var open: (URL) -> Void = { _ in }
    /// The dictation this keyboard is waiting for. Without it, an old one would be typed again.
    private var isWaitingForText = false
    private var lastTyped: UUID?

    var isAwake: Bool { status.isAwake }

    func look() {
        let new = Channel.shared.status
        if lastTyped == nil, !isWaitingForText, new.phase != .listening, new.phase != .waiting, new.phase != .writing { lastTyped = new.textID }
        if [.listening, .waiting, .writing].contains(new.phase), new.isAwake { isWaitingForText = true }
        if isWaitingForText, let id = new.textID, id != lastTyped, let text = new.text, new.phase == .ready || new.phase == .asleep {
            lastTyped = id
            isWaitingForText = false
            type(text + " ")
        }
        status = new
    }

    func talk() {
        couldNotOpen = false
        lastTyped = Channel.shared.status.textID
        isWaitingForText = true
        if isAwake { Channel.shared.send(.start) } else { open(URL(string: "unhurried://talk")!) }
    }

    func finish() { Channel.shared.send(.finish) }

    func cancel() {
        isWaitingForText = false
        Channel.shared.send(.cancel)
    }
}

struct KeyboardView: View {
    let model: KeyboardModel
    let globe: () -> UIView

    private var phase: Channel.Status.Phase { model.isAwake ? model.status.phase : .asleep }

    var body: some View {
        VStack(spacing: 10) {
            Group {
                switch phase {
                case .listening, .waiting: listening
                case .writing: Label("Writing it down", systemImage: "ellipsis").font(.system(.title3, design: .serif))
                default: talk
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 8) {
                if model.needsGlobe { Wrapped(make: globe).frame(width: 48, height: 46).background(.background.opacity(0.7), in: .rect(cornerRadius: 9)) }
                key("space") { model.type(" ") }.frame(maxWidth: .infinity)
                key(systemImage: "return", label: "Return") { model.type("\n") }.frame(width: 64)
                key(systemImage: "delete.left", label: "Delete") { model.delete() }.buttonRepeatBehavior(.enabled).frame(width: 64)
            }
        }
        .padding(8)
        .tint(Color("Pencil"))
    }

    private var talk: some View {
        VStack(spacing: 8) {
            Button { model.talk() } label: {
                Label("Talk", systemImage: "mic.fill").font(.title2.weight(.semibold)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Text(note).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private var note: String {
        if !Channel.shared.isShared { return "Allow Full Access for this keyboard in Settings, so it can reach the Unhurried app." }
        if model.couldNotOpen { return "Open the Unhurried app and tap Talk there, then come back." }
        if let message = model.status.message, model.isAwake { return message }
        return model.isAwake ? "Take as long as you need." : "Opens Unhurried to listen. Then swipe back here."
    }

    private var listening: some View {
        VStack(spacing: 12) {
            Text(phase == .waiting ? "Take your time" : "Listening").font(.system(.title2, design: .serif)).contentTransition(.opacity)
            HStack(spacing: 10) {
                Button("Don't type it") { model.cancel() }.buttonStyle(.bordered)
                Button { model.finish() } label: { Text("Done").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
    }

    private func key(_ title: String? = nil, systemImage: String? = nil, label: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group { if let systemImage { Image(systemName: systemImage) } else { Text(title ?? "") } }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(.background.opacity(0.7), in: .rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title ?? "")
    }
}

private struct Wrapped: UIViewRepresentable {
    let make: () -> UIView
    func makeUIView(context _: Context) -> UIView { make() }
    func updateUIView(_: UIView, context _: Context) {}
}
