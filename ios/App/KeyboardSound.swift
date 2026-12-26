import Foundation

/// What the keyboard records, read while it is still growing.
final class KeyboardSound {
    private static let forgottenAfter = 600.0
    private let file: FileHandle

    init?() {
        guard let url = Channel.shared.sound, let file = try? FileHandle(forReadingFrom: url) else { return nil }
        self.file = file
    }

    /// The sound since the last time, from -1 to 1.
    func next() -> [Float] {
        guard let data = try? file.readToEnd() else { return [] }
        var numbers = [Int16](repeating: 0, count: data.count / 2)
        _ = numbers.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        return numbers.map { Float($0) / 32768 }
    }

    /// Whether something was recorded while the app wasn't there to listen. If it is too old to matter, it is deleted.
    static var isWaiting: Bool {
        guard let url = Channel.shared.sound,
              let about = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
              let changed = about.contentModificationDate, let size = about.fileSize else { return false }
        if changed.timeIntervalSinceNow < -forgottenAfter { Channel.shared.removeSound() }
        return changed.timeIntervalSinceNow >= -forgottenAfter && size > sampleRate
    }
}
