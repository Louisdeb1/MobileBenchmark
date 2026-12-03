import SwiftData
import SwiftUI

struct HabitsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Habit.sortOrder) private var allHabits: [Habit]
    @State private var editing: Habit?
    @State private var creating = false
    @State private var showArchived = false

    private var habits: [Habit] { allHabits.filter { $0.isArchived == showArchived } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                weekStrip
                if allHabits.isEmpty {
                    ContentUnavailableView {
                        Label("Aucune habitude", systemImage: "checkmark.circle")
                    } description: {
                        Text("Créez une habitude à suivre chaque jour : boire de l'eau, lire, faire du sport…")
                    } actions: {
                        Button("Créer une habitude") { creating = true }.buttonStyle(.borderedProminent)
                    }
                } else {
                    Panel(title: "Régularité (toutes habitudes)", symbol: "square.grid.3x3.fill", tint: .orange) {
                        Heatmap(weeks: 20) { day in overallRatio(on: day) }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18, alignment: .top)], spacing: 18) {
                        ForEach(habits) { habit in
                            HabitCard(habit: habit) { editing = habit }
                        }
                    }
                }
            }
            .padding(26)
        }
        .navigationTitle(showArchived ? "Habitudes archivées" : "Habitudes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: $showArchived) {
                    Label("Archivées", systemImage: "archivebox")
                }
                Button { creating = true } label: { Label("Nouvelle habitude", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $creating) { HabitEditor(habit: nil, nextSortOrder: allHabits.count) }
        .sheet(item: $editing) { habit in HabitEditor(habit: habit, nextSortOrder: allHabits.count) }
    }

    private var activeHabits: [Habit] { allHabits.filter { !$0.isArchived } }

    private func overallRatio(on day: Date) -> Double? {
        let scheduled = activeHabits.filter { $0.isScheduled(on: day) && Calendar.current.startOfDay(for: $0.createdAt) <= day }
        guard !scheduled.isEmpty else { return nil }
        return Double(scheduled.filter { $0.isDone(on: day) }.count) / Double(scheduled.count)
    }

    /// Monday → Sunday of the current week, with the share of habits done.
    private var weekStrip: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today)
        let mondayOffset = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -mondayOffset, to: today) ?? today
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
        return HStack(spacing: 10) {
            ForEach(days, id: \.self) { day in
                let ratio = overallRatio(on: day) ?? 0
                let isToday = calendar.isDateInToday(day)
                VStack(spacing: 6) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)).capitalized)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isToday ? Color.orange : Color.secondary)
                    ZStack {
                        ProgressRing(progress: day > today ? 0 : ratio, color: .orange, lineWidth: 6)
                        Text(day.formatted(.dateTime.day()))
                            .font(.subheadline.weight(isToday ? .bold : .regular).monospacedDigit())
                    }
                    .frame(width: 46, height: 46)
                }
                .frame(maxWidth: .infinity)
                .opacity(day > today ? 0.4 : 1)
            }
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct HabitCard: View {
    @Environment(\.modelContext) private var context
    let habit: Habit
    var onEdit: () -> Void

    var body: some View {
        let count = habit.count(on: .now)
        let scheduledToday = habit.isScheduled(on: .now)
        Panel {
            HStack(spacing: 12) {
                IconBadge(symbol: habit.icon, color: habit.color, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.name).font(.headline)
                    Text(habit.scheduleDescription + (habit.targetPerDay > 1 ? " · \(habit.targetPerDay) fois" : ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onEdit) {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 16) {
                stat("\(habit.currentStreak)", "série", "flame.fill", .red)
                stat("\(habit.bestStreak)", "record", "trophy.fill", .yellow)
                stat("\(Int((habit.completionRate() * 100).rounded())) %", "sur 30 j", "chart.bar.fill", habit.color)
            }

            Heatmap(weeks: 12, color: habit.color) { day in
                guard habit.isScheduled(on: day), day >= Calendar.current.startOfDay(for: habit.createdAt) else { return nil }
                return min(1, Double(habit.count(on: day)) / Double(habit.targetPerDay))
            }

            if scheduledToday {
                HStack(spacing: 10) {
                    if habit.targetPerDay > 1 {
                        Button {
                            HabitActions.decrement(habit, on: .now, context: context)
                        } label: {
                            Image(systemName: "minus").frame(width: 44, height: 36)
                        }
                        .buttonStyle(.bordered)
                        .disabled(count == 0)
                    }
                    Button {
                        HabitActions.increment(habit, on: .now, context: context)
                    } label: {
                        Label(buttonTitle(count: count), systemImage: count >= habit.targetPerDay ? "checkmark.circle.fill" : "circle")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(count >= habit.targetPerDay ? habit.color : habit.color.opacity(0.6))
                }
            } else {
                Text("Pas prévue aujourd'hui").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .sensoryFeedback(.success, trigger: count >= habit.targetPerDay)
    }

    private func buttonTitle(count: Int) -> String {
        if habit.targetPerDay == 1 { return count >= 1 ? "Fait aujourd'hui" : "Marquer comme fait" }
        return "\(count)/\(habit.targetPerDay) aujourd'hui"
    }

    private func stat(_ value: String, _ label: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.subheadline.weight(.bold).monospacedDigit())
                Text(label).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// GitHub-style grid: one column per week, one cell per day (Monday on top).
struct Heatmap: View {
    var weeks: Int
    var color: Color = .orange
    var value: (Date) -> Double?

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today)
        let mondayOffset = (weekday + 5) % 7
        let thisMonday = calendar.date(byAdding: .day, value: -mondayOffset, to: today) ?? today
        let firstMonday = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: thisMonday) ?? thisMonday

        GeometryReader { geometry in
            let spacing: CGFloat = 3
            let cell = max(4, min(16, (geometry.size.width - spacing * CGFloat(weeks - 1)) / CGFloat(weeks)))
            HStack(alignment: .top, spacing: spacing) {
                ForEach(0..<weeks, id: \.self) { week in
                    VStack(spacing: spacing) {
                        ForEach(0..<7, id: \.self) { dayIndex in
                            let day = calendar.date(byAdding: .day, value: week * 7 + dayIndex, to: firstMonday) ?? today
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(fill(for: day, today: today))
                                .frame(width: cell, height: cell)
                        }
                    }
                }
            }
        }
        .frame(height: 7 * 16 + 6 * 3)
    }

    private func fill(for day: Date, today: Date) -> Color {
        if day > today { return .clear }
        guard let ratio = value(day) else { return Color.secondary.opacity(0.08) }
        if ratio <= 0 { return Color.secondary.opacity(0.15) }
        return color.opacity(0.25 + 0.75 * ratio)
    }
}

struct HabitEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let habit: Habit?
    let nextSortOrder: Int

    @State private var name = ""
    @State private var icon = "checkmark.seal.fill"
    @State private var colorIndex = 2
    @State private var target = 1
    @State private var weekdays: Set<Int> = []
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Habitude") {
                    TextField("Nom (ex. : Lire 20 minutes)", text: $name)
                    Stepper(target == 1 ? "Une fois par jour" : "\(target) fois par jour", value: $target, in: 1...20)
                }
                Section {
                    HStack {
                        ForEach(Calendar.mondayFirstWeekdays, id: \.self) { weekday in
                            let selected = weekdays.isEmpty || weekdays.contains(weekday)
                            Button {
                                toggle(weekday)
                            } label: {
                                Text(Calendar.shortWeekdayName(weekday))
                                    .font(.headline)
                                    .frame(width: 40, height: 40)
                                    .background(selected ? Palette.color(colorIndex) : Color.secondary.opacity(0.12), in: Circle())
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                        }
                    }
                } header: {
                    Text("Jours")
                } footer: {
                    Text(weekdays.isEmpty ? "Tous les jours." : "Seulement les jours sélectionnés.")
                }
                Section("Couleur") { ColorPickerRow(selection: $colorIndex) }
                Section("Icône") {
                    SymbolPicker(selection: $icon, color: Palette.color(colorIndex), symbols: SymbolSets.habits)
                }
                if let habit {
                    Section {
                        Button(habit.isArchived ? "Réactiver l'habitude" : "Archiver l'habitude") {
                            habit.isArchived.toggle()
                            try? context.save()
                            dismiss()
                        }
                        Button("Supprimer l'habitude et son historique", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(habit == nil ? "Nouvelle habitude" : "Modifier l'habitude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Supprimer cette habitude ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let habit { context.delete(habit) }
                    try? context.save()
                    dismiss()
                }
            } message: {
                Text("Tout l'historique de cette habitude sera effacé.")
            }
            .onAppear {
                guard let habit else { return }
                name = habit.name
                icon = habit.icon
                colorIndex = habit.colorIndex
                target = habit.targetPerDay
                weekdays = Set(habit.weekdays)
            }
        }
    }

    private func toggle(_ weekday: Int) {
        var current = weekdays.isEmpty ? Set(1...7) : weekdays
        if current.contains(weekday) { current.remove(weekday) } else { current.insert(weekday) }
        if current.isEmpty { return }
        weekdays = current.count == 7 ? [] : current
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let habit {
            habit.name = trimmed
            habit.icon = icon
            habit.colorIndex = colorIndex
            habit.targetPerDay = target
            habit.weekdays = weekdays.sorted()
        } else {
            let habit = Habit(name: trimmed, icon: icon, colorIndex: colorIndex, targetPerDay: target,
                              weekdays: weekdays.sorted(), sortOrder: nextSortOrder)
            context.insert(habit)
        }
        try? context.save()
        dismiss()
    }
}
