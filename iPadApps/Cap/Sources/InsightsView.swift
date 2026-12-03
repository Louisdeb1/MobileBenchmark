import FoundationModels
import SwiftData
import SwiftUI

// MARK: - Apple Intelligence

enum AIStatus: Equatable {
    case available, notEnabled, notEligible, notReady, unknown

    static var current: AIStatus {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled: return .notEnabled
            case .deviceNotEligible: return .notEligible
            case .modelNotReady: return .notReady
            @unknown default: return .unknown
            }
        @unknown default:
            return .unknown
        }
    }

    var message: String {
        switch self {
        case .available: return "Apple Intelligence est prête. L'analyse se fait entièrement sur l'iPad."
        case .notEnabled: return "Activez Apple Intelligence dans Réglages › Apple Intelligence et Siri."
        case .notEligible: return "Cet appareil ne prend pas en charge Apple Intelligence."
        case .notReady: return "Le modèle est en cours de téléchargement, réessayez dans quelques minutes."
        case .unknown: return "Apple Intelligence n'est pas disponible pour le moment."
        }
    }
}

@Generable
struct WeeklyInsight {
    @Guide(description: "Titre court, positif et personnel pour résumer la période (6 mots maximum)")
    var title: String
    @Guide(description: "Résumé de la période en 2 ou 3 phrases, chaleureux et factuel, avec des chiffres")
    var summary: String
    @Guide(description: "Deux ou trois réussites concrètes, chacune en une phrase")
    var wins: [String]
    @Guide(description: "Un à trois points de vigilance, formulés avec bienveillance, chacun en une phrase")
    var watchouts: [String]
    @Guide(description: "Trois suggestions concrètes et réalisables pour la semaine prochaine, chacune en une phrase")
    var suggestions: [String]
}

/// Plain-text summary of the user's data, given to the on-device model.
enum LifeSnapshot {
    static func build(days: Int, transactions: [MoneyTransaction], categories: [BudgetCategory],
                      habits: [Habit], goals: [Goal], journal: [JournalEntry]) -> String {
        let calendar = Calendar.current
        let end = Date.now
        let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -(days - 1), to: end) ?? end)
        var lines: [String] = []
        lines.append("Période : du \(start.formatted(date: .long, time: .omitted)) au \(end.formatted(date: .long, time: .omitted)) (\(days) jours).")

        // Budget
        let period = transactions.filter { $0.date >= start && $0.date <= end }
        let spent = BudgetMath.spent(period)
        let earned = BudgetMath.earned(period)
        let monthSpent = BudgetMath.spent(BudgetMath.transactions(transactions, inMonthOf: end))
        let monthBudget = BudgetMath.totalBudget(categories)
        lines.append("")
        lines.append("BUDGET")
        lines.append("- Dépenses sur la période : \(Money.format(spent, decimals: false)) ; revenus : \(Money.format(earned, decimals: false)).")
        if monthBudget > 0 {
            let day = calendar.component(.day, from: end)
            let daysInMonth = calendar.daysInMonth(for: end)
            lines.append("- Mois en cours : \(Money.format(monthSpent, decimals: false)) dépensés sur un budget de \(Money.format(monthBudget, decimals: false)) (jour \(day) sur \(daysInMonth)).")
        }
        var byCategory: [String: Double] = [:]
        for transaction in period where !transaction.isIncome {
            byCategory[transaction.category?.name ?? "Sans catégorie", default: 0] += transaction.amount
        }
        let top = byCategory.sorted { $0.value > $1.value }.prefix(6)
            .map { "\($0.key) \(Money.format($0.value, decimals: false))" }
        if !top.isEmpty { lines.append("- Principales catégories : \(top.joined(separator: ", ")).") }
        for category in categories where !category.isIncome && category.monthlyBudget > 0 {
            let used = BudgetMath.transactions(transactions, inMonthOf: end)
                .filter { $0.category?.name == category.name && !$0.isIncome }
                .reduce(0) { $0 + $1.amount }
            if used > category.monthlyBudget {
                lines.append("- Budget dépassé ce mois-ci : \(category.name) (\(Money.format(used, decimals: false)) pour \(Money.format(category.monthlyBudget, decimals: false))).")
            }
        }

        // Habits
        let activeHabits = habits.filter { !$0.isArchived }
        if !activeHabits.isEmpty {
            lines.append("")
            lines.append("HABITUDES (jours réussis / jours prévus)")
            for habit in activeHabits {
                var planned = 0
                var done = 0
                for offset in 0..<days {
                    guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: end)),
                          day >= calendar.startOfDay(for: habit.createdAt) else { continue }
                    if habit.isScheduled(on: day) {
                        planned += 1
                        if habit.isDone(on: day) { done += 1 }
                    }
                }
                lines.append("- \(habit.name) : \(done)/\(planned), série actuelle \(habit.currentStreak) j, record \(habit.bestStreak) j.")
            }
        }

        // Mood
        let entries = journal.filter { $0.day >= start }
        lines.append("")
        lines.append("HUMEUR")
        if entries.isEmpty {
            lines.append("- Aucune entrée de journal sur la période.")
        } else {
            let mood = entries.map(\.mood).average
            let energy = entries.map(\.energy).average
            let sleep = entries.map(\.sleepHours).reduce(0, +) / Double(entries.count)
            lines.append(String(format: "- %d entrées. Humeur moyenne %.1f/5, énergie %.1f/5, sommeil moyen %.1f h.", entries.count, mood, energy, sleep))
            let tags = Dictionary(grouping: entries.flatMap(\.tags), by: { $0 }).mapValues(\.count)
                .sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) (\($0.value))" }
            if !tags.isEmpty { lines.append("- Étiquettes fréquentes : \(tags.joined(separator: ", ")).") }
            let notes = entries.filter { !$0.text.isEmpty }.prefix(5)
                .map { "« \($0.text.prefix(120)) » (humeur \($0.mood)/5)" }
            if !notes.isEmpty { lines.append("- Notes : \(notes.joined(separator: " ; "))") }
        }

        // Goals
        if !goals.isEmpty {
            lines.append("")
            lines.append("OBJECTIFS")
            for goal in goals.prefix(8) {
                var line = "- \(goal.title) : \(Int((goal.progress * 100).rounded())) % (\(goal.progressText))"
                if let deadline = goal.deadlineText { line += ", \(deadline.lowercased())" }
                lines.append(line + ".")
            }
        }

        let text = lines.joined(separator: "\n")
        return String(text.prefix(5000))
    }
}

enum Coach {
    static let instructions = """
    Tu es Cap, un coach de vie bienveillant, concret et honnête. Tu réponds toujours en français, \
    en tutoyant l'utilisateur. Tu t'appuies uniquement sur les données fournies, tu cites des chiffres \
    précis et tu ne donnes jamais de conseil médical ou financier risqué.
    """

    static func weeklyReview(snapshot: String) async throws -> WeeklyInsight {
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: """
        Voici mes données des 7 derniers jours. Fais le bilan de ma semaine.

        \(snapshot)
        """, generating: WeeklyInsight.self)
        return response.content
    }

    static func describe(_ error: Error) -> String {
        if let generationError = error as? LanguageModelSession.GenerationError {
            switch generationError {
            case .exceededContextWindowSize:
                return "La conversation est devenue trop longue. Elle a été remise à zéro : reposez votre question."
            case .guardrailViolation:
                return "Cette demande a été bloquée par les filtres de sécurité d'Apple Intelligence."
            case .assetsUnavailable:
                return "Le modèle n'est pas encore prêt sur cet appareil."
            case .unsupportedLanguageOrLocale:
                return "Cette langue n'est pas prise en charge."
            default:
                return generationError.localizedDescription
            }
        }
        return error.localizedDescription
    }
}

// MARK: - Screen

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let fromUser: Bool
    let text: String
}

struct InsightsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WeeklyReview.createdAt, order: .reverse) private var reviews: [WeeklyReview]
    @Query private var transactions: [MoneyTransaction]
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @Query(sort: \Goal.createdAt) private var goals: [Goal]
    @Query(sort: \JournalEntry.day, order: .reverse) private var journal: [JournalEntry]

    @State private var status = AIStatus.current
    @State private var generating = false
    @State private var errorMessage: String?
    @State private var messages: [ChatMessage] = []
    @State private var question = ""
    @State private var answering = false
    @State private var chatSession: LanguageModelSession?
    @State private var showSnapshot = false

    private let suggestions = [
        "Où est-ce que je dépense le plus ?",
        "Quelle habitude me réussit le mieux ?",
        "Comment améliorer mon humeur ?",
        "Suis-je dans les temps pour mes objectifs ?",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if status != .available {
                    Panel(title: "Apple Intelligence indisponible", symbol: "exclamationmark.triangle.fill", tint: .orange) {
                        Text(status.message).foregroundStyle(.secondary)
                    }
                }
                HStack(alignment: .top, spacing: 18) {
                    reviewPanel
                    chatPanel
                }
                if reviews.count > 1 {
                    Text("Bilans précédents").font(.title2.bold())
                    ForEach(reviews.dropFirst()) { review in
                        DisclosureGroup {
                            ReviewContent(review: review)
                                .padding(.top, 8)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(review.title).font(.headline)
                                Text("Semaine du \(review.periodStart.formatted(date: .long, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(16)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(26)
        }
        .navigationTitle("Bilans IA")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showSnapshot = true
                } label: {
                    Label("Données envoyées au modèle", systemImage: "doc.text.magnifyingglass")
                }
            }
        }
        .sheet(isPresented: $showSnapshot) {
            NavigationStack {
                ScrollView {
                    Text(snapshot(days: 7))
                        .font(.callout.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Ce que voit l'IA")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("OK") { showSnapshot = false } }
                }
            }
        }
        .onAppear { status = AIStatus.current }
    }

    private func snapshot(days: Int) -> String {
        LifeSnapshot.build(days: days, transactions: transactions, categories: categories,
                           habits: habits, goals: goals, journal: journal)
    }

    // MARK: Weekly review

    private var reviewPanel: some View {
        Panel(title: "Bilan de la semaine", symbol: "sparkles", tint: .purple) {
            if let review = reviews.first {
                ReviewContent(review: review)
            } else {
                EmptyPanelText(text: "Cap analyse vos 7 derniers jours (budget, habitudes, humeur, objectifs) et vous propose des pistes concrètes. Rien ne quitte votre iPad.")
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Button {
                generateReview()
            } label: {
                HStack {
                    if generating { ProgressView().tint(.white) }
                    Text(generating ? "Analyse en cours…" : (reviews.isEmpty ? "Générer mon bilan" : "Nouveau bilan"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
            .controlSize(.large)
            .disabled(generating || status != .available)
        }
        .frame(maxWidth: .infinity)
    }

    private func generateReview() {
        generating = true
        errorMessage = nil
        let data = snapshot(days: 7)
        let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: .now)) ?? .now
        Task {
            do {
                let insight = try await Coach.weeklyReview(snapshot: data)
                let review = WeeklyReview(periodStart: start, title: insight.title, summary: insight.summary,
                                          wins: insight.wins, watchouts: insight.watchouts, suggestions: insight.suggestions)
                context.insert(review)
                try? context.save()
            } catch {
                errorMessage = Coach.describe(error)
            }
            generating = false
        }
    }

    // MARK: Chat

    private var chatPanel: some View {
        Panel(title: "Demander à Cap", symbol: "bubble.left.and.bubble.right.fill", tint: .blue) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if messages.isEmpty {
                            Text("Posez une question sur vos 30 derniers jours :")
                                .font(.subheadline).foregroundStyle(.secondary)
                            ForEach(suggestions, id: \.self) { suggestion in
                                Button(suggestion) { send(suggestion) }
                                    .buttonStyle(.bordered)
                                    .font(.subheadline)
                                    .disabled(status != .available || answering)
                            }
                        }
                        ForEach(messages) { message in
                            HStack {
                                if message.fromUser { Spacer(minLength: 40) }
                                Text(message.text)
                                    .padding(12)
                                    .background(message.fromUser ? Color.blue : Color.secondary.opacity(0.12),
                                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .foregroundStyle(message.fromUser ? Color.white : Color.primary)
                                    .textSelection(.enabled)
                                if !message.fromUser { Spacer(minLength: 40) }
                            }
                            .id(message.id)
                        }
                        if answering {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Cap réfléchit…").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 260, maxHeight: 420)
                .onChange(of: messages) { _, newValue in
                    if let last = newValue.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            HStack {
                TextField("Votre question…", text: $question, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { send(question) }
                Button {
                    send(question)
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title)
                }
                .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty || answering || status != .available)
                if !messages.isEmpty {
                    Button {
                        messages = []
                        chatSession = nil
                    } label: {
                        Image(systemName: "arrow.counterclockwise.circle").font(.title)
                    }
                    .help("Nouvelle conversation")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !answering else { return }
        question = ""
        messages.append(ChatMessage(fromUser: true, text: trimmed))
        answering = true
        let session = chatSession ?? LanguageModelSession(instructions: Coach.instructions + """

        Voici les données de l'utilisateur sur les 30 derniers jours :
        \(snapshot(days: 30))
        """)
        chatSession = session
        Task {
            do {
                let response = try await session.respond(to: trimmed)
                messages.append(ChatMessage(fromUser: false, text: response.content))
            } catch {
                chatSession = nil
                messages.append(ChatMessage(fromUser: false, text: Coach.describe(error)))
            }
            answering = false
        }
    }
}

struct ReviewContent: View {
    let review: WeeklyReview

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(review.title).font(.title3.bold())
            Text(review.summary)
            list("Réussites", review.wins, "checkmark.circle.fill", .green)
            list("Points de vigilance", review.watchouts, "exclamationmark.circle.fill", .orange)
            list("Pour la semaine prochaine", review.suggestions, "arrow.right.circle.fill", .blue)
            Text("Généré le \(review.createdAt.formatted(date: .long, time: .shortened)) par Apple Intelligence")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func list(_ title: String, _ items: [String], _ symbol: String, _ color: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(items, id: \.self) { item in
                    Label {
                        Text(item)
                    } icon: {
                        Image(systemName: symbol).foregroundStyle(color)
                    }
                    .font(.subheadline)
                }
            }
        }
    }
}
