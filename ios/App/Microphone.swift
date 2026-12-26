import AVFAudio

/// The iPhone's microphone as 16 kHz sound, for dictations that start in the app. The keyboard records by itself.
final class Microphone: @unchecked Sendable {
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate), channels: 1, interleaved: false)!
    private let heard: @Sendable ([Float]) -> Void
    private let lost: @Sendable () -> Void
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var watching: NSObjectProtocol?
    private(set) var isOpen = false
#if targetEnvironment(simulator)
    private var playing: Task<Void, Never>?
#endif

    /// `lost` is for when the microphone goes away and no other takes its place.
    init(heard: @escaping @Sendable ([Float]) -> Void, lost: @escaping @Sendable () -> Void) {
        self.heard = heard
        self.lost = lost
    }

    static func askPermission() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func open() throws {
        guard !isOpen else { return }
        let session = AVAudioSession.sharedInstance()
        // Music keeps playing, and a headset's microphone is used if there is one.
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetoothHFP, .defaultToSpeaker])
        try session.setActive(true)
        try listen()
    }

    func close() {
        if let watching { NotificationCenter.default.removeObserver(watching) }
        watching = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        converter = nil
        isOpen = false
#if targetEnvironment(simulator)
        playing?.cancel()
#endif
    }

    private func listen() throws {
#if targetEnvironment(simulator)
        if let recording = Recording.forApp {
            playing = Recording.play(recording) { [heard] in heard(KeyboardSound.numbers(in: $0)) }
            isOpen = true
            return
        }
#endif
        // A new engine every time, because an old one expects the sound of a headset that may be gone.
        let engine = AVAudioEngine()
        let native = engine.inputNode.outputFormat(forBus: 0)
        guard native.sampleRate > 0, native.channelCount > 0 else { throw SpeechProblem("The microphone isn't available right now.") }
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: native) { [weak self] buffer, _ in self?.pass(buffer) }
        engine.prepare()
        try engine.start()
        self.engine = engine
        isOpen = true
        watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            DispatchQueue.main.async { self?.change() }
        }
    }

    /// Headphones came or went, which stops the engine.
    private func change() {
        guard isOpen else { return }
        close()
        do { try listen() } catch { lost() }
    }

    private func pass(_ buffer: AVAudioPCMBuffer) {
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        let room = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 32
        guard let converter, let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
        var given = false
        converter.convert(to: converted, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        guard converted.frameLength > 0, let samples = converted.floatChannelData?[0] else { return }
        heard(Array(UnsafeBufferPointer(start: samples, count: Int(converted.frameLength))))
    }
}
