import SwiftUI

struct SpeechView: View {
    @Environment(Center.self) private var center
    @State private var summary = SpeechSummary()

    private static let thirtyDays: TimeInterval = 30 * 24 * 60 * 60

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("What Unhurried noticed in your dictations over the last 30 days. It misses some and is sometimes wrong, so take it as a rough picture and not a score. Only this iPhone has it.")
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
                ForEach(rows, id: \.what) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.what).font(.system(.title3, design: .serif))
                        ForEach(row.more, id: \.self) { Text($0).foregroundStyle(.secondary) }
                    }
                    .padding(.vertical, 6)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Your speech")
            .task(id: center.history.entries) { await add() }
        }
    }

    private func add() async {
        let since = Date().addingTimeInterval(-Self.thirtyDays)
        let said = center.history.entries.filter { $0.at > since }.compactMap(\.said)
        guard let script = Bundle.main.url(forResource: "core", withExtension: "js"), let core = try? Core(script: script) else { return }
        summary = (try? await core.summarise(said)) ?? summary
    }

    private struct Row {
        var what: String
        var more: [String]
    }

    private var rows: [Row] {
        guard summary.words > 0 else { return [Row(what: "Nothing yet", more: ["This fills in as you dictate."])] }
        var rows = [Row(what: "\(summary.words) \(summary.words == 1 ? "word" : "words")", more: ["In \(summary.dictations) \(summary.dictations == 1 ? "dictation" : "dictations")."])]
        if summary.repeats > 0 {
            let share = max(1, Int((100 * Double(summary.repeats) / Double(summary.words)).rounded()))
            rows.append(Row(what: "Repeated \(times(summary.repeats))", more: [
                "About \(share) for every 100 words.",
                summary.sounds.isEmpty ? nil : "Sounds you repeated: \(named(summary.sounds)).",
                "Words it happened on: \(named(summary.repeatedWords)).",
            ].compactMap { $0 }))
        }
        if summary.held > 0 { rows.append(Row(what: "Held a sound \(times(summary.held))", more: ["On: \(named(summary.heldWords))."])) }
        if summary.pauses > 0 {
            rows.append(Row(what: "Went quiet \(times(summary.pauses))", more: ["The longest lasted \(summary.longestPause.formatted()) seconds, and it kept listening."]))
        }
        if !summary.fillers.isEmpty { rows.append(Row(what: "Said \(named(summary.fillers, most: 3))", more: [])) }
        return rows
    }

    private func times(_ n: Int) -> String { n == 1 ? "once" : n == 2 ? "twice" : "\(n) times" }

    private func named(_ counts: [SpeechSummary.Count], most: Int = 6) -> String {
        counts.prefix(most).map { $0.times > 1 ? "\($0.name) (\($0.times))" : $0.name }.joined(separator: ", ")
    }
}
