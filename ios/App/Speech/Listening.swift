import Foundation

// Where someone was silent, and how to shorten that before recognition. The same rules as src/speech/listening.js.

let sampleRate = 16_000

struct Span: Equatable {
    var start: Double
    var end: Double
}

enum Listening {
    private static let frame = 160
    private static let padding = 20
    private static let thirdOfASecond = 33
    private static let microphoneOff: Float = -90
    private static let longestSilenceKept = 0.6

    /// Loudness of each 10 ms, in decibels.
    static func loudness(_ samples: ArraySlice<Float>) -> [Float] {
        samples.withUnsafeBufferPointer { all in
            (0..<all.count / frame).map { f in
                var sum: Float = 0
                for i in f * frame..<(f + 1) * frame { sum += all[i] * all[i] }
                return 10 * log10(sum / Float(frame) + 1e-10)
            }
        }
    }

    /// How loud the room and the voice are, each taken from a third of a second, so one word in a long silence still counts.
    static func range(_ levels: [Float]) -> (quiet: Float, loud: Float) {
        let sorted = levels.sorted()
        let heard = sorted[(sorted.firstIndex { $0 > microphoneOff } ?? 0)...]
        let quiet = heard[heard.startIndex + min(thirdOfASecond, heard.count / 10)]
        return (quiet, heard[heard.startIndex + max(0, heard.count - thirdOfASecond)])
    }

    /// Stretches with a voice in them, in seconds.
    static func findSpeech(_ samples: ArraySlice<Float>) -> [Span] {
        let levels = loudness(samples)
        guard !levels.isEmpty else { return [] }
        let (quiet, loud) = range(levels)
        guard loud >= -65 else { return [] }
        let threshold = loud - quiet < 12 ? -Float.infinity : quiet + (loud - quiet) / 3

        var spans: [(from: Int, to: Int)] = []
        for (f, level) in levels.enumerated() where level >= threshold {
            let from = max(0, f - padding)
            let to = min(levels.count, f + 1 + padding)
            if let last = spans.last, from <= last.to {
                spans[spans.count - 1].to = to
            } else {
                spans.append((from, to))
            }
        }
        return spans.map { Span(start: Double($0.from * frame) / Double(sampleRate), end: Double($0.to * frame) / Double(sampleRate)) }
    }

    /// The same speech with long silences shortened, and the way back from its times to the original's.
    static func shortenSilences(_ samples: ArraySlice<Float>, _ speech: [Span]) -> (samples: [Float], timeOf: (Double) -> Double) {
        let margin = longestSilenceKept / 2
        let rate = Double(sampleRate)
        var short: [Float] = []
        var parts: [(from: Int, offset: Int)] = []
        for (i, span) in speech.enumerated() {
            let start = max(span.start - margin, i > 0 ? (speech[i - 1].end + span.start) / 2 : 0)
            let end = min(span.end + margin, i + 1 < speech.count ? (span.end + speech[i + 1].start) / 2 : Double(samples.count) / rate)
            let from = Int((start * rate).rounded())
            let to = Int((end * rate).rounded())
            parts.append((from, short.count))
            short.append(contentsOf: samples[samples.startIndex + from..<samples.startIndex + to])
        }
        return (short, { seconds in
            guard let part = parts.last(where: { Double($0.offset) <= seconds * rate }) else { return seconds }
            return seconds + Double(part.from - part.offset) / rate
        })
    }

    /// Cuts long dictation at its longest silences, so no piece is longer than the recogniser handles well.
    static func splitAtSilences(_ speech: [Span], longest: Double = 25) -> [[Span]] {
        var pieces: [[Span]] = []
        var current: [Span] = []
        for span in speech {
            if let first = current.first, let last = current.last, span.end - first.start > longest {
                var cut = current.count
                var widest = span.start - last.end
                for i in 1..<max(1, current.count) {
                    let gap = current[i].start - current[i - 1].end
                    if gap > widest, current[i - 1].end - first.start > longest / 3 { (widest, cut) = (gap, i) }
                }
                pieces.append(Array(current[..<cut]))
                current = Array(current[cut...])
            }
            current.append(span)
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }
}
