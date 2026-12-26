import AVFAudio

/// Plays silence. iOS lets an app run behind another only while it makes a sound, and the keyboard needs this one to be
/// there. Music and calls go on as if it weren't playing.
@MainActor
final class Silence {
    private var player: AVAudioPlayer?

    func play() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, options: .mixWithOthers)
        try session.setActive(true)
        let player = try player ?? AVAudioPlayer(data: Self.tenSeconds)
        player.numberOfLoops = -1
        player.play()
        self.player = player
    }

    func stop() { player?.stop() }

    /// A sound file with nothing in it.
    private static let tenSeconds: Data = {
        let rate = 8000
        let length = 10 * rate * 2
        var file = Data()
        func add(_ text: String) { file.append(contentsOf: text.utf8) }
        func add<T: FixedWidthInteger>(_ number: T) { withUnsafeBytes(of: number.littleEndian) { file.append(contentsOf: $0) } }
        add("RIFF")
        add(UInt32(36 + length))
        add("WAVEfmt ")
        add(UInt32(16))
        add(UInt16(1))
        add(UInt16(1))
        add(UInt32(rate))
        add(UInt32(rate * 2))
        add(UInt16(2))
        add(UInt16(16))
        add("data")
        add(UInt32(length))
        file.append(Data(count: length))
        return file
    }()
}
