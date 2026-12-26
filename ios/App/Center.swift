import AVFAudio
import Foundation
import Observation
import UIKit

/// One finished dictation, as it is kept on the phone.
struct Entry: Codable, Identifiable, Hashable {
    var id = UUID()
    var at = Date()
    var text: String
    var said: [Said]?
}

/// Follows a dictation from the first sound to the finished text, whether it comes from this app or from the keyboard.
@MainActor @Observable
final class Center {
    enum Phase: Equatable { case idle, opening, listening, writing }
    enum Source { case microphone, keyboard }

    private(set) var phase = Phase.idle
    /// How loud the voice is right now, from 0 to 1.
    private(set) var voice = 0.0
    /// The person has been quiet for a moment. Nothing happens because of it, except that the app says so kindly.
    private(set) var isWaiting = false
    private(set) var problem: String?
    private(set) var latest: Entry?
    /// The keyboard is waiting for this one, so the person should go back to where they were.
    private(set) var isForKeyboard = false
    /// The app goes on running behind others, so that the keyboard finds it.
    private(set) var isStayingReady = false
    let history = History()
    let settings = Settings()
    let models = SpeechModels()

    private struct Engine: Sendable {
        var english: EnglishRecogniser
        var sinhala: SinhalaRecogniser?
        var core: Core
        /// Marking takes longer than cleaning up, and must not hold up the next dictation.
        var marks: Core
    }

    private static let quietFor = 1.2
    private static let modelsStayFor: TimeInterval = 300
    private var engine: Task<Engine, Error>?
    @ObservationIgnored private var microphone: Microphone!
    private let silence = Silence()
    private var keyboardSound: KeyboardSound?
    private var dictation: Dictation?
    private var isFinishing = false
    private var adding: Task<Void, Never>?
    private var following: Task<Void, Never>?
    private var watching: Task<Void, Never>?
    private var note = Channel.Status()
    private var lastSound = Date()
    private var lastVoice = Date()
    private var loudest: Float = 0.05
    private var readyUntil = Date.distantPast
    private var lastUsed = Date()

    init() {
#if targetEnvironment(simulator)
        Recording.handOver()
#endif
        microphone = Microphone(
            heard: { samples in Task { @MainActor [weak self] in self?.heard(samples) } },
            lost: { Task { @MainActor [weak self] in await self?.finish() } }
        )
        Task { [weak self] in
            for await signal in Channel.shared.signals([.start, .finish, .cancel]) { await self?.heard(signal) }
        }
        Task { [weak self] in
            for await note in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) {
                self?.interrupted(note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
            }
        }
    }

    // MARK: From the person

    func start(_ source: Source = .microphone, forKeyboard: Bool = false) async {
        guard models.isReady else { return }
        while phase == .writing { try? await Task.sleep(for: .milliseconds(50)) }
        if forKeyboard { isForKeyboard = true }
        guard phase == .idle else { return }
        // If iOS had paused the app, the keyboard's signal can come after its recording is already written down.
        let recorded = source == .keyboard ? KeyboardSound() : nil
        guard source == .microphone || recorded != nil else { return }
        isForKeyboard = forKeyboard
        problem = nil
        note.message = nil
        note.finished = nil
        change(to: .opening)
        do {
            let engine = engine ?? open()
            dictation = Dictation(english: Later { try await engine.value.english },
                                  sinhala: settings.sinhala ? Later { try await engine.value.sinhala } : nil)
            loudest = 0.05
            lastSound = Date()
            lastVoice = Date()
            follow()
            switch source {
            case .microphone:
                guard await Microphone.askPermission() else {
                    throw SpeechProblem("Unhurried needs the microphone. Allow it in Settings, under Apps, Unhurried.")
                }
                silence.stop()
                try microphone.open()
            case .keyboard: keyboardSound = recorded
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Writes down what was said. `cancelled` keeps the words in the history, but the keyboard doesn't type them.
    func finish(cancelled: Bool = false) async {
        guard phase == .listening || phase == .opening, !isFinishing, let dictation else { return }
        isFinishing = true
        defer { isFinishing = false }
        // Without this, iOS stops the app within seconds if it is behind another and the microphone closes.
        let unfinished = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(unfinished) }

        // People tap while the last sound is still on their lips.
        if microphone.isOpen { try? await Task.sleep(for: .milliseconds(250)) }
        hearKeyboard()
        self.dictation = nil
        voice = 0
        isWaiting = false
        change(to: .writing)
        closeMicrophone()
        do {
            await adding?.value
            let words = try await dictation.finish()
            let engine = try await (engine ?? open()).value
            let text = try await engine.core.clean(words, takeOutRepeats: settings.takeOutRepeats, takeOutFillers: settings.takeOutFillers)
            forgetKeyboardSound()
            lastUsed = Date()
            guard !text.isEmpty else {
                if !cancelled { say("No words that time.") }
                return change(to: .idle)
            }
            var entry = Entry(text: text)
            latest = entry
            if isForKeyboard, !cancelled {
                note.finished = Channel.Finished(id: entry.id, text: text, at: Date())
                if !Channel.shared.isShared {
                    UIPasteboard.general.string = text
                    problem = "Copied. Swipe back and paste it."
                }
            }
            change(to: .idle)
            if isForKeyboard { stayReady() }
            if settings.keepHistory { history.add(entry) }
            guard let said = try? await engine.marks.notice(words, in: dictation.samples) else { return }
            entry.said = said
            if latest?.id == entry.id { latest = entry }
            if settings.keepHistory { history.update(entry) }
        } catch {
            fail(error.localizedDescription)
        }
    }

    // MARK: From iOS

    /// The app came to the front.
    func wake() {
        guard models.isReady else { return }
        prepare()
        stayReady()
        guard phase == .idle else { return }
        let isStillWanted = note.finished.map { $0.id != Channel.shared.typed && $0.at.timeIntervalSinceNow > -Channel.forgottenAfter } ?? false
        if !isStillWanted { isForKeyboard = false }
        guard KeyboardSound.isWaiting else { return }
        Task {
            await start(.keyboard, forKeyboard: true)
            await finish()
        }
    }

    /// The keyboard couldn't record, so it opened the app to listen here.
    func listenForKeyboard() async {
        // iOS refuses the microphone to an app that isn't quite open yet.
        for _ in 0..<100 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(30)) }
        await start(forKeyboard: true)
    }

    private func interrupted(_ type: UInt?) {
        guard let type, let what = AVAudioSession.InterruptionType(rawValue: type) else { return }
        if what == .began {
            // A call or an alarm. What was said so far is written down.
            if microphone.isOpen { Task { await finish() } }
        } else if isStayingReady, !microphone.isOpen {
            try? silence.play()
        }
    }

    // MARK: Staying ready

    /// Plays silence for some hours, because otherwise iOS stops the app as soon as another is in front, and the keyboard
    /// has to open it again.
    func stayReady() {
        guard settings.readyHours > 0, Channel.shared.hasKeyboard else { return rest() }
        readyUntil = Date().addingTimeInterval(Double(settings.readyHours) * 3600)
        guard !isStayingReady, !microphone.isOpen else { return }
        do { try silence.play() } catch { return }
        isStayingReady = true
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled else { return }
                self.tidy()
            }
        }
    }

    private func tidy() {
        guard phase == .idle, UIApplication.shared.applicationState == .background else { return }
        // iOS closes big apps first, so the models only stay while they are being used. They open again while you talk.
        if lastUsed.timeIntervalSinceNow < -Self.modelsStayFor { engine = nil }
        if readyUntil < Date() { rest() }
    }

    private func rest() {
        watching?.cancel()
        watching = nil
        guard isStayingReady else { return }
        isStayingReady = false
        silence.stop()
        if !microphone.isOpen { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    /// Opens the models ahead of time, so the first dictation doesn't wait for them.
    private func prepare() {
        lastUsed = Date()
        if engine == nil { _ = open() }
    }

    /// After a setting that changes which models are needed.
    func reopen() {
        engine = nil
        prepare()
    }

    // MARK: Inside

    private func heard(_ signal: Channel.Signal) async {
        switch signal {
        case .start:
            await start(.keyboard, forKeyboard: true)
            stayReady()
        case .finish:
            isForKeyboard = true
            await finish()
        case .cancel: await finish(cancelled: true)
        case .changed: break
        }
    }

    private func heard(_ samples: [Float]) {
        guard !samples.isEmpty, phase == .opening || phase == .listening, let dictation else { return }
        lastSound = Date()
        if phase == .opening {
            lastVoice = Date()
            change(to: .listening)
        }
        let before = adding
        adding = Task {
            await before?.value
            await dictation.add(samples)
        }

        let level = (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
        loudest = max(loudest * 0.995, level, 0.05)
        voice = Double(min(1, level / loudest))
        if level > max(0.012, loudest * 0.12) { lastVoice = Date() }
        let waiting = lastVoice.timeIntervalSinceNow < -Self.quietFor
        if waiting != isWaiting {
            isWaiting = waiting
            tellKeyboard()
        }
    }

    private func hearKeyboard() { if let keyboardSound { heard(keyboardSound.next()) } }

    /// While a dictation goes on, this fetches what the keyboard recorded and gives it a sign of life every second.
    private func follow() {
        following?.cancel()
        following = Task { [weak self] in
            var turns = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled, self.phase != .idle else { return }
                turns += 1
                if turns % 10 == 0 { self.tellKeyboard() }
                guard self.keyboardSound != nil, self.phase != .writing else { continue }
                self.hearKeyboard()
                // The keyboard went away without a word.
                if self.lastSound.timeIntervalSinceNow < (self.phase == .opening ? -8 : -4) { Task { await self.finish() } }
            }
        }
    }

    private func open() -> Task<Engine, Error> {
        let sinhala = settings.sinhala
        let task = Task.detached(priority: .userInitiated) {
            guard let script = Bundle.main.url(forResource: "core", withExtension: "js") else { throw SpeechProblem("Part of the app is missing.") }
            let english = try EnglishRecogniser(folder: SpeechModels.folder.appending(path: SpeechModels.english))
            let other = try sinhala ? SinhalaRecogniser(folder: SpeechModels.folder.appending(path: SpeechModels.sinhala)) : nil
            return Engine(english: english, sinhala: other, core: try Core(script: script), marks: try Core(script: script))
        }
        engine = task
        return task
    }

    private func closeMicrophone() {
        guard microphone.isOpen else { return }
        microphone.close()
        if isStayingReady {
            try? silence.play()
        } else {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func forgetKeyboardSound() {
        guard keyboardSound != nil else { return }
        keyboardSound = nil
        Channel.shared.removeSound()
    }

    private func fail(_ message: String) {
        say(message)
        dictation = nil
        engine = nil
        closeMicrophone()
        forgetKeyboardSound()
        change(to: .idle)
    }

    private func say(_ message: String) {
        problem = message
        note.message = message
    }

    private func change(to new: Phase) {
        phase = new
        tellKeyboard()
    }

    private func tellKeyboard() {
        note.phase = switch phase {
        case .idle: .ready
        case .opening: .opening
        case .listening: .listening
        case .writing: .writing
        }
        note.isWaiting = isWaiting
        note.at = Date()
        Channel.shared.publish(note)
    }
}

/// A recogniser that is still opening. Sound that arrives meanwhile waits for it.
private struct Later: Recogniser {
    let ready: @Sendable () async throws -> Recogniser?
    init(_ ready: @escaping @Sendable () async throws -> Recogniser?) { self.ready = ready }
    func words(in samples: [Float]) async throws -> [Word] { try await ready()?.words(in: samples) ?? [] }
}

/// Past dictations, in one file in the app's own folder. The sound itself is never kept.
@MainActor @Observable
final class History {
    private(set) var entries: [Entry] = []
    private let file = URL.documentsDirectory.appending(path: "history.json")
    private static let most = 2000

    init() {
        guard let data = try? Data(contentsOf: file) else { return }
        entries = (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    func add(_ entry: Entry) {
        entries.insert(entry, at: 0)
        entries = Array(entries.prefix(Self.most))
        save()
    }

    func update(_ entry: Entry) {
        guard let i = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[i] = entry
        save()
    }

    func remove(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func removeAll() {
        entries = []
        save()
    }

    private func save() {
        try? JSONEncoder().encode(entries).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

@MainActor @Observable
final class Settings {
    private static func value<T>(_ key: String, _ usual: T) -> T { UserDefaults.standard.object(forKey: key) as? T ?? usual }

    var sinhala = value("sinhala", true) { didSet { UserDefaults.standard.set(sinhala, forKey: "sinhala") } }
    var takeOutRepeats = value("takeOutRepeats", true) { didSet { UserDefaults.standard.set(takeOutRepeats, forKey: "takeOutRepeats") } }
    var takeOutFillers = value("takeOutFillers", true) { didSet { UserDefaults.standard.set(takeOutFillers, forKey: "takeOutFillers") } }
    var keepHistory = value("keepHistory", true) { didSet { UserDefaults.standard.set(keepHistory, forKey: "keepHistory") } }
    var showMarks = value("showMarks", true) { didSet { UserDefaults.standard.set(showMarks, forKey: "showMarks") } }
    /// How long the app stays awake for the keyboard after it was last used.
    var readyHours = value("readyHours", 4) { didSet { UserDefaults.standard.set(readyHours, forKey: "readyHours") } }
}
