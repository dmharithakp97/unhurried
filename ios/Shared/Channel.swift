import Foundation

/// How the keyboard and the app talk. Apple doesn't let a keyboard use the microphone, so the app listens and the
/// keyboard types: small notes go through the folder they share, and a signal without content says there is something new.
struct Channel: Sendable {
    enum Signal: String, CaseIterable {
        case start = "com.unhurried.start"
        case finish = "com.unhurried.finish"
        case cancel = "com.unhurried.cancel"
        case changed = "com.unhurried.changed"
    }

    struct Status: Codable, Equatable {
        enum Phase: String, Codable { case asleep, ready, listening, waiting, writing, failed }
        var phase = Phase.asleep
        /// The last dictation, for the keyboard to type once.
        var text: String?
        var textID: UUID?
        var message: String?
        var at = Date()

        /// The app says it is there every second while the microphone is open.
        var isAwake: Bool { phase != .asleep && Date().timeIntervalSince(at) < 4 }
    }

    static let shared = Channel()

    /// Installing with a free Apple ID can rename the shared folder, so its name is read from what Apple signed.
    private static let group: String = {
        let usual = "group.com.unhurried.shared"
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let signed = try? Data(contentsOf: url),
              let from = signed.range(of: Data("<plist".utf8)), let to = signed.range(of: Data("</plist>".utf8)),
              let plist = try? PropertyListSerialization.propertyList(from: signed[from.lowerBound..<to.upperBound], format: nil) as? [String: Any],
              let allowed = plist["Entitlements"] as? [String: Any],
              let groups = allowed["com.apple.security.application-groups"] as? [String] else { return usual }
        return groups.first { $0.contains("unhurried") } ?? groups.first ?? usual
    }()

    private var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.group)?.appending(path: "status.json")
    }

    var isShared: Bool { file != nil }

    var status: Status {
        guard let file, let data = try? Data(contentsOf: file) else { return Status() }
        return (try? JSONDecoder().decode(Status.self, from: data)) ?? Status()
    }

    func publish(_ status: Status, quietly: Bool = false) {
        guard let file, let data = try? JSONEncoder().encode(status) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        if !quietly { send(.changed) }
    }

    func send(_ signal: Signal) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(signal.rawValue as CFString), nil, nil, true)
    }

    /// Signals as they come, until whoever is listening stops.
    func signals(_ wanted: [Signal]) -> AsyncStream<Signal> {
        AsyncStream { stream in
            let post = SignalPost { stream.yield($0) }
            post.listen(to: wanted)
            stream.onTermination = { _ in post.stop() }
        }
    }
}

private final class SignalPost: @unchecked Sendable {
    private let heard: (Channel.Signal) -> Void
    private let center = CFNotificationCenterGetDarwinNotifyCenter()

    init(_ heard: @escaping (Channel.Signal) -> Void) { self.heard = heard }

    func listen(to signals: [Channel.Signal]) {
        let me = Unmanaged.passRetained(self).toOpaque()
        for signal in signals {
            CFNotificationCenterAddObserver(center, me, { _, me, name, _, _ in
                guard let me, let name = name?.rawValue as String?, let signal = Channel.Signal(rawValue: name) else { return }
                Unmanaged<SignalPost>.fromOpaque(me).takeUnretainedValue().heard(signal)
            }, signal.rawValue as CFString, nil, .deliverImmediately)
        }
    }

    func stop() {
        let me = Unmanaged.passUnretained(self)
        CFNotificationCenterRemoveEveryObserver(center, me.toOpaque())
        me.release()
    }
}
