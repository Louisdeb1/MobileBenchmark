import SwiftData
import SwiftUI

struct TodayView: View {
    @Query(sort: \Deck.createdAt) private var decks: [Deck]
    @Query private var cards: [Card]
    @Query(sort: \ReviewLog.date, order: .reverse) private var logs: [ReviewLog]

    var onReview: (String, [Card]) -> Void
    var onGenerate: () -> Void
    var onOpenDeck: (Deck) -> Void

    @State private var aiStatus = AIStatus.current

    private var queue: [Card] { reviewQueue(for: cards) }

    private var reviewedToday: Int {
        let start = Calendar.current.startOfDay(for: .now)
        return logs.prefix { $0.date >= start }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(greeting).font(.largeTitle.bold())
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], spacing: 14) {
                    StatTile(title: "À réviser", value: "\(queue.count)", symbol: "clock.fill", color: .orange)
                    StatTile(title: "Faites aujourd'hui", value: "\(reviewedToday)", symbol: "checkmark.circle.fill", color: .green)
                    StatTile(title: "Jours d'affilée", value: "\(StudyStats.streak(logs: logs))", symbol: "flame.fill", color: .red)
                    StatTile(title: "Cartes maîtrisées", value: "\(cards.filter { $0.state == .mature }.count)", symbol: "star.fill", color: .yellow)
                }

                reviewCallToAction

                AIBanner(status: aiStatus)

                Button(action: onGenerate) {
                    HStack(spacing: 14) {
                        Image(systemName: "sparkles")
                            .font(.title2)
                            .frame(width: 48, height: 48)
                            .background(Color.purple.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.white)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Créer des cartes avec l'IA").font(.headline)
                            Text("À partir d'un PDF, de photos de vos notes, d'un scan ou d'un texte.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)

                if !decks.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Vos paquets").font(.title2.bold())
                        ForEach(decks) { deck in
                            Button {
                                onOpenDeck(deck)
                            } label: {
                                DeckRow(deck: deck)
                                    .padding(14)
                                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Aujourd'hui")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { aiStatus = AIStatus.current }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return "Bonjour"
        case 12..<18: return "Bon après-midi"
        default: return "Bonsoir"
        }
    }

    @ViewBuilder
    private var reviewCallToAction: some View {
        if queue.isEmpty {
            HStack(spacing: 14) {
                Image(systemName: "checkmark.seal.fill").font(.largeTitle).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tout est à jour").font(.title3.bold())
                    Text(cards.isEmpty ? "Créez votre premier paquet pour commencer." : "Revenez demain pour la suite.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)
            .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            Button {
                onReview("Révision du jour", queue)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Réviser maintenant").font(.title2.bold())
                        Text("\(queue.count) cartes · environ \(max(1, queue.count * 8 / 60)) min")
                            .opacity(0.85)
                    }
                    Spacer()
                    Image(systemName: "play.circle.fill").font(.system(size: 44))
                }
                .foregroundStyle(.white)
                .padding(22)
                .background(
                    LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
        }
    }
}

enum StudyStats {
    /// Consecutive days (ending today or yesterday) with at least one review.
    static func streak(logs: [ReviewLog]) -> Int {
        let calendar = Calendar.current
        let days = Set(logs.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: .now)
        if !days.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day), days.contains(yesterday) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}
