import Foundation
import SwiftData
import SwiftUI

// MARK: - Colours & formatting

enum Palette {
    static let colors: [Color] = [.blue, .green, .orange, .pink, .purple, .teal, .red, .indigo, .yellow, .mint, .brown, .cyan]
    static let names = ["Bleu", "Vert", "Orange", "Rose", "Violet", "Turquoise", "Rouge", "Indigo", "Jaune", "Menthe", "Brun", "Cyan"]

    static func color(_ index: Int) -> Color { colors[abs(index) % colors.count] }
}

enum Money {
    static var currencyCode: String {
        UserDefaults.standard.string(forKey: "currency") ?? "EUR"
    }

    static func format(_ value: Double, decimals: Bool = true) -> String {
        value.formatted(.currency(code: currencyCode).precision(.fractionLength(decimals ? 2 : 0)))
    }
}

extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        self.date(from: dateComponents([.year, .month], from: date)) ?? startOfDay(for: date)
    }

    func endOfMonth(for date: Date) -> Date {
        let start = startOfMonth(for: date)
        return self.date(byAdding: DateComponents(month: 1), to: start) ?? date
    }

    func daysInMonth(for date: Date) -> Int {
        range(of: .day, in: .month, for: date)?.count ?? 30
    }

    /// Monday-first list of weekday numbers (2 … 7, 1).
    static let mondayFirstWeekdays = [2, 3, 4, 5, 6, 7, 1]

    static func shortWeekdayName(_ weekday: Int) -> String {
        ["D", "L", "M", "M", "J", "V", "S"][(weekday - 1 + 7) % 7]
    }
}

// MARK: - Habits

extension Habit {
    var color: Color { Palette.color(colorIndex) }

    func isScheduled(on day: Date, calendar: Calendar = .current) -> Bool {
        weekdays.isEmpty || weekdays.contains(calendar.component(.weekday, from: day))
    }

    func entry(on day: Date, calendar: Calendar = .current) -> HabitEntry? {
        let start = calendar.startOfDay(for: day)
        return entries.first { calendar.isDate($0.day, inSameDayAs: start) }
    }

    func count(on day: Date) -> Int { entry(on: day)?.count ?? 0 }

    func isDone(on day: Date) -> Bool { count(on: day) >= targetPerDay }

    var scheduleDescription: String {
        if weekdays.isEmpty || weekdays.count == 7 { return "Tous les jours" }
        if Set(weekdays) == Set([2, 3, 4, 5, 6]) { return "En semaine" }
        if Set(weekdays) == Set([1, 7]) { return "Le week-end" }
        return Calendar.mondayFirstWeekdays.filter { weekdays.contains($0) }
            .map { Calendar.shortWeekdayName($0) }
            .joined(separator: " ")
    }

    /// Consecutive scheduled days completed, ending today (or yesterday if today is not done yet).
    var currentStreak: Int {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: .now)
        let doneDays = Set(entries.filter { $0.count >= targetPerDay }.map { calendar.startOfDay(for: $0.day) })
        if !doneDays.contains(day) {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var streak = 0
        let earliest = calendar.startOfDay(for: createdAt)
        while day >= earliest {
            if isScheduled(on: day) {
                if doneDays.contains(day) { streak += 1 } else { break }
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    var bestStreak: Int {
        let calendar = Calendar.current
        let doneDays = Set(entries.filter { $0.count >= targetPerDay }.map { calendar.startOfDay(for: $0.day) })
        var day = calendar.startOfDay(for: createdAt)
        let today = calendar.startOfDay(for: .now)
        var best = 0
        var current = 0
        while day <= today {
            if isScheduled(on: day) {
                if doneDays.contains(day) {
                    current += 1
                    best = max(best, current)
                } else if day < today {
                    current = 0
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return best
    }

    /// Share of scheduled days completed over the last `days` days.
    func completionRate(days: Int = 30) -> Double {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var scheduled = 0
        var done = 0
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            if day < calendar.startOfDay(for: createdAt) { break }
            if isScheduled(on: day) {
                scheduled += 1
                if isDone(on: day) { done += 1 }
            }
        }
        return scheduled == 0 ? 0 : Double(done) / Double(scheduled)
    }
}

enum HabitActions {
    /// Adds one (or toggles a single-step habit) for the given day.
    static func increment(_ habit: Habit, on day: Date, context: ModelContext) {
        let start = Calendar.current.startOfDay(for: day)
        if let entry = habit.entry(on: start) {
            if habit.targetPerDay == 1 {
                entry.count = entry.count >= 1 ? 0 : 1
            } else {
                entry.count = entry.count >= habit.targetPerDay ? 0 : entry.count + 1
            }
        } else {
            let entry = HabitEntry(day: start, count: 1)
            context.insert(entry)
            entry.habit = habit
        }
        try? context.save()
    }

    static func decrement(_ habit: Habit, on day: Date, context: ModelContext) {
        guard let entry = habit.entry(on: day), entry.count > 0 else { return }
        entry.count -= 1
        try? context.save()
    }
}

// MARK: - Goals

extension Goal {
    var color: Color { Palette.color(colorIndex) }

    var progress: Double {
        if usesMilestones {
            guard !milestones.isEmpty else { return completedAt == nil ? 0 : 1 }
            return Double(milestones.filter(\.isDone).count) / Double(milestones.count)
        }
        guard target > 0 else { return 0 }
        return min(1, max(0, current / target))
    }

    var isCompleted: Bool { completedAt != nil || progress >= 1 }

    var sortedMilestones: [Milestone] { milestones.sorted { $0.order < $1.order } }

    var progressText: String {
        if usesMilestones {
            return "\(milestones.filter(\.isDone).count)/\(milestones.count) étapes"
        }
        let format: (Double) -> String = { value in
            value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
        }
        return "\(format(current)) / \(format(target)) \(unit)".trimmingCharacters(in: .whitespaces)
    }

    var deadlineText: String? {
        guard let deadline else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now),
                                                   to: Calendar.current.startOfDay(for: deadline)).day ?? 0
        if isCompleted { return "Terminé" }
        if days < 0 { return "En retard de \(-days) j" }
        if days == 0 { return "Aujourd'hui" }
        return "Encore \(days) j"
    }

    func refreshCompletion() {
        if progress >= 1 {
            if completedAt == nil { completedAt = .now }
        } else {
            completedAt = nil
        }
    }
}

// MARK: - Journal

enum Mood {
    static let emojis = ["😞", "🙁", "😐", "🙂", "😄"]
    static let labels = ["Difficile", "Bof", "Neutre", "Bien", "Super"]
    static let colors: [Color] = [.red, .orange, .yellow, .mint, .green]

    static func emoji(_ value: Int) -> String { emojis[min(max(value, 1), 5) - 1] }
    static func label(_ value: Int) -> String { labels[min(max(value, 1), 5) - 1] }
    static func color(_ value: Int) -> Color { colors[min(max(value, 1), 5) - 1] }

    static let suggestedTags = ["Sport", "Travail", "Amis", "Famille", "Lecture", "Nature", "Écrans", "Repos", "Créativité", "Stress"]
}

// MARK: - Budget

enum BudgetMath {
    static func transactions(_ all: [MoneyTransaction], inMonthOf date: Date) -> [MoneyTransaction] {
        let calendar = Calendar.current
        let start = calendar.startOfMonth(for: date)
        let end = calendar.endOfMonth(for: date)
        return all.filter { $0.date >= start && $0.date < end }
    }

    static func spent(_ transactions: [MoneyTransaction]) -> Double {
        transactions.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
    }

    static func earned(_ transactions: [MoneyTransaction]) -> Double {
        transactions.filter(\.isIncome).reduce(0) { $0 + $1.amount }
    }

    static func totalBudget(_ categories: [BudgetCategory]) -> Double {
        categories.filter { !$0.isIncome }.reduce(0) { $0 + $1.monthlyBudget }
    }
}

enum RecurringEngine {
    /// Creates the transactions of recurring rules that are due (rent, salary, subscriptions…).
    static func generateDue(context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        guard let rules = try? context.fetch(FetchDescriptor<RecurringRule>()),
              let categories = try? context.fetch(FetchDescriptor<BudgetCategory>()) else { return }
        var changed = false
        for rule in rules where rule.isActive {
            var month = calendar.startOfMonth(for: rule.lastGenerated.map { calendar.date(byAdding: .month, value: 1, to: $0) ?? now } ?? rule.startDate)
            while month <= now {
                let day = min(max(rule.dayOfMonth, 1), calendar.daysInMonth(for: month))
                guard let date = calendar.date(byAdding: .day, value: day - 1, to: month) else { break }
                if date > now { break }
                if date >= calendar.startOfDay(for: rule.startDate) {
                    let transaction = MoneyTransaction(amount: rule.amount, isIncome: rule.isIncome, date: date,
                                                       note: rule.title, recurringID: rule.ruleID)
                    context.insert(transaction)
                    transaction.category = categories.first { $0.name == rule.categoryName }
                    changed = true
                }
                rule.lastGenerated = date
                guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
                month = next
            }
        }
        if changed { try? context.save() }
    }
}
