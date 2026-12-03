import Foundation
import SwiftData

// MARK: - Budget

@Model
final class BudgetCategory {
    var name: String
    var icon: String
    var colorIndex: Int
    var isIncome: Bool
    var monthlyBudget: Double
    var sortOrder: Int
    @Relationship(deleteRule: .nullify, inverse: \MoneyTransaction.category)
    var transactions: [MoneyTransaction] = []

    init(name: String, icon: String, colorIndex: Int, isIncome: Bool = false, monthlyBudget: Double = 0, sortOrder: Int = 0) {
        self.name = name
        self.icon = icon
        self.colorIndex = colorIndex
        self.isIncome = isIncome
        self.monthlyBudget = monthlyBudget
        self.sortOrder = sortOrder
    }
}

@Model
final class MoneyTransaction {
    var amount: Double
    var isIncome: Bool
    var date: Date
    var note: String
    var category: BudgetCategory?
    var recurringID: UUID?

    init(amount: Double, isIncome: Bool, date: Date, note: String = "", recurringID: UUID? = nil) {
        self.amount = amount
        self.isIncome = isIncome
        self.date = date
        self.note = note
        self.recurringID = recurringID
    }

    var signedAmount: Double { isIncome ? amount : -amount }
}

@Model
final class RecurringRule {
    var ruleID: UUID
    var title: String
    var amount: Double
    var isIncome: Bool
    var dayOfMonth: Int
    var categoryName: String
    var startDate: Date
    var lastGenerated: Date?
    var isActive: Bool

    init(title: String, amount: Double, isIncome: Bool, dayOfMonth: Int, categoryName: String, startDate: Date = .now) {
        self.ruleID = UUID()
        self.title = title
        self.amount = amount
        self.isIncome = isIncome
        self.dayOfMonth = dayOfMonth
        self.categoryName = categoryName
        self.startDate = startDate
        self.lastGenerated = nil
        self.isActive = true
    }
}

// MARK: - Habits

@Model
final class Habit {
    var name: String
    var icon: String
    var colorIndex: Int
    var createdAt: Date
    var targetPerDay: Int
    /// Calendar weekdays (1 = Sunday … 7 = Saturday). Empty = every day.
    var weekdays: [Int]
    var isArchived: Bool
    var sortOrder: Int
    @Relationship(deleteRule: .cascade, inverse: \HabitEntry.habit)
    var entries: [HabitEntry] = []

    init(name: String, icon: String, colorIndex: Int, targetPerDay: Int = 1, weekdays: [Int] = [], sortOrder: Int = 0, createdAt: Date = .now) {
        self.name = name
        self.icon = icon
        self.colorIndex = colorIndex
        self.createdAt = createdAt
        self.targetPerDay = max(1, targetPerDay)
        self.weekdays = weekdays
        self.isArchived = false
        self.sortOrder = sortOrder
    }
}

@Model
final class HabitEntry {
    var day: Date
    var count: Int
    var habit: Habit?

    init(day: Date, count: Int) {
        self.day = day
        self.count = count
    }
}

// MARK: - Goals

@Model
final class Goal {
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
    @Relationship(deleteRule: .cascade, inverse: \Milestone.goal)
    var milestones: [Milestone] = []

    init(title: String, icon: String, colorIndex: Int, deadline: Date? = nil, usesMilestones: Bool,
         target: Double = 1, current: Double = 0, unit: String = "", note: String = "") {
        self.title = title
        self.icon = icon
        self.colorIndex = colorIndex
        self.createdAt = .now
        self.deadline = deadline
        self.usesMilestones = usesMilestones
        self.target = target
        self.current = current
        self.unit = unit
        self.completedAt = nil
        self.note = note
    }
}

@Model
final class Milestone {
    var title: String
    var isDone: Bool
    var order: Int
    var goal: Goal?

    init(title: String, order: Int, isDone: Bool = false) {
        self.title = title
        self.order = order
        self.isDone = isDone
    }
}

// MARK: - Journal

@Model
final class JournalEntry {
    var day: Date
    var mood: Int
    var energy: Int
    var sleepHours: Double
    var tags: [String]
    var text: String

    init(day: Date, mood: Int = 3, energy: Int = 3, sleepHours: Double = 7, tags: [String] = [], text: String = "") {
        self.day = day
        self.mood = mood
        self.energy = energy
        self.sleepHours = sleepHours
        self.tags = tags
        self.text = text
    }
}

// MARK: - AI reviews

@Model
final class WeeklyReview {
    var createdAt: Date
    var periodStart: Date
    var title: String
    var summary: String
    var wins: [String]
    var watchouts: [String]
    var suggestions: [String]

    init(periodStart: Date, title: String, summary: String, wins: [String], watchouts: [String], suggestions: [String]) {
        self.createdAt = .now
        self.periodStart = periodStart
        self.title = title
        self.summary = summary
        self.wins = wins
        self.watchouts = watchouts
        self.suggestions = suggestions
    }
}

let allModelTypes: [any PersistentModel.Type] = [
    BudgetCategory.self, MoneyTransaction.self, RecurringRule.self,
    Habit.self, HabitEntry.self,
    Goal.self, Milestone.self,
    JournalEntry.self, WeeklyReview.self,
]
