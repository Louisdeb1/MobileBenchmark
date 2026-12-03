import SwiftData
import SwiftUI

struct ReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    let title: String
    @State private var queue: [Card]
    @State private var initialCount: Int
    @State private var finished: Set<PersistentIdentifier> = []
    @State private var showingAnswer = false
    @State private var gradeCounts: [Grade: Int] = [:]
    @State private var explanation: String?
    @State private var explaining = false
    @State private var aiStatus = AIStatus.current

    init(title: String, cards: [Card]) {
        self.title = title
        _queue = State(initialValue: cards)
        _initialCount = State(initialValue: cards.count)
    }

    private var progress: Double {
        initialCount == 0 ? 1 : Double(finished.count) / Double(initialCount)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ProgressView(value: progress)
                    .tint(.orange)
                    .padding(.horizontal, 40)

                if let card = queue.first {
                    cardView(card)
                    answerControls(card)
                } else {
                    summary
                }
            }
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Terminer") { finish() }
                        .keyboardShortcut(.escape, modifiers: [])
                }
                ToolbarItem(placement: .primaryAction) {
                    Text("\(finished.count)/\(initialCount)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Card

    private func cardView(_ card: Card) -> some View {
        ZStack {
            face(label: "QUESTION", text: card.question, color: card.deck?.color ?? .orange, detail: nil)
                .opacity(showingAnswer ? 0 : 1)
            face(label: "RÉPONSE", text: card.answer, color: .green, detail: card.question)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(showingAnswer ? 1 : 0)
        }
        .rotation3DEffect(.degrees(showingAnswer ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .animation(.spring(duration: 0.45, bounce: 0.15), value: showingAnswer)
        .frame(maxWidth: 760, maxHeight: 460)
        .padding(.horizontal, 40)
        .onTapGesture { showingAnswer.toggle() }
        .id(card.persistentModelID)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)))
    }

    private func face(label: String, text: String, color: Color, detail: String?) -> some View {
        VStack(spacing: 18) {
            Text(label)
                .font(.caption.weight(.bold))
                .tracking(2)
                .foregroundStyle(color)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            ScrollView {
                Text(text)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            if detail == nil {
                Text("Touchez la carte ou appuyez sur Espace pour voir la réponse")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .strokeBorder(color.opacity(0.35), lineWidth: 2)
        )
        .shadow(color: .black.opacity(0.08), radius: 20, y: 8)
    }

    // MARK: Controls

    @ViewBuilder
    private func answerControls(_ card: Card) -> some View {
        if showingAnswer {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    ForEach(Grade.allCases) { grade in
                        Button {
                            answer(card, grade: grade)
                        } label: {
                            VStack(spacing: 4) {
                                Text(grade.label).font(.headline)
                                Text(Scheduler.delayLabel(card.scheduleState, grade: grade))
                                    .font(.caption.monospacedDigit())
                                    .opacity(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(grade.color)
                        .keyboardShortcut(grade.key, modifiers: [])
                    }
                }
                .frame(maxWidth: 760)

                explanationView(card)
            }
            .padding(.horizontal, 40)
        } else {
            Button {
                showingAnswer = true
            } label: {
                Text("Voir la réponse")
                    .font(.headline)
                    .frame(maxWidth: 360)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.space, modifiers: [])
        }
    }

    @ViewBuilder
    private func explanationView(_ card: Card) -> some View {
        if let explanation {
            ScrollView {
                Text(explanation)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: 760, maxHeight: 160)
            .padding(16)
            .background(Color.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else if aiStatus.isAvailable {
            Button {
                explain(card)
            } label: {
                if explaining {
                    ProgressView()
                } else {
                    Label("Explique-moi", systemImage: "sparkles")
                }
            }
            .buttonStyle(.bordered)
            .tint(.purple)
            .disabled(explaining)
            .keyboardShortcut("e", modifiers: [])
        }
    }

    private var summary: some View {
        VStack(spacing: 20) {
            Image(systemName: "party.popper.fill")
                .font(.system(size: 64))
                .foregroundStyle(.orange)
            Text("Séance terminée !").font(.largeTitle.bold())
            Text("\(finished.count) carte(s) révisée(s)")
                .font(.title3)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                ForEach(Grade.allCases) { grade in
                    VStack {
                        Text("\(gradeCounts[grade, default: 0])").font(.title.bold().monospacedDigit())
                        Text(grade.label).font(.caption)
                    }
                    .frame(width: 110, height: 80)
                    .background(grade.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(grade.color)
                }
            }
            Button("Fermer") { finish() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: [])
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: Actions

    private func answer(_ card: Card, grade: Grade) {
        let result = Scheduler.next(card.scheduleState, grade: grade)
        card.apply(result.state, due: result.due)
        context.insert(ReviewLog(grade: grade.rawValue, deckName: card.deck?.name ?? ""))
        gradeCounts[grade, default: 0] += 1

        withAnimation(.easeInOut(duration: 0.3)) {
            showingAnswer = false
            explanation = nil
            queue.removeFirst()
            if grade == .again {
                queue.insert(card, at: min(3, queue.count))
            } else {
                finished.insert(card.persistentModelID)
            }
        }
        try? context.save()
    }

    private func explain(_ card: Card) {
        explaining = true
        let question = card.question
        let answer = card.answer
        Task {
            do {
                explanation = try await CardGenerator.explain(question: question, answer: answer)
            } catch {
                explanation = CardGenerator.describe(error)
            }
            explaining = false
        }
    }

    private func finish() {
        try? context.save()
        dismiss()
    }
}
