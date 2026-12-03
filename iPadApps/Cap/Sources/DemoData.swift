import Foundation
import SwiftData

/// Example data so the app is alive on first launch (can be erased in Settings).
enum DemoData {
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    static let defaultCategories: [(String, String, Int, Bool, Double)] = [
        ("Courses", "cart.fill", 1, false, 350),
        ("Restaurants", "fork.knife", 2, false, 150),
        ("Logement", "house.fill", 0, false, 900),
        ("Transports", "tram.fill", 5, false, 80),
        ("Loisirs", "gamecontroller.fill", 4, false, 100),
        ("Abonnements", "tv.fill", 7, false, 50),
        ("Santé", "cross.case.fill", 6, false, 40),
        ("Shopping", "tshirt.fill", 3, false, 120),
        ("Divers", "ellipsis.circle.fill", 10, false, 60),
        ("Salaire", "briefcase.fill", 1, true, 0),
        ("Autres revenus", "banknote.fill", 9, true, 0),
    ]

    @discardableResult
    static func loadDefaultCategories(into context: ModelContext) -> [String: BudgetCategory] {
        var map: [String: BudgetCategory] = [:]
        let existing = (try? context.fetch(FetchDescriptor<BudgetCategory>())) ?? []
        for category in existing { map[category.name] = category }
        for (index, item) in defaultCategories.enumerated() where map[item.0] == nil {
            let category = BudgetCategory(name: item.0, icon: item.1, colorIndex: item.2, isIncome: item.3,
                                          monthlyBudget: item.4, sortOrder: index)
            context.insert(category)
            map[item.0] = category
        }
        try? context.save()
        return map
    }

    static func load(into context: ModelContext) {
        var rng = SeededGenerator(state: 42)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let categories = loadDefaultCategories(into: context)

        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: -offset, to: today) ?? today
        }

        // Recurring income and bills, two months back.
        let twoMonthsAgo = calendar.startOfMonth(for: calendar.date(byAdding: .month, value: -2, to: today) ?? today)
        let rules = [
            RecurringRule(title: "Salaire", amount: 2450, isIncome: true, dayOfMonth: 28, categoryName: "Salaire", startDate: twoMonthsAgo),
            RecurringRule(title: "Loyer", amount: 850, isIncome: false, dayOfMonth: 5, categoryName: "Logement", startDate: twoMonthsAgo),
            RecurringRule(title: "Forfait mobile", amount: 15.99, isIncome: false, dayOfMonth: 12, categoryName: "Abonnements", startDate: twoMonthsAgo),
            RecurringRule(title: "Musique en streaming", amount: 10.99, isIncome: false, dayOfMonth: 18, categoryName: "Abonnements", startDate: twoMonthsAgo),
            RecurringRule(title: "Abonnement transports", amount: 75, isIncome: false, dayOfMonth: 1, categoryName: "Transports", startDate: twoMonthsAgo),
        ]
        for rule in rules { context.insert(rule) }

        // Everyday spending over the last 60 days.
        let spending: [(String, ClosedRange<Double>, Double, [String])] = [
            ("Courses", 18...85, 0.45, ["Supermarché", "Marché", "Boulangerie", "Épicerie"]),
            ("Restaurants", 9...42, 0.25, ["Déjeuner", "Café", "Dîner entre amis", "Pizza"]),
            ("Loisirs", 8...45, 0.10, ["Cinéma", "Concert", "Livre", "Escape game"]),
            ("Shopping", 15...90, 0.06, ["Vêtements", "Chaussures", "Déco"]),
            ("Santé", 8...30, 0.04, ["Pharmacie", "Médecin"]),
            ("Divers", 5...30, 0.06, ["Cadeau", "Papeterie", "Pressing"]),
        ]
        for offset in 0..<60 {
            for (name, range, probability, notes) in spending where Double.random(in: 0...1, using: &rng) < probability {
                let amount = (Double.random(in: range, using: &rng) * 100).rounded() / 100
                let note = notes[Int.random(in: 0..<notes.count, using: &rng)]
                let hour = Int.random(in: 8...21, using: &rng)
                let date = calendar.date(byAdding: .hour, value: hour, to: day(offset)) ?? day(offset)
                let transaction = MoneyTransaction(amount: amount, isIncome: false, date: date, note: note)
                context.insert(transaction)
                transaction.category = categories[name]
            }
        }
        let bonus = MoneyTransaction(amount: 120, isIncome: true, date: day(9), note: "Vente d'un vélo")
        context.insert(bonus)
        bonus.category = categories["Autres revenus"]

        // Habits with 45 days of history.
        let habitSpecs: [(String, String, Int, Int, [Int], Double)] = [
            ("Boire de l'eau", "drop.fill", 5, 6, [], 0.7),
            ("Sport", "figure.run", 2, 1, [2, 4, 6], 0.75),
            ("Lire 20 minutes", "book.fill", 4, 1, [], 0.6),
            ("Méditer", "brain.head.profile", 7, 1, [], 0.5),
            ("Pas d'écran après 22 h", "iphone.slash", 0, 1, [1, 2, 3, 4, 5], 0.55),
        ]
        var habits: [Habit] = []
        for (index, spec) in habitSpecs.enumerated() {
            let habit = Habit(name: spec.0, icon: spec.1, colorIndex: spec.2, targetPerDay: spec.3,
                              weekdays: spec.4, sortOrder: index, createdAt: day(45))
            context.insert(habit)
            habits.append(habit)
            for offset in 1...45 where habit.isScheduled(on: day(offset)) {
                let roll = Double.random(in: 0...1, using: &rng)
                guard roll < spec.5 + 0.15 else { continue }
                let count = roll < spec.5 ? spec.3 : max(1, spec.3 / 2)
                let entry = HabitEntry(day: day(offset), count: count)
                context.insert(entry)
                entry.habit = habit
            }
        }
        if let water = habits.first {
            let entry = HabitEntry(day: today, count: 3)
            context.insert(entry)
            entry.habit = water
        }

        // Goals.
        let savings = Goal(title: "Fonds d'urgence", icon: "banknote.fill", colorIndex: 1,
                           deadline: calendar.date(byAdding: .month, value: 5, to: today),
                           usesMilestones: false, target: 3000, current: 1350, unit: "€",
                           note: "Trois mois de dépenses de côté.")
        context.insert(savings)
        let books = Goal(title: "Lire 12 livres cette année", icon: "book.closed.fill", colorIndex: 4,
                         deadline: calendar.date(from: DateComponents(year: calendar.component(.year, from: today), month: 12, day: 31)),
                         usesMilestones: false, target: 12, current: 9, unit: "livres")
        context.insert(books)
        let trip = Goal(title: "Voyage au Japon", icon: "airplane", colorIndex: 3,
                        deadline: calendar.date(byAdding: .month, value: 8, to: today), usesMilestones: true)
        context.insert(trip)
        for (order, item) in [("Choisir les dates", true), ("Réserver les vols", true), ("Faire le passeport", false),
                              ("Réserver les hébergements", false), ("Apprendre les bases du japonais", false)].enumerated() {
            let milestone = Milestone(title: item.0, order: order, isDone: item.1)
            context.insert(milestone)
            milestone.goal = trip
        }
        let run = Goal(title: "Courir un 10 km", icon: "figure.run", colorIndex: 6,
                       deadline: calendar.date(byAdding: .month, value: 3, to: today), usesMilestones: true)
        context.insert(run)
        for (order, item) in [("Courir 3 km sans s'arrêter", true), ("Courir 5 km", true), ("Courir 7 km", false), ("Courir 10 km", false)].enumerated() {
            let milestone = Milestone(title: item.0, order: order, isDone: item.1)
            context.insert(milestone)
            milestone.goal = run
        }

        // Journal: 30 days of mood, energy and sleep.
        let notes = ["Bonne journée au travail.", "Fatigué, réunion interminable.", "Super séance de sport !",
                     "Soirée tranquille avec un bon livre.", "Dîner chez des amis, très sympa.", "Journée chargée mais productive.",
                     "Un peu stressé par les échéances.", "Balade en forêt, ça fait du bien.", "", ""]
        for offset in 1...30 {
            let sportDone = habits.count > 1 && habits[1].isDone(on: day(offset))
            let base = 3 + (sportDone ? 1 : 0) + Int.random(in: -1...1, using: &rng)
            let mood = min(5, max(1, base))
            var tags: [String] = []
            if sportDone { tags.append("Sport") }
            for tag in ["Travail", "Amis", "Lecture", "Écrans", "Stress", "Nature"] where Double.random(in: 0...1, using: &rng) < 0.25 {
                tags.append(tag)
            }
            let entry = JournalEntry(day: day(offset), mood: mood,
                                     energy: min(5, max(1, mood + Int.random(in: -1...1, using: &rng))),
                                     sleepHours: (Double.random(in: 5.5...8.5, using: &rng) * 2).rounded() / 2,
                                     tags: tags,
                                     text: notes[Int.random(in: 0..<notes.count, using: &rng)])
            context.insert(entry)
        }

        try? context.save()
        RecurringEngine.generateDue(context: context)
    }

    static func eraseAll(in context: ModelContext) {
        try? context.delete(model: MoneyTransaction.self)
        try? context.delete(model: RecurringRule.self)
        try? context.delete(model: HabitEntry.self)
        try? context.delete(model: Habit.self)
        try? context.delete(model: Milestone.self)
        try? context.delete(model: Goal.self)
        try? context.delete(model: JournalEntry.self)
        try? context.delete(model: WeeklyReview.self)
        try? context.delete(model: BudgetCategory.self)
        try? context.save()
    }
}
