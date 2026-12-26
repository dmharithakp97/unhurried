import AVFAudio

/// The iPhone's microphone as 16 kHz sound. It can stay open while the person is in another app, which is the only way
/// Apple lets a dictation start from the keyboard. Until a dictation starts, nothing it hears is kept.
final class Microphone: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate), channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private let heard: @Sendable ([Float]) -> Void

    init(_ heard: @escaping @Sendable ([Float]) -> Void) { self.heard = heard }

    var isOpen: Bool { engine.isRunning }

    static func askPermission() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func open() throws {
        guard !engine.isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        // Music keeps playing, and a headset's microphone is used if there is one.
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetoothHFP, .defaultToSpeaker])
        try session.setActive(true)

        let input = engine.inputNode
        let native = input.outputFormat(forBus: 0)
        guard native.sampleRate > 0, let converter = AVAudioConverter(from: native, to: format) else { throw SpeechProblem("The microphone isn't available right now.") }
        self.converter = converter
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: native) { [weak self] buffer, _ in self?.pass(buffer) }
        engine.prepare()
        try engine.start()
    }

    func close() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func pass(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let room = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 32
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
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
