import SwiftUI

struct HistoryView: View {
    @Environment(Center.self) private var center

    private var days: [(day: Date, entries: [Entry])] {
        Dictionary(grouping: center.history.entries) { Calendar.current.startOfDay(for: $0.at) }
            .sorted { $0.key > $1.key }
            .map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(days, id: \.day) { day in
                    Section(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                        ForEach(day.entries) { entry in EntryRow(entry: entry) }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if center.history.entries.isEmpty {
                    ContentUnavailableView("Nothing yet", systemImage: "text.alignleft", description: Text(center.settings.keepHistory ? "What you dictate is kept here, on this iPhone only." : "Keeping dictations is switched off in Settings."))
                }
            }
            .navigationTitle("Dictations")
            .toolbar {
                @Bindable var settings = center.settings
                Toggle("Show how I said it", systemImage: "pencil.line", isOn: $settings.showMarks)
            }
        }
    }
}

private struct EntryRow: View {
    @Environment(Center.self) private var center
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.at.formatted(date: .omitted, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
            Text(entry.text).font(.system(.body, design: .serif)).textSelection(.enabled)
            if center.settings.showMarks, let said = entry.said, said.hasMarks { MarkedText(said: said) }
        }
        .padding(.vertical, 6)
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { center.history.remove(entry) }
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text }
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text }
            ShareLink(item: entry.text)
            Button("Delete", systemImage: "trash", role: .destructive) { center.history.remove(entry) }
        }
    }
}
