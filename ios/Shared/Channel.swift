import Foundation

/// How the keyboard and the app work together. A keyboard has no room for the speech models, so it records and types, and
/// the app turns the sound into words. The sound and a few small notes go through the folder they share, and signals
/// without content say that there is something new.
struct Channel: Sendable {
    enum Signal: String, CaseIterable {
        /// The keyboard has started to record.
        case start = "com.unhurried.start"
        case finish = "com.unhurried.finish"
        case cancel = "com.unhurried.cancel"
        /// The app has changed its note.
        case changed = "com.unhurried.changed"
    }

    /// The app's note to the keyboard. Nobody else writes it.
    struct Status: Codable, Equatable {
        enum Phase: String, Codable { case ready, opening, listening, writing }
        var phase = Phase.ready
        /// The person has been quiet for a moment.
        var isWaiting = false
        var finished: Finished?
        var message: String?
        /// While a dictation goes on, this is never more than a second old. If it is, iOS has stopped the app.
        var at = Date.distantPast
    }

    /// A dictation for the keyboard to type, once.
    struct Finished: Codable, Equatable {
        var id: UUID
        var text: String
        var at: Date
    }

    static let shared = Channel()
    /// A dictation that nobody came back for in this many seconds isn't typed any more. The app still has it.
    static let forgottenAfter = 120.0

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

    private var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.group) }

    /// Apple can refuse the shared folder to an app that isn't signed the usual way.
    var isShared: Bool { folder != nil }

    private func read(_ name: String) -> Data? { folder.flatMap { try? Data(contentsOf: $0.appending(path: name)) } }

    private func write(_ data: Data, _ name: String) {
        guard let folder else { return }
        try? data.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Notes

    var status: Status { read("status.json").flatMap { try? JSONDecoder().decode(Status.self, from: $0) } ?? Status() }

    func publish(_ status: Status) {
        guard let data = try? JSONEncoder().encode(status) else { return }
        write(data, "status.json")
        send(.changed)
    }

    /// The dictation that was typed last. iOS makes new keyboards all the time, and none of them may type it again.
    var typed: UUID? { read("typed").flatMap { UUID(uuidString: String(decoding: $0, as: UTF8.self)) } }

    func noteTyped(_ id: UUID) { write(Data(id.uuidString.utf8), "typed") }

    /// Whether the keyboard has ever been up with Full Access. Without that it can't write here.
    var hasKeyboard: Bool { read("keyboard") != nil }

    func noteKeyboard() { if !hasKeyboard { write(Data("yes".utf8), "keyboard") } }

    // MARK: Sound

    /// What the keyboard records, as 16-bit numbers at 16 kHz. The app reads it while it grows, and deletes it when the
    /// words are written.
    var sound: URL? { folder?.appending(path: "sound.pcm") }

    func newSound() -> FileHandle? {
        guard let sound, FileManager.default.createFile(atPath: sound.path, contents: nil) else { return nil }
        return try? FileHandle(forWritingTo: sound)
    }

    func removeSound() { if let sound { try? FileManager.default.removeItem(at: sound) } }

    // MARK: Signals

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
