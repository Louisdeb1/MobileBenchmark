import Charts
import SwiftData
import SwiftUI

struct JournalView: View {
    @Query(sort: \JournalEntry.day, order: .reverse) private var entries: [JournalEntry]
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @State private var editingDay: Date?
    @State private var range = 30

    private var recent: [JournalEntry] {
        let since = Calendar.current.date(byAdding: .day, value: -range, to: .now) ?? .now
        return entries.filter { $0.day >= since }
    }

    private var todayEntry: JournalEntry? { entries.first { Calendar.current.isDateInToday($0.day) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                todayCard
                if recent.count >= 2 {
                    HStack(alignment: .top, spacing: 18) {
                        moodChart
                        averages
                    }
                    correlations
                }
                Text("Historique").font(.title2.bold())
                if entries.isEmpty {
                    EmptyPanelText(text: "Votre journal est vide. Notez votre humeur une fois par jour : en quelques semaines, Cap vous montrera ce qui vous fait du bien.")
                }
                LazyVStack(spacing: 10) {
                    ForEach(entries) { entry in
                        Button {
                            editingDay = entry.day
                        } label: {
                            JournalRow(entry: entry)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(26)
        }
        .navigationTitle("Journal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Picker("Période", selection: $range) {
                    Text("14 j").tag(14)
                    Text("30 j").tag(30)
                    Text("90 j").tag(90)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
            }
        }
        .sheet(item: Binding(get: { editingDay.map(IdentifiedDate.init) }, set: { editingDay = $0?.date })) { item in
            JournalEditor(entry: entries.first { Calendar.current.isDate($0.day, inSameDayAs: item.date) }, day: item.date)
        }
    }

    private var todayCard: some View {
        Panel(title: "Aujourd'hui", symbol: "sun.max.fill", tint: .orange) {
            if let entry = todayEntry {
                HStack(spacing: 14) {
                    Text(Mood.emoji(entry.mood)).font(.system(size: 46))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Mood.label(entry.mood)).font(.title3.bold())
                        Text("Énergie \(entry.energy)/5 · Sommeil \(entry.sleepHours.formatted()) h")
                            .foregroundStyle(.secondary)
                        if !entry.text.isEmpty {
                            Text(entry.text).lineLimit(2)
                        }
                    }
                    Spacer()
                    Button("Modifier") { editingDay = entry.day }.buttonStyle(.bordered)
                }
            } else {
                HStack {
                    Text("Comment s'est passée votre journée ?").foregroundStyle(.secondary)
                    Spacer()
                    Button("Écrire") { editingDay = Calendar.current.startOfDay(for: .now) }
                        .buttonStyle(.borderedProminent)
                        .tint(.pink)
                }
            }
        }
    }

    private var moodChart: some View {
        Panel(title: "Humeur et énergie", symbol: "waveform.path.ecg", tint: .pink) {
            Chart {
                ForEach(recent) { entry in
                    LineMark(x: .value("Jour", entry.day, unit: .day), y: .value("Note", entry.mood),
                             series: .value("Série", "Humeur"))
                        .foregroundStyle(by: .value("Série", "Humeur"))
                        .interpolationMethod(.catmullRom)
                    LineMark(x: .value("Jour", entry.day, unit: .day), y: .value("Note", entry.energy),
                             series: .value("Série", "Énergie"))
                        .foregroundStyle(by: .value("Série", "Énergie"))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                }
            }
            .chartForegroundStyleScale(["Humeur": Color.pink, "Énergie": Color.orange])
            .chartYScale(domain: 1...5)
            .frame(height: 220)
        }
    }

    private var averages: some View {
        let mood = recent.map(\.mood).average
        let energy = recent.map(\.energy).average
        let sleep = recent.map(\.sleepHours).reduce(0, +) / Double(max(recent.count, 1))
        return VStack(spacing: 14) {
            MetricTile(title: "Humeur moyenne", value: String(format: "%.1f", mood) + " " + Mood.emoji(Int(mood.rounded())),
                       symbol: "face.smiling", color: .pink)
            MetricTile(title: "Énergie moyenne", value: String(format: "%.1f / 5", energy), symbol: "bolt.fill", color: .orange)
            MetricTile(title: "Sommeil moyen", value: String(format: "%.1f h", sleep), symbol: "bed.double.fill", color: .indigo)
        }
        .frame(maxWidth: 260)
    }

    private struct Insight: Identifiable {
        let label: String
        let symbol: String
        let delta: Double
        var id: String { label }
    }

    /// Average mood on days with vs without a habit or a tag.
    private var insights: [Insight] {
        var result: [Insight] = []
        let byDay = Dictionary(recent.map { (Calendar.current.startOfDay(for: $0.day), $0) }, uniquingKeysWith: { first, _ in first })
        for habit in habits where !habit.isArchived {
            var with: [Int] = []
            var without: [Int] = []
            for (day, entry) in byDay where habit.isScheduled(on: day) {
                if habit.isDone(on: day) { with.append(entry.mood) } else { without.append(entry.mood) }
            }
            if with.count >= 3, without.count >= 3 {
                result.append(Insight(label: habit.name, symbol: habit.icon, delta: with.average - without.average))
            }
        }
        let tags = Set(recent.flatMap(\.tags))
        for tag in tags {
            let with = recent.filter { $0.tags.contains(tag) }.map(\.mood)
            let without = recent.filter { !$0.tags.contains(tag) }.map(\.mood)
            if with.count >= 3, without.count >= 3 {
                result.append(Insight(label: "#\(tag)", symbol: "tag.fill", delta: with.average - without.average))
            }
        }
        return result.filter { abs($0.delta) >= 0.25 }.sorted { abs($0.delta) > abs($1.delta) }.prefix(6).map { $0 }
    }

    private var correlations: some View {
        Panel(title: "Ce qui influence votre humeur", symbol: "point.3.connected.trianglepath.dotted", tint: .purple) {
            if insights.isEmpty {
                EmptyPanelText(text: "Pas encore assez de données : continuez à remplir votre journal et vos habitudes.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                    ForEach(insights) { insight in
                        HStack(spacing: 10) {
                            Image(systemName: insight.symbol)
                                .foregroundStyle(insight.delta > 0 ? Color.green : Color.red)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(insight.label).font(.subheadline.weight(.medium))
                                Text(insight.delta > 0
                                     ? String(format: "+%.1f point d'humeur ces jours-là", insight.delta)
                                     : String(format: "%.1f point d'humeur ces jours-là", insight.delta))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background((insight.delta > 0 ? Color.green : Color.red).opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                Text("Une corrélation n'est pas une cause, mais c'est un bon indice.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

struct IdentifiedDate: Identifiable {
    let date: Date
    var id: Date { date }
}

extension Array where Element == Int {
    var average: Double { isEmpty ? 0 : Double(reduce(0, +)) / Double(count) }
}

struct JournalRow: View {
    let entry: JournalEntry

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(Mood.emoji(entry.mood)).font(.system(size: 30))
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.day.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                    .font(.subheadline.weight(.semibold))
                if !entry.text.isEmpty {
                    Text(entry.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                if !entry.tags.isEmpty {
                    Text(entry.tags.map { "#\($0)" }.joined(separator: " "))
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Label("\(entry.energy)/5", systemImage: "bolt.fill")
                Label("\(entry.sleepHours.formatted()) h", systemImage: "bed.double.fill")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }
}

struct JournalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let entry: JournalEntry?
    let day: Date

    @State private var mood = 3
    @State private var energy = 3
    @State private var sleep = 7.0
    @State private var tags: Set<String> = []
    @State private var text = ""
    @State private var customTag = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Humeur") {
                    HStack {
                        ForEach(1...5, id: \.self) { value in
                            Button {
                                mood = value
                            } label: {
                                VStack(spacing: 4) {
                                    Text(Mood.emoji(value)).font(.system(size: 38))
                                    Text(Mood.label(value)).font(.caption2)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(mood == value ? Mood.color(value).opacity(0.25) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("Énergie et sommeil") {
                    Stepper("Énergie : \(energy)/5", value: $energy, in: 1...5)
                    Stepper("Sommeil : \(sleep.formatted()) h", value: $sleep, in: 0...14, step: 0.5)
                }
                Section("Ce qui a marqué la journée") {
                    FlowTags(all: Array(Set(Mood.suggestedTags).union(tags)).sorted(), selected: $tags)
                    HStack {
                        TextField("Autre étiquette", text: $customTag)
                            .onSubmit(addTag)
                        Button("Ajouter", action: addTag)
                            .disabled(customTag.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("Notes") {
                    TextEditor(text: $text).frame(minHeight: 140)
                }
                if let entry {
                    Section {
                        Button("Supprimer cette entrée", role: .destructive) {
                            context.delete(entry)
                            try? context.save()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer") { save() } }
            }
            .onAppear {
                guard let entry else { return }
                mood = entry.mood
                energy = entry.energy
                sleep = entry.sleepHours
                tags = Set(entry.tags)
                text = entry.text
            }
        }
    }

    private func addTag() {
        let tag = customTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { return }
        tags.insert(tag)
        customTag = ""
    }

    private func save() {
        let target = entry ?? { () -> JournalEntry in
            let created = JournalEntry(day: Calendar.current.startOfDay(for: day))
            context.insert(created)
            return created
        }()
        target.mood = mood
        target.energy = energy
        target.sleepHours = sleep
        target.tags = tags.sorted()
        target.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        try? context.save()
        dismiss()
    }
}

/// Wrapping row of toggleable tags.
struct FlowTags: View {
    let all: [String]
    @Binding var selected: Set<String>

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
            ForEach(all, id: \.self) { tag in
                let isOn = selected.contains(tag)
                Button {
                    if isOn { selected.remove(tag) } else { selected.insert(tag) }
                } label: {
                    Text(tag)
                        .font(.subheadline)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(isOn ? Color.pink.opacity(0.22) : Color.secondary.opacity(0.1), in: Capsule())
                        .foregroundStyle(isOn ? Color.pink : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
