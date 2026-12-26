import AVFAudio
import Foundation
import Observation

/// Follows a dictation from the first tap to the typed text. The keyboard records, and the app writes it down. If iOS has
/// stopped the app, the recording waits until the app is open again, so nothing that was said is lost.
@MainActor @Observable
final class KeyboardModel {
    enum Phase { case idle, opening, listening, writing }

    private(set) var phase = Phase.idle
    /// The person has been quiet for a moment. Nothing happens because of it, except that the keyboard says so kindly.
    private(set) var isWaiting = false
    /// How loud the voice is right now, from 0 to 1.
    private(set) var voice = 0.0
    private(set) var problem: String?
    var needsGlobe = false
    var hasFullAccess = true

    /// Types a dictation.
    @ObservationIgnored var type: (String) -> Void = { _ in }
    /// Types one key.
    @ObservationIgnored var press: (String) -> Void = { _ in }
    @ObservationIgnored var delete: () -> Void = {}
    @ObservationIgnored var openApp: (URL) -> Void = { _ in }
    @ObservationIgnored let recorder = WebRecorder()

    private static let quietFor = 1.2
    private var sound: FileHandle?
    private var loudest = 0.05
    private var lastVoice = Date()
    /// When this keyboard last did something. What the app said before that is out of date.
    private var changed = Date.distantPast
    private var watching: [Task<Void, Never>] = []

    init() {
        recorder.heard = { [weak self] data, loudness in self?.heard(data, loudness) }
        recorder.stopped = { [weak self] heardSomething in self?.recorderStopped(heardSomething) }
    }

    // MARK: From the person

    func talk() {
        problem = nil
        guard hasFullAccess else { return }
        // The first time, only the app can ask for the microphone.
        guard AVAudioApplication.shared.recordPermission == .granted, let sound = Channel.shared.newSound() else { return listenInApp() }
        self.sound = sound
        loudest = 0.05
        lastVoice = Date()
        phase = .opening
        Channel.shared.send(.start)
        recorder.start()
    }

    func finish() {
        guard phase == .opening || phase == .listening else { return }
        phase = .writing
        Task {
            // People tap while the last sound is still on their lips.
            if recorder.isRecording { try? await Task.sleep(for: .milliseconds(250)) }
            stopRecording()
            changed = Date()
            Channel.shared.send(.finish)
            try? await Task.sleep(for: .milliseconds(800))
            if phase == .writing, Channel.shared.status.at < changed { openApp(URL(string: "unhurried://write")!) }
        }
    }

    /// The words are still kept in the app, but not typed.
    func cancel() {
        stopRecording()
        changed = Date()
        phase = .idle
        Channel.shared.send(.cancel)
        Channel.shared.removeSound()
    }

    // MARK: From iOS

    func appear() {
        guard hasFullAccess else { return }
        Channel.shared.noteKeyboard()
        watching = [
            Task { [weak self] in for await _ in Channel.shared.signals([.changed]) { self?.look() } },
            Task { [weak self] in
                while !Task.isCancelled {
                    self?.look()
                    try? await Task.sleep(for: .seconds(2))
                }
            },
        ]
#if targetEnvironment(simulator)
        watching.append(Task { [weak self] in
            while !Task.isCancelled {
                switch Recording.press() {
                case "talk": self?.talk()
                case "done": self?.finish()
                default: break
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        })
#endif
    }

    func disappear() {
        for task in watching { task.cancel() }
        watching = []
        guard recorder.isRecording else { return }
        stopRecording()
        phase = .idle
        Channel.shared.send(.finish)
    }

    func couldNotOpenApp() {
        phase = .idle
        problem = "Open the Unhurried app, then come back here."
    }

    // MARK: Inside

    /// Reads the app's note, and types a dictation that is waiting.
    private func look() {
        let status = Channel.shared.status
        if let finished = status.finished, finished.at.timeIntervalSinceNow > -Channel.forgottenAfter, finished.id != Channel.shared.typed {
            Channel.shared.noteTyped(finished.id)
            type(finished.text)
        }
        guard !recorder.isRecording, status.at >= changed else { return }
        let isNow = status.at.timeIntervalSinceNow > -4
        let before = phase
        phase = switch status.phase {
        case .opening where isNow: .opening
        case .listening where isNow: .listening
        case .writing where isNow: .writing
        default: .idle
        }
        isWaiting = status.isWaiting
        if phase == .idle, before != .idle { problem = isNow ? status.message : "Unhurried was closed. Open it, then come back here." }
    }

    private func heard(_ data: Data, _ loudness: Double) {
        if phase == .opening { phase = .listening }
        try? sound?.write(contentsOf: data)
        loudest = max(loudest * 0.995, loudness, 0.05)
        voice = min(1, loudness / loudest)
        if loudness > max(0.012, loudest * 0.12) { lastVoice = Date() }
        isWaiting = lastVoice.timeIntervalSinceNow < -Self.quietFor
    }

    /// A call came in, or iOS doesn't let the keyboard record.
    private func recorderStopped(_ heardSomething: Bool) {
        if heardSomething { return finish() }
        cancel()
        listenInApp()
    }

    /// The way that always works: the app opens and listens, and the person comes back here.
    private func listenInApp() { openApp(URL(string: "unhurried://talk")!) }

    private func stopRecording() {
        recorder.stop()
        try? sound?.close()
        sound = nil
        voice = 0
        isWaiting = false
    }
}
