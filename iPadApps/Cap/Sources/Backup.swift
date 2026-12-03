import Foundation
import SwiftData

/// Full, versioned copy of the user's data, used for JSON export and restore.
struct CapBackup: Codable {
    struct Category: Codable {
        var name: String
        var icon: String
        var colorIndex: Int
        var isIncome: Bool
        var monthlyBudget: Double
        var sortOrder: Int
    }

    struct Transaction: Codable {
        var amount: Double
        var isIncome: Bool
        var date: Date
        var note: String
        var categoryIndex: Int?
        var recurringID: UUID?
    }

    struct Recurring: Codable {
        var ruleID: UUID
        var title: String
        var amount: Double
        var isIncome: Bool
        var dayOfMonth: Int
        var categoryName: String
        var startDate: Date
        var lastGenerated: Date?
        var isActive: Bool
    }

    struct HabitDay: Codable {
        var day: Date
        var count: Int
    }

    struct HabitItem: Codable {
        var name: String
        var icon: String
        var colorIndex: Int
        var createdAt: Date
        var targetPerDay: Int
        var weekdays: [Int]
        var isArchived: Bool
        var sortOrder: Int
        var entries: [HabitDay]
    }

    struct Step: Codable {
        var title: String
        var isDone: Bool
        var order: Int
    }

    struct GoalItem: Codable {
        var title: String
        var icon: String
        var colorIndex: Int
        var createdAt: Date
        var deadline: Date?
        var usesMilestones: Bool
        var target: Double
        var current: Double
        var unit: String
        var completedAt: Date?
        var note: String
        var milestones: [Step]
    }

    struct Journal: Codable {
        var day: Date
        var mood: Int
        var energy: Int
        var sleepHours: Double
        var tags: [String]
        var text: String
    }

    struct Review: Codable {
        var createdAt: Date
        var periodStart: Date
        var title: String
        var summary: String
        var wins: [String]
        var watchouts: [String]
        var suggestions: [String]
    }

    var format: String
    var version: Int
    var exportedAt: Date
    var currency: String
    var categories: [Category]
    var transactions: [Transaction]
    var recurring: [Recurring]
    var habits: [HabitItem]
    var goals: [GoalItem]
    var journal: [Journal]
    var reviews: [Review]
}

enum BackupError: LocalizedError {
    case notACapBackup

    var errorDescription: String? {
        switch self {
        case .notACapBackup: return "Ce fichier n'est pas une sauvegarde Cap."
        }
    }
}

enum BackupService {
    static let formatName = "cap-backup"

    // MARK: Export

    static func makeBackup(context: ModelContext) -> CapBackup {
        let categories = (try? context.fetch(FetchDescriptor<BudgetCategory>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let transactions = (try? context.fetch(FetchDescriptor<MoneyTransaction>(sortBy: [SortDescriptor(\.date)]))) ?? []
        let rules = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        let habits = (try? context.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let goals = (try? context.fetch(FetchDescriptor<Goal>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let journal = (try? context.fetch(FetchDescriptor<JournalEntry>(sortBy: [SortDescriptor(\.day)]))) ?? []
        let reviews = (try? context.fetch(FetchDescriptor<WeeklyReview>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []

        var categoryIndex: [PersistentIdentifier: Int] = [:]
        for (index, category) in categories.enumerated() {
            categoryIndex[category.persistentModelID] = index
        }

        let categoryItems: [CapBackup.Category] = categories.map {
            CapBackup.Category(name: $0.name, icon: $0.icon, colorIndex: $0.colorIndex, isIncome: $0.isIncome,
                               monthlyBudget: $0.monthlyBudget, sortOrder: $0.sortOrder)
        }
        let transactionItems: [CapBackup.Transaction] = transactions.map { transaction in
            var index: Int?
            if let category = transaction.category { index = categoryIndex[category.persistentModelID] }
            return CapBackup.Transaction(amount: transaction.amount, isIncome: transaction.isIncome, date: transaction.date,
                                         note: transaction.note, categoryIndex: index, recurringID: transaction.recurringID)
        }
        let ruleItems: [CapBackup.Recurring] = rules.map {
            CapBackup.Recurring(ruleID: $0.ruleID, title: $0.title, amount: $0.amount, isIncome: $0.isIncome,
                                dayOfMonth: $0.dayOfMonth, categoryName: $0.categoryName, startDate: $0.startDate,
                                lastGenerated: $0.lastGenerated, isActive: $0.isActive)
        }
        let habitItems: [CapBackup.HabitItem] = habits.map { habit in
            let days: [CapBackup.HabitDay] = habit.entries.sorted { $0.day < $1.day }.map { CapBackup.HabitDay(day: $0.day, count: $0.count) }
            return CapBackup.HabitItem(name: habit.name, icon: habit.icon, colorIndex: habit.colorIndex, createdAt: habit.createdAt,
                                       targetPerDay: habit.targetPerDay, weekdays: habit.weekdays, isArchived: habit.isArchived,
                                       sortOrder: habit.sortOrder, entries: days)
        }
        let goalItems: [CapBackup.GoalItem] = goals.map { goal in
            let steps: [CapBackup.Step] = goal.sortedMilestones.map { CapBackup.Step(title: $0.title, isDone: $0.isDone, order: $0.order) }
            return CapBackup.GoalItem(title: goal.title, icon: goal.icon, colorIndex: goal.colorIndex, createdAt: goal.createdAt,
                                      deadline: goal.deadline, usesMilestones: goal.usesMilestones, target: goal.target,
                                      current: goal.current, unit: goal.unit, completedAt: goal.completedAt, note: goal.note,
                                      milestones: steps)
        }
        let journalItems: [CapBackup.Journal] = journal.map {
            CapBackup.Journal(day: $0.day, mood: $0.mood, energy: $0.energy, sleepHours: $0.sleepHours, tags: $0.tags, text: $0.text)
        }
        let reviewItems: [CapBackup.Review] = reviews.map {
            CapBackup.Review(createdAt: $0.createdAt, periodStart: $0.periodStart, title: $0.title, summary: $0.summary,
                             wins: $0.wins, watchouts: $0.watchouts, suggestions: $0.suggestions)
        }

        return CapBackup(format: formatName, version: 1, exportedAt: .now, currency: Money.currencyCode,
                         categories: categoryItems, transactions: transactionItems, recurring: ruleItems,
                         habits: habitItems, goals: goalItems, journal: journalItems, reviews: reviewItems)
    }

    static func jsonData(context: ModelContext) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(makeBackup(context: context))
    }

    static func transactionsCSV(context: ModelContext) -> String {
        let transactions = (try? context.fetch(FetchDescriptor<MoneyTransaction>(sortBy: [SortDescriptor(\.date)]))) ?? []
        var rows = ["Date;Type;Montant;Catégorie;Note"]
        for transaction in transactions {
            rows.append([
                dayString(transaction.date),
                transaction.isIncome ? "Revenu" : "Dépense",
                decimal(transaction.signedAmount),
                transaction.category?.name ?? "",
                transaction.note,
            ].map(escape).joined(separator: ";"))
        }
        return rows.joined(separator: "\n")
    }

    static func journalCSV(context: ModelContext) -> String {
        let entries = (try? context.fetch(FetchDescriptor<JournalEntry>(sortBy: [SortDescriptor(\.day)]))) ?? []
        var rows = ["Date;Humeur;Énergie;Sommeil (h);Étiquettes;Note"]
        for entry in entries {
            rows.append([
                dayString(entry.day),
                String(entry.mood),
                String(entry.energy),
                decimal(entry.sleepHours),
                entry.tags.joined(separator: ", "),
                entry.text,
            ].map(escape).joined(separator: ";"))
        }
        return rows.joined(separator: "\n")
    }

    static func habitsCSV(context: ModelContext) -> String {
        let entries = (try? context.fetch(FetchDescriptor<HabitEntry>(sortBy: [SortDescriptor(\.day)]))) ?? []
        var rows = ["Date;Habitude;Nombre;Objectif du jour"]
        for entry in entries where entry.count > 0 {
            guard let habit = entry.habit else { continue }
            rows.append([dayString(entry.day), habit.name, String(entry.count), String(habit.targetPerDay)]
                .map(escape).joined(separator: ";"))
        }
        return rows.joined(separator: "\n")
    }

    /// Writes data to a temporary file with a readable name, ready to be shared.
    static func temporaryFile(named baseName: String, ext: String, data: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(baseName) \(dayString(.now)).\(ext)")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// UTF-8 with a byte-order mark, so Excel and Numbers read accents correctly.
    static func csvData(_ text: String) -> Data {
        Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
    }

    // MARK: Import

    static func decode(_ data: Data) throws -> CapBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(CapBackup.self, from: data)
        guard backup.format == formatName else { throw BackupError.notACapBackup }
        return backup
    }

    /// Replaces every record with the content of the backup.
    static func restore(_ backup: CapBackup, into context: ModelContext) {
        DemoData.eraseAll(in: context)
        UserDefaults.standard.set(backup.currency, forKey: "currency")

        let categories = backup.categories.map { item -> BudgetCategory in
            let category = BudgetCategory(name: item.name, icon: item.icon, colorIndex: item.colorIndex, isIncome: item.isIncome,
                                          monthlyBudget: item.monthlyBudget, sortOrder: item.sortOrder)
            context.insert(category)
            return category
        }

        for item in backup.transactions {
            let transaction = MoneyTransaction(amount: item.amount, isIncome: item.isIncome, date: item.date,
                                               note: item.note, recurringID: item.recurringID)
            context.insert(transaction)
            if let index = item.categoryIndex, categories.indices.contains(index) {
                transaction.category = categories[index]
            }
        }

        for item in backup.recurring {
            let rule = RecurringRule(title: item.title, amount: item.amount, isIncome: item.isIncome, dayOfMonth: item.dayOfMonth,
                                     categoryName: item.categoryName, startDate: item.startDate)
            rule.ruleID = item.ruleID
            rule.lastGenerated = item.lastGenerated
            rule.isActive = item.isActive
            context.insert(rule)
        }

        for item in backup.habits {
            let habit = Habit(name: item.name, icon: item.icon, colorIndex: item.colorIndex, targetPerDay: item.targetPerDay,
                              weekdays: item.weekdays, sortOrder: item.sortOrder, createdAt: item.createdAt)
            habit.isArchived = item.isArchived
            context.insert(habit)
            for day in item.entries {
                let entry = HabitEntry(day: day.day, count: day.count)
                context.insert(entry)
                entry.habit = habit
            }
        }

        for item in backup.goals {
            let goal = Goal(title: item.title, icon: item.icon, colorIndex: item.colorIndex, deadline: item.deadline,
                            usesMilestones: item.usesMilestones, target: item.target, current: item.current,
                            unit: item.unit, note: item.note)
            goal.createdAt = item.createdAt
            goal.completedAt = item.completedAt
            context.insert(goal)
            for step in item.milestones {
                let milestone = Milestone(title: step.title, order: step.order, isDone: step.isDone)
                context.insert(milestone)
                milestone.goal = goal
            }
        }

        for item in backup.journal {
            context.insert(JournalEntry(day: item.day, mood: item.mood, energy: item.energy, sleepHours: item.sleepHours,
                                        tags: item.tags, text: item.text))
        }

        for item in backup.reviews {
            let review = WeeklyReview(periodStart: item.periodStart, title: item.title, summary: item.summary,
                                      wins: item.wins, watchouts: item.watchouts, suggestions: item.suggestions)
            review.createdAt = item.createdAt
            context.insert(review)
        }

        try? context.save()
    }

    // MARK: Helpers

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func decimal(_ value: Double) -> String {
        String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == ";" || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
