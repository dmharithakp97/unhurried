import Foundation
import Observation

/// The speech models, downloaded once into the app's own folder and left out of backups. iOS itself does the downloading,
/// so it goes on while the phone is locked or another app is open.
@MainActor @Observable
final class SpeechModels {
    struct File: Hashable, Sendable {
        var path: String
        var url: URL
        var bytes: Int64

        var place: URL { SpeechModels.folder.appending(path: path) }
        var isHere: Bool { FileManager.default.fileExists(atPath: place.path) }
    }

    nonisolated static let english = "english"
    nonisolated static let sinhala = "sinhala"
    nonisolated static let folder = URL.applicationSupportDirectory.appending(path: "Models")

    /// Each from one exact version, because the files of another might not fit together.
    nonisolated static let files: [File] = {
        let parakeet = "https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/c71fb9dd741f3f98f5149db796c59affd29341f3/"
        let shanaka = "https://huggingface.co/shanaka95/sinhala-stt/resolve/4bd7a5a91c6b744397dc191530cce230ff00bd1b/"
        return [
            File(path: "english/tokens.txt", url: URL(string: parakeet + "tokens.txt")!, bytes: 9_384),
            File(path: "english/joiner.int8.onnx", url: URL(string: parakeet + "joiner.int8.onnx")!, bytes: 1_739_080),
            File(path: "english/decoder.int8.onnx", url: URL(string: parakeet + "decoder.int8.onnx")!, bytes: 7_257_753),
            File(path: "english/encoder.int8.onnx", url: URL(string: parakeet + "encoder.int8.onnx")!, bytes: 652_282_309),
            File(path: "sinhala/chars.json", url: URL(string: shanaka + "latest/chars.json")!, bytes: 758),
            File(path: "sinhala/lm_words.txt", url: URL(string: shanaka + "lm_words.txt")!, bytes: 11_451_804),
            File(path: "sinhala/lm.bin", url: URL(string: shanaka + "lm.bin")!, bytes: 230_964_225),
            File(path: "sinhala/model.int8.onnx", url: URL(string: shanaka + "latest/model.int8.onnx")!, bytes: 357_944_793),
        ]
    }()
    nonisolated static let totalBytes: Int64 = files.reduce(0) { $0 + $1.bytes }

    private(set) var isReady: Bool
    private(set) var isDownloading = false
    private(set) var problem: String?
    private var arrived: [String: Int64] = [:]
    /// What iOS needs to go on with a file where it stopped.
    private var halfway: [String: Data] = [:]
    private var session: URLSession?

    var received: Int64 { arrived.values.reduce(0, +) }
    var progress: Double { min(1, Double(received) / Double(Self.totalBytes)) }

    init() {
        isReady = Self.files.allSatisfy(\.isHere)
        guard !isReady else { return }
        countFiles()
        // A download that was going on when the app was closed carries on.
        Task {
            let isGoingOn = await openSession().allTasks.contains { $0.state == .running }
            if isGoingOn { isDownloading = true }
        }
    }

    func download() async {
        problem = nil
        isDownloading = true
        countFiles()
        let session = openSession()
        let coming = Set(await session.allTasks.filter { $0.state == .running }.compactMap(\.taskDescription))
        for file in Self.files where !file.isHere && !coming.contains(file.path) {
            let task = halfway[file.path].map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: file.url)
            task.taskDescription = file.path
            task.countOfBytesClientExpectsToReceive = file.bytes
            task.resume()
        }
        halfway = [:]
    }

    private func countFiles() { for file in Self.files where file.isHere { arrived[file.path] = file.bytes } }

    private func openSession() -> URLSession {
        if let session { return session }
        let configuration = URLSessionConfiguration.background(withIdentifier: "com.unhurried.models")
        configuration.sessionSendsLaunchEvents = false
        let watcher = DownloadWatcher(
            arrived: { path, bytes in Task { @MainActor [weak self] in self?.arrived[path] = bytes } },
            ended: { path, error in Task { @MainActor [weak self] in await self?.ended(path, error) } }
        )
        let new = URLSession(configuration: configuration, delegate: watcher, delegateQueue: nil)
        session = new
        return new
    }

    private func ended(_ path: String, _ error: Error?) async {
        if let error {
            halfway[path] = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            problem = "The download stopped. \(error.localizedDescription) What is already here is kept."
        } else if Self.files.contains(where: { $0.path == path && !$0.isHere }) {
            arrived[path] = nil
            problem = "One of the files didn't arrive in one piece. What is already here is kept."
        }
        if Self.files.allSatisfy(\.isHere) {
            isDownloading = false
            isReady = true
        } else if let session, await !session.allTasks.contains(where: { $0.state == .running }) {
            isDownloading = false
        }
    }
}

private final class DownloadWatcher: NSObject, URLSessionDownloadDelegate, Sendable {
    private let arrived: @Sendable (String, Int64) -> Void
    private let ended: @Sendable (String, Error?) -> Void

    init(arrived: @escaping @Sendable (String, Int64) -> Void, ended: @escaping @Sendable (String, Error?) -> Void) {
        self.arrived = arrived
        self.ended = ended
    }

    func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite _: Int64) {
        if let path = downloadTask.taskDescription { arrived(path, totalBytesWritten) }
    }

    /// iOS deletes the temporary file as soon as this returns, so it is moved here and now.
    func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo temporary: URL) {
        guard let file = SpeechModels.files.first(where: { $0.path == downloadTask.taskDescription }),
              let size = try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(size) == file.bytes else { return }
        let files = FileManager.default
        try? files.createDirectory(at: file.place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.removeItem(at: file.place)
        try? files.moveItem(at: temporary, to: file.place)
        var folder = SpeechModels.folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let path = task.taskDescription { ended(path, error) }
    }
}
