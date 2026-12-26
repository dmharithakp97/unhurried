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

/// Follows a dictation from the first tap to the finished text, for the app and for the keyboard.
@MainActor @Observable
final class Center {
    enum Phase: Equatable { case idle, opening, listening, writing }

    private(set) var phase = Phase.idle
    /// How loud the voice is right now, from 0 to 1.
    private(set) var voice = 0.0
    /// The person has been quiet for a moment. Nothing happens because of it, except that the app says so kindly.
    private(set) var isWaiting = false
    private(set) var problem: String?
    private(set) var latest: Entry?
    /// The keyboard asked for this dictation, so the person should go back to where they were.
    private(set) var isForKeyboard = false
    private(set) var isReadyForKeyboard = false
    let history = History()
    let settings = Settings()
    let models = SpeechModels()

    private struct Engine {
        var english: EnglishRecogniser
        var sinhala: SinhalaRecogniser?
        var core: Core
    }

    private static let quietFor = 1.2
    private var engine: Task<Engine, Error>?
    private var microphone: Microphone?
    private var dictation: Dictation?
    private var adding: Task<Void, Never>?
    private var lastVoice = Date()
    private var loudest: Float = 0.05
    private var readyUntil = Date.distantPast
    private var pulse: Task<Void, Never>?

    init() {
        Task { [weak self] in
            for await signal in Channel.shared.signals([.start, .finish, .cancel]) { await self?.heard(signal) }
        }
    }

    // MARK: From the app and the keyboard

    func start(forKeyboard: Bool = false) async {
        guard phase == .idle, models.isReady else { return }
        problem = nil
        isForKeyboard = forKeyboard
        phase = .opening
        tellKeyboard()
        guard await Microphone.askPermission() else {
            return fail("Unhurried needs the microphone. Allow it in Settings, under Apps, Unhurried.")
        }
        do {
            let engine = engine ?? open()
            let dictation = Dictation(english: Later { try await engine.value.english },
                                      sinhala: settings.sinhala ? Later { try await engine.value.sinhala } : nil)
            self.dictation = dictation
            loudest = 0.05
            lastVoice = Date()
            if microphone == nil {
                microphone = Microphone { [weak self] samples in Task { @MainActor in self?.heard(samples) } }
            }
            try microphone?.open()
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Writes down what was said. `cancelled` keeps the words in the history, but the keyboard doesn't type them.
    func finish(cancelled: Bool = false) async {
        guard phase == .listening || phase == .opening, let dictation else { return }
        phase = .writing
        isWaiting = false
        voice = 0
        self.dictation = nil
        stayReady()
        tellKeyboard()
        do {
            await adding?.value
            let words = try await dictation.finish()
            let core = try await (engine ?? open()).value.core
            let text = try await core.clean(words, takeOutRepeats: settings.takeOutRepeats, takeOutFillers: settings.takeOutFillers)
            guard !text.isEmpty else {
                phase = .idle
                return tellKeyboard(message: "No words that time")
            }
            var entry = Entry(text: text)
            latest = entry
            phase = .idle
            tellKeyboard(text: cancelled ? nil : text, id: entry.id)
            if settings.keepHistory { history.add(entry) }
            entry.said = try await core.notice(words, in: dictation.samples)
            if latest?.id == entry.id { latest = entry }
            if settings.keepHistory { history.update(entry) }
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Opens the models ahead of time, so the first dictation doesn't wait for them.
    func prepare() { if models.isReady, engine == nil { _ = open() } }

    /// After a setting that changes which models are needed.
    func reopen() {
        engine = nil
        prepare()
    }

    func stopStayingReady() {
        readyUntil = .distantPast
        if phase == .idle { rest() }
    }

    // MARK: Inside

    private func heard(_ signal: Channel.Signal) async {
        switch signal {
        case .start: await start(forKeyboard: true)
        case .finish: await finish()
        case .cancel: await finish(cancelled: true)
        case .changed: break
        }
    }

    private func heard(_ samples: [Float]) {
        if phase == .opening {
            phase = .listening
            lastVoice = Date()
            tellKeyboard()
        }
        guard phase == .listening, let dictation else { return }
        let before = adding
        adding = Task {
            await before?.value
            await dictation.add(samples)
        }

        let level = (samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count))).squareRoot()
        loudest = max(loudest * 0.995, level, 0.05)
        voice = Double(min(1, level / loudest))
        if level > max(0.012, loudest * 0.12) { lastVoice = Date() }
        let waiting = Date().timeIntervalSince(lastVoice) > Self.quietFor
        if waiting != isWaiting {
            isWaiting = waiting
            tellKeyboard()
        }
    }

    private func open() -> Task<Engine, Error> {
        let sinhala = settings.sinhala
        let threads = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 2))
        let task = Task.detached(priority: .userInitiated) {
            guard let script = Bundle.main.url(forResource: "core", withExtension: "js") else { throw SpeechProblem("Part of the app is missing.") }
            return Engine(english: try EnglishRecogniser(folder: SpeechModels.folder.appending(path: SpeechModels.english), threads: threads),
                          sinhala: sinhala ? try SinhalaRecogniser(folder: SpeechModels.folder.appending(path: SpeechModels.sinhala), threads: threads) : nil,
                          core: try Core(script: script))
        }
        engine = task
        return task
    }

    private func fail(_ message: String) {
        problem = message
        phase = .idle
        dictation = nil
        engine = nil
        rest()
        tellKeyboard(message: message)
    }

    /// Keeps the microphone open for a while, because Apple doesn't let the keyboard open it again from another app.
    private func stayReady() {
        guard isForKeyboard || isReadyForKeyboard, settings.readyMinutes > 0 else { return rest() }
        readyUntil = Date().addingTimeInterval(Double(settings.readyMinutes) * 60)
        isReadyForKeyboard = true
        guard pulse == nil else { return }
        pulse = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                if self.phase == .idle, Date() > self.readyUntil { return self.rest() }
                self.tellKeyboard(quietly: true)
            }
        }
    }

    private func rest() {
        pulse?.cancel()
        pulse = nil
        isReadyForKeyboard = false
        microphone?.close()
        tellKeyboard()
    }

    private func tellKeyboard(text: String? = nil, id: UUID? = nil, message: String? = nil, quietly: Bool = false) {
        var status = Channel.shared.status
        status.phase = switch phase {
        case .idle: isReadyForKeyboard ? .ready : .asleep
        case .opening: .ready
        case .listening: isWaiting ? .waiting : .listening
        case .writing: .writing
        }
        if let text { (status.text, status.textID) = (text, id) }
        if !quietly { status.message = message }
        status.at = Date()
        Channel.shared.publish(status, quietly: quietly)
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
    /// How long the microphone stays open for the keyboard after a dictation, in minutes.
    var readyMinutes = value("readyMinutes", 5) { didSet { UserDefaults.standard.set(readyMinutes, forKey: "readyMinutes") } }
}
