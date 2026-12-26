import Foundation
import Testing
@testable import SpeechCore

// The same cases as the Windows app's tests, so both apps treat speech alike.

private func sound(_ parts: (seconds: Double, level: Float)...) -> [Float] {
    var samples: [Float] = []
    for part in parts {
        for i in 0..<Int(part.seconds * Double(sampleRate)) {
            let voice: Float = sin(Float(i) * 0.06) * part.level
            let room: Float = sin(Float(i) * 12.9898) * 0.0005
            samples.append(voice + room)
        }
    }
    return samples
}

private func isNear(_ a: Double, _ b: Double, by: Double = 0.05) -> Bool { abs(a - b) <= by }

@Suite struct ListeningTests {
    @Test func findsTheVoiceOnBothSidesOfABlock() {
        let samples = sound((0.5, 0), (1, 0.2), (3, 0), (1, 0.2), (0.5, 0))
        let speech = Listening.findSpeech(samples[...])
        #expect(speech.count == 2)
        #expect(isNear(speech[1].start - speech[0].end, 2.6))
    }

    @Test func oneWordThenAMinuteOfSilence() {
        let samples = sound((1, 0.2), (60, 0), (1, 0.2))
        #expect(Listening.findSpeech(samples[...]).count == 2)
    }

    @Test func aShortPauseAfterLongSpeechFromAMicrophoneThatStartsWithNothing() {
        var samples = sound((0.4, 0), (12, 0.2), (0.6, 0))
        for i in 0..<4800 { samples[i] = 0 }
        let speech = Listening.findSpeech(samples[...])
        #expect(speech.count == 1)
        #expect(isNear(speech[0].end, 12.6))
    }

    @Test func silenceStaysSilence() {
        #expect(Listening.findSpeech([Float](repeating: 0, count: sampleRate)[...]).isEmpty)
        #expect(Listening.findSpeech([Float]()[...]).isEmpty)
    }

    @Test func aTenSecondBlockIsShortened() {
        let samples = sound((1, 0.2), (10, 0), (1, 0.2))
        let short = Listening.shortenSilences(samples[...], Listening.findSpeech(samples[...]))
        #expect(isNear(Double(short.samples.count) / Double(sampleRate), 3, by: 0.1))
        #expect(isNear(short.timeOf(0.5), 0.5))
        #expect(isNear(short.timeOf(2.5), 11.5, by: 0.1))
    }

    @Test func longDictationIsCutAtItsWidestPause() {
        let spans = [(0.0, 9.0), (10, 14), (18, 24), (24.5, 33)].map { Span(start: $0.0, end: $0.1) }
        #expect(Listening.splitAtSilences(spans).map(\.count) == [2, 2])
        #expect(Listening.splitAtSilences(Array(spans.prefix(3))).count == 1)
    }
}

/// Hears one word per burst of voice, and ends a sentence at every fourth and at the end of whatever it is given.
private actor Pretend: Recogniser {
    private(set) var calls: [Double] = []
    private let sureAt: @Sendable (Int, Double) -> Bool

    init(sureAt: @escaping @Sendable (Int, Double) -> Bool = { _, _ in true }) { self.sureAt = sureAt }

    func words(in samples: [Float]) async throws -> [Word] {
        calls.append(Double(samples.count) / Double(sampleRate))
        var words: [Word] = []
        var quiet = 1.0
        for at in stride(from: 0, to: samples.count - 159, by: 160) {
            guard samples[at..<at + 160].contains(where: { abs($0) > 0.1 }) else { quiet += 0.01; continue }
            let start = Double(at) / Double(sampleRate)
            if quiet > 0.15 {
                words.append(Word(text: (words.count + 1) % 4 == 0 ? "end." : "word", start: start, end: start + 0.7, pieces: [start],
                                  odds: [sureAt(calls.count, start) ? -0.05 : -0.8]))
            }
            quiet = 0
        }
        if !words.isEmpty { words[words.count - 1].text = "end." }
        return words
    }
}

private actor PretendSinhala: Recogniser {
    private(set) var calls: [Double] = []
    private let text: String
    init(_ text: String) { self.text = text }
    func words(in samples: [Float]) async throws -> [Word] {
        calls.append(Double(samples.count) / Double(sampleRate))
        return text.split(separator: " ").enumerated().map { Word(text: String($1), start: Double($0), end: Double($0) + 0.7) }
    }
}

@Suite struct DictationTests {
    private let speak: @Sendable (Int) -> [Float] = { words in (0..<words).flatMap { _ in sound((0.7, 0.2), (0.3, 0)) } }

    private func dictate(_ dictation: Dictation, _ samples: [Float]) async throws -> [Word] {
        for at in stride(from: 0, to: samples.count, by: 1600) {
            await dictation.add(Array(samples[at..<min(samples.count, at + 1600)]))
            await Task.yield()
        }
        return try await dictation.finish()
    }

    @Test func aLongSilenceEndsNothingAndLosesNothing() async throws {
        let words = try await dictate(Dictation(english: Pretend(), sinhala: nil), speak(2) + sound((30, 0)) + speak(2))
        #expect(words.count == 4)
        #expect(isNear(words[2].start, 32, by: 0.1))
    }

    @Test func minutesOfSpeechComeThroughWhole() async throws {
        let samples = (0..<12).flatMap { _ in speak(9) + sound((2, 0)) }
        let words = try await dictate(Dictation(english: Pretend(), sinhala: nil), samples)
        #expect(words.count == 108)
        #expect(zip(words, words.dropFirst()).allSatisfy { $0.start < $1.start })
    }

    @Test func nothingSaidGivesNoWords() async throws {
        #expect(try await dictate(Dictation(english: Pretend(), sinhala: nil), sound((2, 0))).isEmpty)
    }

    @Test func sinhalaIsAskedWhenEnglishIsUnsure() async throws {
        let words = try await dictate(Dictation(english: Pretend { _, _ in false }, sinhala: PretendSinhala("මම meeting එකට යනවා")), speak(4))
        #expect(words.map(\.text) == ["මම", "meeting", "එකට", "යනවා"])
    }

    @Test func englishIsKeptIfItWasEnglishAfterAll() async throws {
        let words = try await dictate(Dictation(english: Pretend { _, _ in false }, sinhala: PretendSinhala("something else")), speak(3))
        #expect(words.map(\.text) == ["word", "word", "end."])
    }

    @Test func bothLanguagesInOneBreathGoToTheRightModel() async throws {
        let sinhala = PretendSinhala("මම එනවා")
        let samples = sound((0.7, 0.2), (0.1, 0), (0.7, 0.2), (1.5, 0)) + speak(3)
        let words = try await dictate(Dictation(english: Pretend { _, at in at > 2 }, sinhala: sinhala), samples)
        #expect(words.map(\.text) == ["මම", "එනවා", "word", "word", "end."])
        #expect(await sinhala.calls.count == 1)
    }
}

@Suite struct SinhalaTests {
    private let letters = ["", "\u{2047}", " ", "a", "b", "c", "t"]

    private func moments(_ heard: String...) -> [[Float]] {
        heard.map { sounds in
            let wanted = sounds.split(separator: "/", omittingEmptySubsequences: false).map { letters.firstIndex(of: String($0))! }
            return letters.indices.map { i in
                guard wanted.contains(i) else { return -20 }
                return log(wanted.count == 1 ? 1 : i == wanted[0] ? 0.55 : 0.45)
            }
        }
    }

    private func reader(_ chances: [String: Float]) -> LetterReader {
        let known = KnownWords(Array(chances.keys))
        return LetterReader(letters: letters, start: .init(words: [], penalties: []), after: { state, word in (chances[word] ?? -8, state) },
                            isKnown: known.has, begins: known.begins)
    }

    private func read(_ reader: LetterReader, _ moments: [[Float]]) -> String { reader.read(moments).map(\.text).joined(separator: " ") }

    @Test func aGapMakesADoubleLetter() {
        let words = reader(["baat": -1]).read(moments("b", "b", "a", "a", "", "a", "t"))
        #expect(words.count == 1 && words[0].text == "baat" && words[0].from == 0 && words[0].to == 7)
    }

    @Test func theLikelierWordWins() {
        let heard = moments("b/c", "a", "t", " ", "a", "t")
        #expect(read(reader(["bat": -4, "cat": -1, "at": -1]), heard) == "cat at")
        #expect(read(reader(["bat": -1, "cat": -4, "at": -1]), heard) == "bat at")
    }

    @Test func onlyWordsOfTheListAreKnown() {
        let known = KnownWords(["යනවා", "ගෙදර", "මම", "යන", "ගෙ", "ෆිල්ම්", "ගෙදර"])
        #expect(["මම", "ගෙදර", "ගෙ", "යන", "යනවා", "ෆිල්ම්"].allSatisfy(known.has))
        #expect(!["ම", "ගෙද", "යනවාය", "අ", "ෆ", "zzz", ""].contains(where: known.has))
        #expect(["ම", "ගෙ", "ගෙද", "යනව", "ෆිල්ම්", ""].allSatisfy(known.begins))
        #expect(!["මමම", "ගෙදරට", "අ", "ෆිල්ම්ස්", "zzz"].contains(where: known.begins))
    }

    @Test func aWordIsWrittenInOneAlphabet() {
        #expect(["ඩොක්tර", "meeting", "ගෙදර", "pලෑන්"].map(SinhalaSpelling.inOneAlphabet) == ["ඩොක්ට්ර", "meeting", "ගෙදර", "ප්ලෑන්"])
    }

    @Test func lettersThatBelongTogetherAreJoined() {
        #expect(SinhalaSpelling.joinLetters("ශ්රී").unicodeScalars.elementsEqual("ශ්\u{200D}රී".unicodeScalars))
        #expect(SinhalaSpelling.joinLetters("විද්යාව").unicodeScalars.elementsEqual("විද්\u{200D}යාව".unicodeScalars))
        #expect(SinhalaSpelling.joinLetters("කාර්යය").unicodeScalars.elementsEqual("කාර්යය".unicodeScalars))
    }

    @Test func wordsHaveTheNumbersKenLMGivesThem() {
        #expect(LikelyWords.hash("hello world") == 0xd3ba_2368_a832_afce)
    }

    /// Only where the real word model has been downloaded. The totals come from the Windows app reading the same file.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SINHALA_WORDS"] != nil))
    func theRealWordModelGivesTheSameChances() throws {
        let likely = try LikelyWords(URL(fileURLWithPath: ProcessInfo.processInfo.environment["SINHALA_WORDS"]!))
        func total(_ sentence: String) -> Float {
            var state = likely.start
            var sum: Float = 0
            for word in sentence.split(separator: " ").map(String.init) + ["</s>"] {
                let next = likely.after(state, word)
                sum += next.chance
                state = next.state
            }
            return sum
        }
        for (sentence, expected) in [("මම ගෙදර යනවා", -6.30), ("යනවා මම ගෙදර", -11.85), ("මම ගෙදර යනවා නම්", -9.69),
                                     ("ශ්රී ලංකා ප්රජාතාන්ත්රික සමාජවාදී ජනරජය", -6.88), ("zzz මම", -13.51)] {
            #expect(abs(Double(total(sentence)) - expected) < 0.011, "\(sentence): \(total(sentence))")
        }
    }
}
