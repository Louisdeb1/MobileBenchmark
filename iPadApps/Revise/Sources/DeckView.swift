import SwiftData
import SwiftUI

struct DeckView: View {
    @Environment(\.modelContext) private var context
    @Bindable var deck: Deck
    var onReview: ([Card]) -> Void
    var onGenerate: () -> Void

    @State private var search = ""
    @State private var editingCard: Card?
    @State private var addingCard = false
    @State private var renaming = false
    @State private var newName = ""

    private var filteredCards: [Card] {
        let sorted = deck.cards.sorted { $0.createdAt > $1.createdAt }
        guard !search.isEmpty else { return sorted }
        return sorted.filter {
            $0.question.localizedCaseInsensitiveContains(search) || $0.answer.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        List {
            Section {
                header
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section("Cartes (\(deck.cards.count))") {
                if deck.cards.isEmpty {
                    ContentUnavailableView {
                        Label("Paquet vide", systemImage: "rectangle.stack")
                    } description: {
                        Text("Générez des cartes avec l'IA ou ajoutez-les à la main.")
                    }
                }
                ForEach(filteredCards) { card in
                    Button {
                        editingCard = card
                    } label: {
                        CardRow(card: card)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) {
                            context.delete(card)
                            try? context.save()
                        } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Rechercher dans les cartes")
        .navigationTitle(deck.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button(action: onGenerate) {
                        Label("Générer avec l'IA", systemImage: "sparkles")
                    }
                    Button {
                        addingCard = true
                    } label: {
                        Label("Ajouter une carte", systemImage: "plus")
                    }
                    Divider()
                    Button {
                        newName = deck.name
                        renaming = true
                    } label: {
                        Label("Renommer le paquet", systemImage: "pencil")
                    }
                    Menu("Couleur") {
                        ForEach(Deck.palette.indices, id: \.self) { index in
                            Button {
                                deck.colorIndex = index
                            } label: {
                                Label(colorName(index), systemImage: deck.colorIndex == index ? "checkmark.circle.fill" : "circle.fill")
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $editingCard) { card in
            CardEditorSheet(title: "Modifier la carte", question: card.question, answer: card.answer) { question, answer in
                card.question = question
                card.answer = answer
                try? context.save()
            }
        }
        .sheet(isPresented: $addingCard) {
            CardEditorSheet(title: "Nouvelle carte", question: "", answer: "") { question, answer in
                let card = Card(question: question, answer: answer)
                context.insert(card)
                card.deck = deck
                try? context.save()
            }
        }
        .alert("Renommer le paquet", isPresented: $renaming) {
            TextField("Nom", text: $newName)
            Button("Renommer") {
                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { deck.name = trimmed }
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !deck.sourceNote.isEmpty {
                Label(deck.sourceNote, systemImage: "doc.text")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                StatTile(title: "À réviser", value: "\(deck.reviewQueue().count)", symbol: "clock.fill", color: .orange)
                StatTile(title: CardState.new.rawValue, value: "\(deck.count(.new))", symbol: "sparkle", color: CardState.new.color)
                StatTile(title: CardState.learning.rawValue, value: "\(deck.count(.learning))", symbol: "arrow.triangle.2.circlepath", color: CardState.learning.color)
                StatTile(title: CardState.mature.rawValue, value: "\(deck.count(.mature))", symbol: "star.fill", color: CardState.mature.color)
            }
            HStack(spacing: 12) {
                let queue = deck.reviewQueue()
                Button {
                    onReview(queue)
                } label: {
                    Label(queue.isEmpty ? "Rien à réviser" : "Réviser \(queue.count) cartes", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(deck.color)
                .disabled(queue.isEmpty)

                Button {
                    onReview(deck.cards.shuffled())
                } label: {
                    Label("Tout réviser", systemImage: "shuffle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(deck.cards.isEmpty)

                Button(action: onGenerate) {
                    Label("Générer", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(.vertical, 8)
    }

    private func colorName(_ index: Int) -> String {
        ["Orange", "Rose", "Violet", "Bleu", "Turquoise", "Vert", "Indigo", "Rouge"][index % 8]
    }
}

struct CardRow: View {
    let card: Card

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(card.state.color)
                .frame(width: 8, height: 8)
                .padding(.top, 7)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.question).font(.body.weight(.medium))
                Text(card.answer).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(card.state.rawValue).font(.caption.weight(.semibold)).foregroundStyle(card.state.color)
                if !card.isNew {
                    Text(card.due.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct CardEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @State var question: String
    @State var answer: String
    var onSave: (String, String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Question") {
                    TextField("Question", text: $question, axis: .vertical)
                        .lineLimit(2...8)
                }
                Section("Réponse") {
                    TextField("Réponse", text: $answer, axis: .vertical)
                        .lineLimit(2...10)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        onSave(question.trimmingCharacters(in: .whitespacesAndNewlines),
                               answer.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty
                              || answer.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
