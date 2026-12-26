import Foundation
import Observation

/// The speech models, downloaded once into the app's own folder and left out of backups.
@MainActor @Observable
final class SpeechModels: NSObject {
    struct File: Hashable {
        var folder: String
        var name: String
        var url: URL
        var bytes: Int64
    }

    static let english = "english"
    static let sinhala = "sinhala"

    nonisolated static let files: [File] = {
        let parakeet = "https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/"
        let shanaka = "https://huggingface.co/shanaka95/sinhala-stt/resolve/main/"
        func file(_ folder: String, _ name: String, _ from: String, _ bytes: Int64) -> File {
            File(folder: folder, name: name, url: URL(string: from)!, bytes: bytes)
        }
        return [
            file(english, "tokens.txt", parakeet + "tokens.txt", 9_384),
            file(english, "joiner.int8.onnx", parakeet + "joiner.int8.onnx", 1_739_080),
            file(english, "decoder.int8.onnx", parakeet + "decoder.int8.onnx", 7_257_753),
            file(english, "encoder.int8.onnx", parakeet + "encoder.int8.onnx", 652_000_000),
            file(sinhala, "chars.json", shanaka + "latest/chars.json", 758),
            file(sinhala, "lm_words.txt", shanaka + "lm_words.txt", 11_451_804),
            file(sinhala, "lm.bin", shanaka + "lm.bin", 230_964_225),
            file(sinhala, "model.int8.onnx", shanaka + "latest/model.int8.onnx", 357_944_793),
        ]
    }()

    nonisolated static let folder = URL.applicationSupportDirectory.appending(path: "Models")

    private(set) var received: Int64 = 0
    private(set) var isDownloading = false
    private(set) var problem: String?
    private var finishedBytes: Int64 = 0

    nonisolated static func place(_ file: File) -> URL { folder.appending(path: file.folder).appending(path: file.name) }
    nonisolated static var missing: [File] { files.filter { !FileManager.default.fileExists(atPath: place($0).path) } }

    var isReady: Bool { !isDownloading && Self.missing.isEmpty }
    static var totalBytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    var progress: Double { min(1, Double(received) / Double(Self.totalBytes)) }

    func download() async {
        guard !isDownloading else { return }
        isDownloading = true
        problem = nil
        defer { isDownloading = false }
        finishedBytes = Self.files.filter { !Self.missing.contains($0) }.reduce(0) { $0 + $1.bytes }
        received = finishedBytes
        do {
            for file in Self.missing { try await download(file) }
        } catch {
            problem = "The download stopped: \(error.localizedDescription) What's already here is kept."
        }
    }

    private func download(_ file: File) async throws {
        let place = Self.place(file)
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        let watcher = Watcher { bytes in Task { @MainActor in self.received = self.finishedBytes + bytes } }
        let (temporary, response) = try await URLSession.shared.download(from: file.url, delegate: watcher)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SpeechProblem("\(file.name) isn't available.") }
        try? FileManager.default.removeItem(at: place)
        try FileManager.default.moveItem(at: temporary, to: place)
        var folder = Self.folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        finishedBytes += file.bytes
        received = finishedBytes
    }

    private final class Watcher: NSObject, URLSessionDownloadDelegate {
        private let received: @Sendable (Int64) -> Void
        init(_ received: @escaping @Sendable (Int64) -> Void) { self.received = received }

        func urlSession(_: URLSession, downloadTask _: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite _: Int64) {
            received(totalBytesWritten)
        }

        func urlSession(_: URLSession, downloadTask _: URLSessionDownloadTask, didFinishDownloadingTo _: URL) {}
    }
}
