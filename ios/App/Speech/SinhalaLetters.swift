import Foundation

/// Which words the Sinhala list knows, and whether anything it knows begins with these letters. There are half a million, so
/// they are put in order once and then looked up where they lie on disk, which takes no memory and no time to open.
struct KnownWords {
    private static let lineEnd = UInt8(ascii: "\n")
    private let text: Data

    init(_ words: [String]) { self.init(inOrder: Self.inOrder(Data(words.joined(separator: "\n").utf8))) }

    init(inOrder text: Data) { self.text = text }

    /// The words in the order of their letters, each with a line end after it.
    static func inOrder(_ words: Data) -> Data {
        let sorted = [UInt8](words).split { $0 <= UInt8(ascii: " ") }.sorted { $0.lexicographicallyPrecedes($1) }
        var text = Data(capacity: words.count + 1)
        for word in sorted {
            text.append(contentsOf: word)
            text.append(lineEnd)
        }
        return text
    }

    /// Whether the first word from these letters on starts with them, and whether that is all of it.
    private func look(_ letters: String) -> (begins: Bool, isWhole: Bool) {
        let wanted = Array(letters.utf8)
        return text.withUnsafeBytes { all in
            func line(from start: Int) -> Slice<UnsafeRawBufferPointer> { all[start..<(all[start...].firstIndex(of: Self.lineEnd) ?? all.count)] }
            var low = 0
            var high = all.count
            while low < high {
                var middle = (low + high) / 2
                while middle > low, all[middle - 1] != Self.lineEnd { middle -= 1 }
                let word = line(from: middle)
                if word.lexicographicallyPrecedes(wanted) { low = word.endIndex + 1 } else { high = middle }
            }
            guard low < all.count else { return (false, false) }
            let word = line(from: low)
            return (word.starts(with: wanted), word.count == wanted.count)
        }
    }

    func has(_ word: String) -> Bool {
        let found = look(word)
        return found.begins && found.isWhole
    }

    func begins(_ piece: String) -> Bool { look(piece).begins }
}

/// Finds the likeliest words for a list of letter chances. The same steps as readLetters in src/engine/sinhala.js.
struct LetterReader {
    struct Reading {
        var text = ""
        var finished = ""
        var piece = ""
        var last: String?
        var times: [(Int, Int)] = []
        var from = -1
        var to = -1
        var sound: Float = 0
    }

    private static let kept = 48
    private static let unlikelyLetter: Float = -5
    private static let hopeless: Float = -10
    private static let languageWeight = 0.5 * Float(log(10.0))
    private static let wordBonus: Float = 0.5
    private static let unknownWord: Float = -10
    private static let longForAPiece = 6

    /// What a letter's number stands for: "" for nothing, " " between words.
    let letters: [String]
    let start: LikelyWords.State
    let after: (LikelyWords.State, String) -> (chance: Float, state: LikelyWords.State)
    let isKnown: (String) -> Bool
    let begins: (String) -> Bool

    func read(_ moments: [[Float]]) -> [(text: String, from: Int, to: Int)] {
        var sentences: [String: (score: Float, state: LikelyWords.State)] = ["": (0, start)]
        var pieces: [String: Float] = [:]

        func scoreWord(_ text: String, _ word: String, isLast: Bool) -> String {
            let sentence = text.isEmpty ? word : text + " " + word
            if sentences[sentence] == nil || isLast, let before = sentences[text] {
                let (chance, state) = after(before.state, word)
                let ending = isLast ? after(state, "</s>").chance : 0
                let whole = chance + (isKnown(word) ? 0 : Self.unknownWord) + ending
                sentences[sentence] = (before.score + whole * Self.languageWeight + Self.wordBonus, state)
            }
            return sentence
        }
        func scorePiece(_ piece: String) -> Float {
            guard !piece.isEmpty else { return 0 }
            if let score = pieces[piece] { return score }
            let length = max(piece.utf16.count, Self.longForAPiece)
            let score = begins(piece) ? 0 : Self.unknownWord * Float(length) / Float(Self.longForAPiece)
            pieces[piece] = score
            return score
        }
        /// Joins readings that say the same, scores them, and keeps the best.
        func best(_ readings: [Reading], isLast: Bool = false) -> [Reading] {
            var places: [String: Int] = [:]
            var same: [Reading] = []
            for reading in readings {
                let key = [reading.text, reading.finished, reading.piece, reading.last ?? "\u{0}"].joined(separator: "|")
                if let place = places[key] {
                    let (a, b) = (same[place].sound, reading.sound)
                    same[place].sound = max(a, b) + log1p(exp(-abs(a - b)))
                } else {
                    places[key] = same.count
                    same.append(reading)
                }
            }
            let scored = same.map { reading -> (Reading, Float) in
                var reading = reading
                if !reading.finished.isEmpty { reading.text = scoreWord(reading.text, reading.finished, isLast: isLast) }
                reading.finished = ""
                return (reading, reading.sound + (sentences[reading.text]?.score ?? 0) + scorePiece(reading.piece))
            }
            let top = scored.map(\.1).max() ?? 0
            return scored.filter { $0.1 >= top + Self.hopeless }.sorted { $0.1 > $1.1 }.prefix(Self.kept).map(\.0)
        }

        var readings = [Reading()]
        for (frame, chances) in moments.enumerated() {
            let likeliest = chances.indices.max { chances[$0] < chances[$1] } ?? 0
            var next: [Reading] = []
            for (i, chance) in chances.enumerated() where chance >= Self.unlikelyLetter || i == likeliest {
                let letter = letters[i]
                for var reading in readings {
                    reading.sound += chance
                    if letter.isEmpty {
                        reading.last = letter
                    } else if letter == reading.last {
                        reading.to = frame + 1
                    } else if letter == " " {
                        if !reading.piece.isEmpty { reading.times.append((reading.from, reading.to)) }
                        reading.finished = reading.piece
                        reading.piece = ""
                        reading.last = letter
                        reading.from = -1
                        reading.to = -1
                    } else {
                        reading.piece += letter
                        reading.last = letter
                        if reading.from < 0 { reading.from = frame }
                        reading.to = frame + 1
                    }
                    next.append(reading)
                }
            }
            readings = best(next)
        }
        let ended = readings.map { reading -> Reading in
            var reading = reading
            if !reading.piece.isEmpty { reading.times.append((reading.from, reading.to)) }
            reading.finished = reading.piece
            reading.piece = ""
            reading.last = nil
            return reading
        }
        guard let winner = best(ended, isLast: true).first else { return [] }
        return zip(winner.text.split(separator: " "), winner.times).map { (String($0), $1.0, $1.1) }
    }
}

enum SinhalaSpelling {
    private static let consonants = Dictionary(uniqueKeysWithValues: zip("bcdfghjklmnpqrstvwxyz".unicodeScalars, "බකඩෆගහජකලමනපකරසටවවසයස".unicodeScalars))
    private static let vowels: [Unicode.Scalar: (alone: String, joined: String)] = ["a": ("අ", ""), "e": ("එ", "ෙ"), "i": ("ඉ", "ි"), "o": ("ඔ", "ො"), "u": ("උ", "ු")]
    private static let killer: Unicode.Scalar = "\u{0DCA}"

    private static func isSign(_ scalar: Unicode.Scalar) -> Bool { (0x0DCA...0x0DDF).contains(scalar.value) }
    private static func isVowelSign(_ scalar: Unicode.Scalar) -> Bool { (0x0DCF...0x0DDF).contains(scalar.value) }

    /// The model sometimes mixes both alphabets inside one word ("ඩොක්tර"). Those are written in Sinhala.
    static func inOneAlphabet(_ word: String) -> String {
        let all = Array(word.unicodeScalars)
        guard all.contains(where: { ("a"..."z").contains($0) }), all.contains(where: { (0x0D80...0x0DFF).contains($0.value) }) else { return word }
        var out = String.UnicodeScalarView()
        var needsVowel = false
        for (i, letter) in all.enumerated() {
            let after = i + 1 < all.count ? all[i + 1] : nil
            if let consonant = consonants[letter] {
                out.append(consonant)
                let vowelFollows = after.map { vowels[$0] != nil } ?? false
                if !vowelFollows, !(after.map(isSign) ?? false) { out.append(killer) }
                needsVowel = vowelFollows
            } else if let vowel = vowels[letter] {
                let followsConsonant = out.last.map { (0x0D9A...0x0DC6).contains($0.value) } ?? false
                out.append(contentsOf: (needsVowel || followsConsonant ? vowel.joined : vowel.alone).unicodeScalars)
                needsVowel = false
            } else {
                out.append(letter)
            }
        }
        var tidy = String.UnicodeScalarView()
        for scalar in out where !(isVowelSign(scalar) && (tidy.last.map(isVowelSign) ?? false)) { tidy.append(scalar) }
        return String(tidy)
    }

    /// The model leaves out the invisible mark that joins ර and ය to the letter before them, as in "ශ්‍රී" and "විද්‍යාව".
    static func joinLetters(_ word: String) -> String {
        let all = Array(word.unicodeScalars)
        var out = String.UnicodeScalarView()
        for (i, letter) in all.enumerated() {
            out.append(letter)
            guard letter == killer, i > 0, i + 1 < all.count, all[i + 1] == "ර" || all[i + 1] == "ය" else { continue }
            if (0x0D9A...0x0DC6).contains(all[i - 1].value), all[i - 1] != "ර" { out.append("\u{200D}") }
        }
        return String(out)
    }
}
