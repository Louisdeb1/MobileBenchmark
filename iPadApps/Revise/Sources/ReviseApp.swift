import SwiftData
import SwiftUI

@main
struct ReviseApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [Deck.self, Card.self, ReviewLog.self])
    }
}

enum SidebarItem: Hashable {
    case today
    case stats
    case deck(PersistentIdentifier)
}

struct ReviewRequest: Identifiable {
    let id = UUID()
    let title: String
    let cards: [Card]
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Deck.createdAt) private var decks: [Deck]
    @State private var selection: SidebarItem? = .today
    @State private var showGenerator = false
    @State private var generatorDeck: Deck?
    @State private var review: ReviewRequest?
    @State private var showNewDeck = false
    @State private var newDeckName = ""
    @AppStorage("didSeedExample") private var didSeedExample = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label("Aujourd'hui", systemImage: "sun.max.fill")
                    .tag(SidebarItem.today)
                Label("Statistiques", systemImage: "chart.bar.fill")
                    .tag(SidebarItem.stats)

                Section("Paquets") {
                    ForEach(decks) { deck in
                        DeckRow(deck: deck)
                            .tag(SidebarItem.deck(deck.persistentModelID))
                            .contextMenu {
                                Button(role: .destructive) {
                                    delete(deck)
                                } label: {
                                    Label("Supprimer le paquet", systemImage: "trash")
                                }
                            }
                    }
                    .onDelete { offsets in
                        for index in offsets { delete(decks[index]) }
                    }
                }
            }
            .navigationTitle("Révise")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            generatorDeck = nil
                            showGenerator = true
                        } label: {
                            Label("Générer avec l'IA", systemImage: "sparkles")
                        }
                        Button {
                            newDeckName = ""
                            showNewDeck = true
                        } label: {
                            Label("Paquet vide", systemImage: "rectangle.stack.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        } detail: {
            NavigationStack {
                detail
            }
        }
        .sheet(isPresented: $showGenerator) {
            GenerateView(preselectedDeck: generatorDeck) { deck in
                selection = .deck(deck.persistentModelID)
            }
        }
        .fullScreenCover(item: $review) { request in
            ReviewView(title: request.title, cards: request.cards)
        }
        .alert("Nouveau paquet", isPresented: $showNewDeck) {
            TextField("Nom", text: $newDeckName)
            Button("Créer") { createDeck() }
            Button("Annuler", role: .cancel) {}
        }
        .task { seedExampleIfNeeded() }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .stats:
            StatsView()
        case .deck(let id):
            if let deck = decks.first(where: { $0.persistentModelID == id }) {
                DeckView(deck: deck,
                         onReview: { cards in review = ReviewRequest(title: deck.name, cards: cards) },
                         onGenerate: {
                             generatorDeck = deck
                             showGenerator = true
                         })
            } else {
                ContentUnavailableView("Paquet introuvable", systemImage: "rectangle.stack")
            }
        case .today, .none:
            TodayView(onReview: { title, cards in review = ReviewRequest(title: title, cards: cards) },
                      onGenerate: {
                          generatorDeck = nil
                          showGenerator = true
                      },
                      onOpenDeck: { deck in selection = .deck(deck.persistentModelID) })
        }
    }

    private func createDeck() {
        let name = newDeckName.trimmingCharacters(in: .whitespacesAndNewlines)
        let deck = Deck(name: name.isEmpty ? "Nouveau paquet" : name, colorIndex: decks.count)
        context.insert(deck)
        try? context.save()
        selection = .deck(deck.persistentModelID)
    }

    private func delete(_ deck: Deck) {
        if selection == .deck(deck.persistentModelID) { selection = .today }
        context.delete(deck)
        try? context.save()
    }

    private func seedExampleIfNeeded() {
        guard !didSeedExample else { return }
        didSeedExample = true
        guard decks.isEmpty else { return }
        let deck = Deck(name: "Exemple : capitales d'Europe", colorIndex: 3, sourceNote: "Paquet de démonstration")
        context.insert(deck)
        let pairs = [
            ("Quelle est la capitale du Portugal ?", "Lisbonne"),
            ("Quelle est la capitale de la Hongrie ?", "Budapest"),
            ("Quelle est la capitale de la Norvège ?", "Oslo"),
            ("Quelle est la capitale de la Croatie ?", "Zagreb"),
            ("Quelle est la capitale de la Finlande ?", "Helsinki"),
            ("Quelle est la capitale de la Slovénie ?", "Ljubljana"),
            ("Quelle est la capitale de l'Irlande ?", "Dublin"),
            ("Quelle est la capitale de la Roumanie ?", "Bucarest"),
        ]
        for (question, answer) in pairs {
            let card = Card(question: question, answer: answer)
            context.insert(card)
            card.deck = deck
        }
        try? context.save()
    }
}

struct DeckRow: View {
    let deck: Deck

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(deck.color.gradient)
                .frame(width: 28, height: 28)
                .overlay(
                    Image(systemName: "rectangle.stack.fill")
                        .font(.caption)
                        .foregroundStyle(.white)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(deck.name).lineLimit(1)
                Text("\(deck.cards.count) cartes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            let due = deck.reviewQueue().count
            if due > 0 {
                Text("\(due)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(deck.color.opacity(0.2), in: Capsule())
                    .foregroundStyle(deck.color)
            }
        }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(color)
            Text(value)
                .font(.title.weight(.bold).monospacedDigit())
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct AIBanner: View {
    let status: AIStatus

    var body: some View {
        if !status.isAvailable {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(.purple)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Apple Intelligence indisponible").font(.headline)
                    Text(status.message).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color.purple.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
