import Foundation

/// A word that was heard, and when.
struct Word: Equatable {
    var text: String
    var start: Double
    var end: Double
    /// When each piece of the word was written down.
    var pieces: [Double] = []
    /// How sure the recogniser was of each piece, as a natural logarithm.
    var odds: [Double] = []

    var hasSinhala: Bool { text.unicodeScalars.contains { (0x0D80...0x0DFF).contains($0.value) } }
}

/// Turns up to about 25 seconds of sound into words.
protocol Recogniser: Sendable {
    func words(in samples: [Float]) async throws -> [Word]
}

/// One dictation, from the first sound to the last. Nothing in here ever decides that the person has finished.
/// While they are quiet, what is already complete is written down. The same rules as src/engine/dictation.js.
actor Dictation {
    /// How sure the English model must be, on average, for its words to count as English.
    static let sureOfEnglish = -0.18

    private static let worthSettling = 4.0
    private static let newSpeechNeeded = 2.5
    private static let tooLong = 25.0
    private static let quietNow = 0.5
    private static let tooShortToJudge = 1.0

    private struct Part {
        var sure: Bool
        var speech: [Span]
        var words: [Word]
    }

    private let english: Recogniser
    private let sinhala: Recogniser?
    private(set) var samples: [Float] = []
    private var settledTo = 0
    private var words: [Word] = []
    private var tried = 0.0
    private var settling: Task<Void, Error>?

    init(english: Recogniser, sinhala: Recogniser?) {
        self.english = english
        self.sinhala = sinhala
    }

    func add(_ chunk: [Float]) {
        samples.append(contentsOf: chunk)
        guard settling == nil else { return }
        settling = Task {
            defer { settling = nil }
            try await settle()
        }
    }

    /// Every word that was heard, with the time it was said.
    func finish() async throws -> [Word] {
        try await settling?.value
        let rest = samples[settledTo...]
        for piece in Listening.splitAtSilences(Listening.findSpeech(rest)) {
            for part in try await listen(rest, piece) { words += try await understand(rest, part) }
        }
        return words
    }

    private func seconds(_ count: Int) -> Double { Double(count) / Double(sampleRate) }

    private func isSure(_ words: [Word]) -> Bool {
        let odds = words.flatMap(\.odds)
        return !odds.isEmpty && odds.reduce(0, +) / Double(odds.count) > Self.sureOfEnglish
    }

    /// What the English model heard, cut into the parts it was sure of and the parts it wasn't.
    private func listen(_ rest: ArraySlice<Float>, _ speech: [Span]) async throws -> [Part] {
        let offset = seconds(rest.startIndex)
        let short = Listening.shortenSilences(rest, speech)
        let heard = try await english.words(in: short.samples).map { word in
            Word(text: word.text, start: offset + short.timeOf(word.start), end: offset + short.timeOf(word.end),
                 pieces: word.pieces.map { offset + short.timeOf($0) }, odds: word.odds)
        }
        guard sinhala != nil else { return [Part(sure: true, speech: speech, words: heard)] }

        var parts: [Part] = []
        var used = 0
        for (i, span) in speech.enumerated() {
            let until = i == speech.count - 1 ? Double.infinity : offset + (span.end + speech[i + 1].start) / 2
            let said = Array(heard[used...].prefix { $0.start < until })
            used += said.count
            let isShort = span.end - span.start < Self.tooShortToJudge
            let sure = isShort ? parts.last?.sure ?? isSure(said) : isSure(said)
            if let last = parts.last, last.sure == sure {
                parts[parts.count - 1].speech.append(span)
                parts[parts.count - 1].words += said
            } else {
                parts.append(Part(sure: sure, speech: [span], words: said))
            }
        }
        return parts
    }

    /// The English words of a part, or the Sinhala ones if that is what it was.
    private func understand(_ rest: ArraySlice<Float>, _ part: Part) async throws -> [Word] {
        guard !part.sure, let sinhala else { return part.words }
        let offset = seconds(rest.startIndex)
        let short = Listening.shortenSilences(rest, part.speech)
        let heard = try await sinhala.words(in: short.samples)
        guard heard.contains(where: \.hasSinhala) else { return part.words }
        return heard.map { word in
            let start = offset + short.timeOf(word.start)
            return Word(text: word.text, start: start, end: offset + short.timeOf(word.end), pieces: [start])
        }
    }

    private func settle() async throws {
        let rest = samples[settledTo...]
        let length = seconds(rest.count)
        guard length >= Self.worthSettling else { return }
        let speech = Listening.findSpeech(rest)
        let spoken = speech.reduce(0) { $0 + $1.end - $1.start }
        guard let last = speech.last, spoken - tried >= Self.newSpeechNeeded else { return }
        let quiet = length - last.end > Self.quietNow
        guard quiet || length >= Self.tooLong else { return }

        tried = spoken
        let parts = try await listen(rest, speech)
        if parts.allSatisfy(\.sure) { return settleSentences(parts.flatMap(\.words)) }

        // Sinhala comes without full stops to cut at, so it is cut where the person was quiet.
        var done = quiet ? parts : parts.dropLast()
        if done.isEmpty {
            let first = Listening.splitAtSilences(speech, longest: Self.tooLong / 2)[0]
            let end = seconds(rest.startIndex) + first[first.count - 1].end
            done = [Part(sure: false, speech: first, words: parts[0].words.filter { $0.start < end })]
        }
        var written: [Word] = []
        for part in done { written += try await understand(rest, part) }
        words += written
        let end = quiet ? rest.count : Int((done[done.count - 1].speech.last!.end * Double(sampleRate)).rounded())
        settledTo = rest.startIndex + min(end, rest.count)
        tried = 0
    }

    private func settleSentences(_ heard: [Word]) {
        // The recogniser ends whatever it is given with a full stop, so the last word proves nothing.
        guard let last = heard.dropLast().lastIndex(where: { $0.text.last.map { ".?!".contains($0) } ?? false }) else { return }
        words += heard[...last]
        settledTo = min(samples.count, Int(((heard[last].end + heard[last + 1].start) / 2 * Double(sampleRate)).rounded()))
        tried = 0
    }
}
