import Charts
import SwiftData
import SwiftUI

struct DashboardView: View {
    var navigate: (AppSection) -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \Habit.sortOrder) private var allHabits: [Habit]
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]
    @Query(sort: \Goal.createdAt) private var goals: [Goal]
    @Query(sort: \JournalEntry.day, order: .reverse) private var journal: [JournalEntry]
    @Query(sort: \WeeklyReview.createdAt, order: .reverse) private var reviews: [WeeklyReview]

    @State private var showTransaction = false
    @State private var transactionIsIncome = false
    @State private var showJournal = false

    private var habits: [Habit] { allHabits.filter { !$0.isArchived } }
    private var todayHabits: [Habit] { habits.filter { $0.isScheduled(on: .now) } }
    private var monthTransactions: [MoneyTransaction] { BudgetMath.transactions(transactions, inMonthOf: .now) }
    private var todayEntry: JournalEntry? { journal.first { Calendar.current.isDateInToday($0.day) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18, alignment: .top)], alignment: .leading, spacing: 18) {
                    habitsPanel
                    budgetPanel
                    moodPanel
                    goalsPanel
                    spendingPanel
                    insightPanel
                }
            }
            .padding(26)
        }
        .navigationTitle("Tableau de bord")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showTransaction) {
            TransactionEditor(transaction: nil, startAsIncome: transactionIsIncome)
        }
        .sheet(isPresented: $showJournal) {
            JournalEditor(entry: todayEntry, day: .now)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(greeting).font(.largeTitle.bold())
            }
            Spacer()
            HStack(spacing: 10) {
                quickButton("Dépense", "minus.circle.fill", .red) {
                    transactionIsIncome = false
                    showTransaction = true
                }
                quickButton("Revenu", "plus.circle.fill", .green) {
                    transactionIsIncome = true
                    showTransaction = true
                }
                quickButton("Journal", "square.and.pencil", .pink) {
                    showJournal = true
                }
            }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: return "Bonjour"
        case 12..<18: return "Bon après-midi"
        default: return "Bonsoir"
        }
    }

    private func quickButton(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(color.opacity(0.14), in: Capsule())
                .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }

    // MARK: Panels

    private var habitsPanel: some View {
        let done = todayHabits.filter { $0.isDone(on: .now) }.count
        let total = todayHabits.count
        return Panel(title: "Habitudes du jour", symbol: "checkmark.circle.fill", tint: .orange) {
            if todayHabits.isEmpty {
                EmptyPanelText(text: "Aucune habitude prévue aujourd'hui.")
            } else {
                HStack(spacing: 18) {
                    ZStack {
                        ProgressRing(progress: total == 0 ? 0 : Double(done) / Double(total), color: .orange, lineWidth: 12)
                        VStack(spacing: 0) {
                            Text("\(done)/\(total)").font(.title3.bold().monospacedDigit())
                            Text("faites").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 92, height: 92)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(todayHabits.prefix(5)) { habit in
                            HabitQuickRow(habit: habit)
                        }
                    }
                }
            }
            Button("Toutes les habitudes") { navigate(.habits) }
                .font(.subheadline)
        }
    }

    private var budgetPanel: some View {
        let spent = BudgetMath.spent(monthTransactions)
        let budget = BudgetMath.totalBudget(categories)
        let calendar = Calendar.current
        let daysLeft = calendar.daysInMonth(for: .now) - calendar.component(.day, from: .now) + 1
        let remaining = budget - spent
        let ratio = budget > 0 ? spent / budget : 0
        return Panel(title: "Budget de \(Date.now.formatted(.dateTime.month(.wide)))", symbol: "creditcard.fill", tint: .green) {
            HStack(alignment: .center, spacing: 18) {
                ZStack {
                    ProgressRing(progress: ratio, color: ratio > 1 ? .red : (ratio > 0.85 ? .orange : .green), lineWidth: 12)
                    Text("\(Int((ratio * 100).rounded())) %").font(.headline.monospacedDigit())
                }
                .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 6) {
                    Text(Money.format(spent, decimals: false)).font(.title2.bold().monospacedDigit())
                    Text("dépensés sur \(Money.format(budget, decimals: false))").font(.subheadline).foregroundStyle(.secondary)
                    if budget > 0 {
                        Text(remaining >= 0
                             ? "Reste \(Money.format(remaining, decimals: false)), soit \(Money.format(remaining / Double(max(daysLeft, 1)), decimals: false)) par jour"
                             : "Dépassement de \(Money.format(-remaining, decimals: false))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(remaining >= 0 ? Color.green : Color.red)
                    }
                }
            }
            Button("Voir le budget") { navigate(.budget) }
                .font(.subheadline)
        }
    }

    private var moodPanel: some View {
        let recent = journal.filter { $0.day >= (Calendar.current.date(byAdding: .day, value: -14, to: .now) ?? .now) }
        return Panel(title: "Humeur", symbol: "face.smiling", tint: .pink) {
            if let entry = todayEntry {
                HStack(spacing: 12) {
                    Text(Mood.emoji(entry.mood)).font(.system(size: 40))
                    VStack(alignment: .leading) {
                        Text("Aujourd'hui : \(Mood.label(entry.mood))").font(.headline)
                        Text("Énergie \(entry.energy)/5 · Sommeil \(entry.sleepHours.formatted()) h")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Comment allez-vous aujourd'hui ?").font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    ForEach(1...5, id: \.self) { value in
                        Button {
                            let entry = JournalEntry(day: Calendar.current.startOfDay(for: .now), mood: value)
                            context.insert(entry)
                            try? context.save()
                        } label: {
                            Text(Mood.emoji(value)).font(.system(size: 34))
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            if recent.count >= 2 {
                Chart(recent) { entry in
                    LineMark(x: .value("Jour", entry.day, unit: .day), y: .value("Humeur", entry.mood))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Color.pink.gradient)
                    PointMark(x: .value("Jour", entry.day, unit: .day), y: .value("Humeur", entry.mood))
                        .foregroundStyle(Mood.color(entry.mood))
                        .symbolSize(30)
                }
                .chartYScale(domain: 1...5)
                .chartYAxis(.hidden)
                .chartXAxis(.hidden)
                .frame(height: 70)
            }
        }
    }

    private var goalsPanel: some View {
        let active = goals.filter { !$0.isCompleted }
        return Panel(title: "Objectifs", symbol: "flag.checkered", tint: .red) {
            if active.isEmpty {
                EmptyPanelText(text: goals.isEmpty ? "Aucun objectif pour l'instant." : "Tous vos objectifs sont atteints 🎉")
            }
            ForEach(active.prefix(4)) { goal in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Image(systemName: goal.icon).foregroundStyle(goal.color)
                        Text(goal.title).font(.subheadline.weight(.medium)).lineLimit(1)
                        Spacer()
                        Text("\(Int((goal.progress * 100).rounded())) %").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    ProgressView(value: goal.progress).tint(goal.color)
                }
            }
            Button("Tous les objectifs") { navigate(.goals) }
                .font(.subheadline)
        }
    }

    private var spendingPanel: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let days: [(Date, Double)] = (0..<14).reversed().compactMap { offset -> (Date, Double)? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let total = transactions.filter { !$0.isIncome && calendar.isDate($0.date, inSameDayAs: day) }
                .reduce(0) { $0 + $1.amount }
            return (day, total)
        }
        return Panel(title: "Dépenses des 14 derniers jours", symbol: "chart.bar.fill", tint: .blue) {
            Chart(days, id: \.0) { item in
                BarMark(x: .value("Jour", item.0, unit: .day), y: .value("Montant", item.1))
                    .foregroundStyle(Color.blue.gradient)
                    .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .frame(height: 150)
        }
    }

    private var insightPanel: some View {
        Panel(title: "Bilan IA", symbol: "sparkles", tint: .purple) {
            if let review = reviews.first {
                Text(review.title).font(.headline)
                Text(review.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
                Text(review.createdAt.formatted(.relative(presentation: .named)))
                    .font(.caption).foregroundStyle(.tertiary)
            } else {
                EmptyPanelText(text: "Apple Intelligence peut analyser votre semaine : dépenses, habitudes, humeur et objectifs.")
            }
            Button(reviews.isEmpty ? "Générer mon premier bilan" : "Voir les bilans") { navigate(.insights) }
                .font(.subheadline)
        }
    }
}

struct HabitQuickRow: View {
    @Environment(\.modelContext) private var context
    let habit: Habit

    var body: some View {
        let count = habit.count(on: .now)
        let done = count >= habit.targetPerDay
        Button {
            HabitActions.increment(habit, on: .now, context: context)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? habit.color : Color.secondary)
                    .font(.title3)
                Text(habit.name).font(.subheadline).lineLimit(1)
                    .strikethrough(done, color: .secondary)
                Spacer(minLength: 0)
                if habit.targetPerDay > 1 {
                    Text("\(count)/\(habit.targetPerDay)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: done)
    }
}
