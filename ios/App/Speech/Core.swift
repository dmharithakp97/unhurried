import Foundation
import JavaScriptCore

/// One stretch of what was said, as src/speech/marks.js marks it.
struct Said: Codable, Hashable {
    var text: String?
    /// "sound", "word", "phrase" or "filler" when it was said again on the way to the next word.
    var again: String?
    var held: Double?
    var pause: Double?
}

struct SpeechSummary: Codable {
    struct Count: Codable, Hashable {
        var name: String
        var times: Int
    }

    var dictations = 0
    var words = 0
    var repeats = 0
    var sounds: [Count] = []
    var repeatedWords: [Count] = []
    var held = 0
    var heldWords: [Count] = []
    var pauses = 0
    var longestPause = 0.0
    var fillers: [Count] = []
}

/// The clean-up and the marks, run from the same JavaScript as the Windows app (src/phone.js).
final class Core: @unchecked Sendable {
    private let context = JSContext()!
    private let queue = DispatchQueue(label: "unhurried.core", qos: .userInitiated)

    init(script: URL) throws {
        var problem: String?
        context.exceptionHandler = { _, value in problem = value?.toString() }
        context.evaluateScript(try String(contentsOf: script, encoding: .utf8))
        if let problem { throw SpeechProblem("The clean-up didn't load: \(problem)") }
    }

    private func call(_ name: String, _ arguments: [Any]) throws -> JSValue {
        var problem: String?
        context.exceptionHandler = { _, value in problem = value?.toString() }
        let result = context.objectForKeyedSubscript("Unhurried")?.objectForKeyedSubscript(name)?.call(withArguments: arguments)
        if let problem { throw SpeechProblem("The clean-up stopped: \(problem)") }
        guard let result else { throw SpeechProblem("The clean-up has no \(name).") }
        return result
    }

    private func plain(_ words: [Word]) -> [[String: Any]] {
        words.map { ["text": $0.text, "start": $0.start, "end": $0.end, "pieces": $0.pieces] }
    }

    private func decoded<T: Decodable>(_ value: JSValue, as type: T.Type) throws -> T {
        guard let object = value.toObject() else { throw SpeechProblem("The clean-up gave nothing back.") }
        return try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
    }

    private func run<T: Sendable>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { answer in queue.async { answer.resume(with: Swift.Result { try work() }) } }
    }

    func clean(_ words: [Word], takeOutRepeats: Bool, takeOutFillers: Bool) async throws -> String {
        try await run { [self] in
            try call("clean", [plain(words), ["takeOutRepeats": takeOutRepeats, "takeOutFillers": takeOutFillers]]).toString() ?? ""
        }
    }

    func notice(_ words: [Word], in samples: [Float]) async throws -> [Said] {
        try await run { [self] in
            var samples = samples
            let bytes = samples.count * MemoryLayout<Float>.stride
            let sound = JSObjectMakeTypedArray(context.jsGlobalContextRef, kJSTypedArrayTypeFloat32Array, samples.count, nil)!
            memcpy(JSObjectGetTypedArrayBytesPtr(context.jsGlobalContextRef, sound, nil), &samples, bytes)
            return try decoded(call("notice", [plain(words), JSValue(jsValueRef: sound, in: context)!]), as: [Said].self)
        }
    }

    func summarise(_ dictations: [[Said]]) async throws -> SpeechSummary {
        try await run { [self] in
            let entries = try JSONSerialization.jsonObject(with: JSONEncoder().encode(dictations.map { ["said": $0] }))
            return try decoded(call("summarise", [entries]), as: SpeechSummary.self)
        }
    }
}
