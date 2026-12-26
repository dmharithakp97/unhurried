import Foundation
import SherpaOnnx
import SherpaOnnxC

struct SpeechProblem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// The slow cores of an iPhone only hold the fast ones up.
private let fastCores: Int = {
    var count: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0, count > 0 else { return 2 }
    return Int(count)
}()

/// English, with NVIDIA's Parakeet through sherpa-onnx: the same model as the Windows app's "Careful".
final class EnglishRecogniser: Recogniser, @unchecked Sendable {
    private struct Result: Decodable {
        var tokens: [String]
        var timestamps: [Double]
        var ys_log_probs: [Double]?
    }

    private static let pieceSeconds = 0.08
    private let recogniser: OpaquePointer
    private let queue = DispatchQueue(label: "unhurried.english", qos: .userInitiated)

    init(folder: URL) throws {
        func file(_ name: String) -> String { folder.appending(path: name).path }
        let model = sherpaOnnxOfflineModelConfig(
            tokens: file("tokens.txt"),
            transducer: sherpaOnnxOfflineTransducerModelConfig(encoder: file("encoder.int8.onnx"), decoder: file("decoder.int8.onnx"), joiner: file("joiner.int8.onnx")),
            numThreads: fastCores,
            modelType: "nemo_transducer"
        )
        var config = sherpaOnnxOfflineRecognizerConfig(featConfig: sherpaOnnxFeatureConfig(sampleRate: sampleRate, featureDim: 80), modelConfig: model)
        guard let recogniser = SherpaOnnxCreateOfflineRecognizer(&config) else { throw SpeechProblem("The English model didn't open.") }
        self.recogniser = recogniser
    }

    deinit { SherpaOnnxDestroyOfflineRecognizer(recogniser) }

    func words(in samples: [Float]) async throws -> [Word] {
        try await withCheckedThrowingContinuation { answer in
            queue.async { answer.resume(with: Swift.Result { try self.recognise(samples) }) }
        }
    }

    private func recognise(_ samples: [Float]) throws -> [Word] {
        guard let stream = SherpaOnnxCreateOfflineStream(recogniser) else { throw SpeechProblem("The English model didn't start.") }
        defer { SherpaOnnxDestroyOfflineStream(stream) }
        SherpaOnnxAcceptWaveformOffline(stream, Int32(sampleRate), samples, Int32(samples.count))
        SherpaOnnxDecodeOfflineStream(recogniser, stream)
        guard let json = SherpaOnnxGetOfflineStreamResultAsJson(stream) else { return [] }
        defer { SherpaOnnxDestroyOfflineStreamResultJson(json) }
        let result = try JSONDecoder().decode(Result.self, from: Data(String(cString: json).utf8))
        return Self.words(result.tokens, result.timestamps, result.ys_log_probs ?? [])
    }

    /// Pieces of words become words; a piece that starts with a space starts a word.
    static func words(_ tokens: [String], _ timestamps: [Double], _ odds: [Double]) -> [Word] {
        var words: [Word] = []
        for (i, token) in tokens.enumerated() {
            let at = i < timestamps.count ? timestamps[i] : words.last?.end ?? 0
            if token.hasPrefix(" ") || words.isEmpty { words.append(Word(text: "", start: at, end: at)) }
            let last = words.count - 1
            words[last].text += token.trimmingCharacters(in: .whitespaces)
            words[last].end = at + pieceSeconds
            words[last].pieces.append(at)
            words[last].odds.append(i < odds.count ? odds[i] : 0)
        }
        return words.filter { !$0.text.isEmpty }
    }
}

/// Sinhala, and Sinhala mixed with English, with shanaka95's sinhala-stt (CC BY-NC 4.0).
final class SinhalaRecogniser: Recogniser, @unchecked Sendable {
    private static let frameSeconds = 0.02
    private let session: UnsafeMutableRawPointer
    private let reader: LetterReader
    private let queue = DispatchQueue(label: "unhurried.sinhala", qos: .userInitiated)

    init(folder: URL) throws {
        var letters = try JSONDecoder().decode([String].self, from: Data(contentsOf: folder.appending(path: "chars.json")))
        letters[0] = ""
        letters[1] = "\u{2047}"
        let likely = try LikelyWords(folder.appending(path: "lm.bin"))
        let inOrder = folder.appending(path: "words-in-order.txt")
        if !FileManager.default.fileExists(atPath: inOrder.path) {
            try KnownWords.inOrder(Data(contentsOf: folder.appending(path: "lm_words.txt"))).write(to: inOrder, options: .atomic)
        }
        let known = KnownWords(inOrder: try Data(contentsOf: inOrder, options: .alwaysMapped))
        reader = LetterReader(letters: letters, start: likely.start, after: likely.after,
                              isKnown: { known.has($0) && likely.find($0) > 0 }, begins: known.begins)
        var opened: UnsafeMutableRawPointer?
        if let problem = ort_open(folder.appending(path: "model.int8.onnx").path, Int32(fastCores), &opened) {
            defer { free(problem) }
            throw SpeechProblem("The Sinhala model didn't open: \(String(cString: problem))")
        }
        session = opened!
    }

    deinit { ort_close(session) }

    func words(in samples: [Float]) async throws -> [Word] {
        try await withCheckedThrowingContinuation { answer in
            queue.async { answer.resume(with: Swift.Result { try self.recognise(samples) }) }
        }
    }

    private func recognise(_ samples: [Float]) throws -> [Word] {
        guard samples.count >= 1600 else { return [] }
        let count = Float(samples.count)
        let mean = samples.reduce(0, +) / count
        let spread = (samples.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / count + 1e-7).squareRoot()
        var scores: UnsafeMutablePointer<Float>?
        var frames: Int64 = 0
        var width: Int64 = 0
        if let problem = ort_run(session, samples.map { ($0 - mean) / spread }, Int64(samples.count), &scores, &frames, &width) {
            defer { free(problem) }
            throw SpeechProblem("The Sinhala model stopped: \(String(cString: problem))")
        }
        defer { free(scores) }
        let all = UnsafeBufferPointer(start: scores, count: Int(frames * width))
        let moments = (0..<Int(frames)).map { frame -> [Float] in
            let row = all[frame * Int(width)..<(frame + 1) * Int(width)]
            let top = row.max() ?? 0
            let total = log(row.reduce(Float(0)) { $0 + exp($1 - top) })
            return row.map { $0 - top - total }
        }
        return reader.read(moments).compactMap { text, from, to in
            let spelled = SinhalaSpelling.joinLetters(SinhalaSpelling.inOneAlphabet(text.replacingOccurrences(of: "\u{2047}", with: "")))
            return spelled.isEmpty ? nil : Word(text: spelled, start: Double(from) * Self.frameSeconds, end: Double(to) * Self.frameSeconds)
        }
    }
}
