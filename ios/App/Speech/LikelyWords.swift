import Foundation

/// How likely one Sinhala word is after the last three. Reads KenLM's file ("quantised array trie", version 5) where it
/// lies on disk. The same steps as src/engine/words-likely.js.
final class LikelyWords: @unchecked Sendable {
    struct State {
        var words: [Int]
        var penalties: [Float]
    }

    private struct Middle {
        var chances: [Float]
        var penalties: [Float]
        var nextBits: Int
        var steps: Int
        var stepsAt: Int
        var at: Int
        var size: Int
    }

    enum Problem: Error { case notAsExpected }

    private static let header = 88
    private let file: Data
    private let wordCount: Int
    private let wordsAt: Int
    private let single: Int
    private let wordBits: Int
    private let chanceBits: Int
    private let penaltyBits: Int
    private var middles: [Middle] = []
    private let lastChances: [Float]
    private let lastAt: Int
    private let lastSize: Int
    private(set) var start = State(words: [], penalties: [])

    init(_ url: URL) throws {
        let file = try Data(contentsOf: url, options: .alwaysMapped)
        func whole<T: FixedWidthInteger>(_ at: Int, _: T.Type) -> T { file.withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: T.self)) } }
        func bitsFor(_ largest: Int) -> Int { largest == 0 ? 0 : Int.bitWidth - largest.leadingZeroBitCount }

        guard file.count > 200, String(decoding: file[0..<50], as: UTF8.self).contains("format version 5"),
              whole(Self.header + 8, UInt32.self) == 5 else { throw Problem.notAsExpected }
        let order = Int(file[Self.header])
        let counts = (0..<order).map { Int(whole(Self.header + 20 + 8 * $0, UInt64.self)) }
        let vocabulary = (Self.header + 20 + 8 * order + 7) / 8 * 8
        wordsAt = vocabulary + 8
        wordCount = Int(whole(vocabulary, UInt64.self))

        var at = vocabulary + 8 + 8 * counts[0]
        let chanceBits = Int(file[at + 1])
        let penaltyBits = Int(file[at + 2])
        func table(_ bits: Int) -> [Float] {
            defer { at += 4 << bits }
            return (0..<1 << bits).map { Float(bitPattern: whole(at + 4 * $0, UInt32.self)) }
        }
        at += 8
        let tables = (0..<order - 2).map { _ in (table(chanceBits), table(penaltyBits)) }
        lastChances = table(chanceBits)
        single = at
        at += 16 * (counts[0] + 2)

        let wordBits = bitsFor(counts[0])
        let mostCut = Int(file[at + 1])
        for (i, values) in tables.enumerated() {
            let entries = counts[i + 1]
            let following = counts[i + 2]
            let needed = bitsFor(following)
            func cost(_ cut: Int) -> Int { (following >> (needed - cut)) * 64 - (entries + 1) * cut }
            let cut = (0...min(needed, mostCut)).reduce(0) { cost($1) < cost($0) ? $1 : $0 }
            let nextBits = needed - cut
            let steps = (following >> nextBits) + 1
            let middle = Middle(chances: values.0, penalties: values.1, nextBits: nextBits, steps: steps, stepsAt: (at + 7) / 8 * 8 + 8,
                                at: at + 8 * (1 + steps) + 7, size: wordBits + chanceBits + penaltyBits + nextBits)
            middles.append(middle)
            at = middle.at + ((1 + entries) * middle.size + 7) / 8 + 8
        }
        lastAt = at
        lastSize = wordBits + chanceBits
        at += ((1 + counts[order - 1]) * lastSize + 7) / 8 + 8
        guard file.count > at + 5, String(decoding: file[at..<at + 5], as: UTF8.self) == "<unk>" else { throw Problem.notAsExpected }

        self.file = file
        self.wordBits = wordBits
        self.chanceBits = chanceBits
        self.penaltyBits = penaltyBits
        let first = find("<s>")
        start = State(words: [first], penalties: [float(single + 16 * first + 4)])
    }

    private func whole<T: FixedWidthInteger>(_ at: Int, _: T.Type) -> T {
        file.withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: T.self)) }
    }

    private func float(_ at: Int) -> Float { Float(bitPattern: whole(at, UInt32.self)) }

    /// MurmurHash64A of a word, which is what the file sorts words by.
    static func hash(_ word: String) -> UInt64 {
        let bytes = Array(word.utf8)
        let prime: UInt64 = 0xc6a4_a793_5bd1_e995
        var h = UInt64(bytes.count) &* prime
        let whole = bytes.count / 8 * 8
        for i in stride(from: 0, to: whole, by: 8) {
            var k = (0..<8).reduce(UInt64(0)) { $0 | UInt64(bytes[i + $1]) << UInt64(8 * $1) } &* prime
            k ^= k >> 47
            h = (h ^ (k &* prime)) &* prime
        }
        if whole < bytes.count {
            for i in whole..<bytes.count { h ^= UInt64(bytes[i]) << UInt64(8 * (i - whole)) }
            h = h &* prime
        }
        h = (h ^ (h >> 47)) &* prime
        return h ^ (h >> 47)
    }

    /// A word's number, or 0 if the file doesn't have it.
    func find(_ word: String) -> Int {
        let wanted = Self.hash(word)
        var low = 0
        var high = wordCount
        while low < high {
            let middle = (low + high) / 2
            let here = whole(wordsAt + 8 * middle, UInt64.self)
            if here == wanted { return middle + 1 }
            if here < wanted { low = middle + 1 } else { high = middle }
        }
        return 0
    }

    private func bits(_ at: Int, _ bit: Int, _ length: Int) -> Int {
        Int((whole(at + bit / 8, UInt64.self) >> UInt64(bit % 8)) & ((1 << UInt64(length)) - 1))
    }

    private func find(_ word: Int, at: Int, size: Int, in range: Range<Int>) -> Int? {
        var low = range.lowerBound
        var high = range.upperBound
        while low < high {
            let middle = (low + high) / 2
            let here = bits(at, middle * size, wordBits)
            if here == word { return middle }
            if here < word { low = middle + 1 } else { high = middle }
        }
        return nil
    }

    /// Where the longer phrases that end in this one are listed.
    private func longer(_ middle: Middle, _ index: Int) -> Range<Int> {
        func next(_ i: Int) -> Int {
            var low = 0
            var high = middle.steps
            while low < high {
                let half = (low + high) / 2
                if Int(whole(middle.stepsAt + 8 * half, UInt64.self)) <= i { low = half + 1 } else { high = half }
            }
            return (low - 1) << middle.nextBits | bits(middle.at, i * middle.size + middle.size - middle.nextBits, middle.nextBits)
        }
        let from = next(index)
        return from..<max(from, next(index + 1))
    }

    /// The chance (as a power of ten) of a word after what came before, and what to remember for the word after it.
    func after(_ before: State, _ word: String) -> (chance: Float, state: State) {
        let number = find(word)
        let at = single + 16 * number
        var chance = float(at)
        var length = 1
        var penalties = [float(at + 4)]
        func isLast(_ penalty: Float) -> Bool { penalty == 0 && penalty.sign == .minus }
        var remember = isLast(penalties[0]) ? 0 : 1
        let from = Int(whole(at + 8, UInt64.self))
        var list = from..<max(from, Int(whole(at + 24, UInt64.self)))

        for (i, previous) in before.words.enumerated() where !list.isEmpty {
            guard i < middles.count else {
                if let index = find(previous, at: lastAt, size: lastSize, in: list) {
                    chance = lastChances[bits(lastAt, index * lastSize + wordBits, chanceBits)]
                    length = i + 2
                }
                break
            }
            let middle = middles[i]
            guard let index = find(previous, at: middle.at, size: middle.size, in: list) else { break }
            length = i + 2
            let bit = index * middle.size + wordBits
            chance = middle.chances[bits(middle.at, bit + penaltyBits, chanceBits)]
            let penalty = middle.penalties[bits(middle.at, bit, penaltyBits)]
            penalties.append(penalty)
            if !isLast(penalty) { remember = length }
            list = longer(middle, index)
        }
        for penalty in before.penalties.dropFirst(length - 1) { chance += penalty }
        return (chance, State(words: Array(([number] + before.words).prefix(remember)), penalties: Array(penalties.prefix(remember))))
    }
}
