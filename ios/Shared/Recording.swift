#if targetEnvironment(simulator)
import Foundation

/// The simulator hears nobody and has no fingers, so the tests hand it recordings and press its buttons. Recordings come as
/// slowly as a voice would, and are followed by silence. None of this is in the app that goes on a phone.
enum Recording {
    /// Opens the page with the field to try the keyboard in.
    static let showsKeyboard = ProcessInfo.processInfo.environment["SHOW"] == "keyboard"

    private static func file(_ name: String) -> URL? { Channel.shared.sound?.deletingLastPathComponent().appending(path: name) }

    /// Full Access can only be allowed by hand in the simulator's Settings.
    static var allowsFullAccess: Bool { file("full-access").map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// The button that the tests want pressed on the keyboard, once.
    static func press() -> String? {
        guard let url = file("press"),
              let name = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        try? FileManager.default.removeItem(at: url)
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let forApp = ProcessInfo.processInfo.environment["SOUND"].map { URL(fileURLWithPath: $0) }

    /// The keyboard can't see what the walk-through tells the app, so its recording goes through the shared folder.
    static var forKeyboard: URL? {
        guard let url = file("recording.pcm") else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func handOver() {
        guard let url = file("recording.pcm") else { return }
        try? FileManager.default.removeItem(at: url)
        if let given = ProcessInfo.processInfo.environment["KEYBOARD_SOUND"] { try? FileManager.default.copyItem(atPath: given, toPath: url.path) }
    }

    static func play(_ url: URL, to heard: @escaping @Sendable (Data) -> Void) -> Task<Void, Never> {
        Task.detached {
            let sound = (try? Data(contentsOf: url)) ?? Data()
            var at = 0
            while !Task.isCancelled {
                heard(at < sound.count ? sound.subdata(in: at..<min(sound.count, at + 3200)) : Data(count: 3200))
                at += 3200
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}
#endif
