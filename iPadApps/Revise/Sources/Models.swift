import Foundation
import SwiftData
import SwiftUI

@Model
final class Deck {
    var name: String
    var colorIndex: Int
    var createdAt: Date
    var sourceNote: String
    @Relationship(deleteRule: .cascade, inverse: \Card.deck)
    var cards: [Card] = []

    init(name: String, colorIndex: Int = 0, sourceNote: String = "") {
        self.name = name
        self.colorIndex = colorIndex
        self.createdAt = .now
        self.sourceNote = sourceNote
    }
}

@Model
final class Card {
    var question: String
    var answer: String
    var createdAt: Date
    var ease: Double
    var intervalDays: Int
    var repetitions: Int
    var lapses: Int
    var due: Date
    var lastReviewed: Date?
    var deck: Deck?

    init(question: String, answer: String) {
        self.question = question
        self.answer = answer
        self.createdAt = .now
        self.ease = 2.5
        self.intervalDays = 0
        self.repetitions = 0
        self.lapses = 0
        self.due = .now
        self.lastReviewed = nil
    }
}

@Model
final class ReviewLog {
    var date: Date
    var grade: Int
    var deckName: String

    init(grade: Int, deckName: String, date: Date = .now) {
        self.grade = grade
        self.deckName = deckName
        self.date = date
    }
}

enum CardState: String, CaseIterable {
    case new = "Nouvelles"
    case learning = "En cours"
    case mature = "Maîtrisées"

    var color: Color {
        switch self {
        case .new: return .blue
        case .learning: return .orange
        case .mature: return .green
        }
    }
}

extension Card {
    var isNew: Bool { lastReviewed == nil }

    var isDue: Bool { !isNew && due <= .now }

    var state: CardState {
        if isNew { return .new }
        return intervalDays >= 21 ? .mature : .learning
    }

    var scheduleState: ScheduleState {
        ScheduleState(ease: ease, intervalDays: intervalDays, repetitions: repetitions, lapses: lapses)
    }

    func apply(_ state: ScheduleState, due: Date) {
        ease = state.ease
        intervalDays = state.intervalDays
        repetitions = state.repetitions
        lapses = state.lapses
        self.due = due
        lastReviewed = .now
    }
}

extension Deck {
    static let palette: [Color] = [.orange, .pink, .purple, .blue, .teal, .green, .indigo, .red]

    var color: Color { Deck.palette[abs(colorIndex) % Deck.palette.count] }

    var dueCards: [Card] {
        cards.filter(\.isDue).sorted { $0.due < $1.due }
    }

    var newCards: [Card] {
        cards.filter(\.isNew).sorted { $0.createdAt < $1.createdAt }
    }

    func reviewQueue(newLimit: Int = 20) -> [Card] {
        dueCards + Array(newCards.prefix(newLimit))
    }

    func count(_ state: CardState) -> Int {
        cards.filter { $0.state == state }.count
    }
}

/// Cards to study now, across several decks.
func reviewQueue(for cards: [Card], newLimit: Int = 20) -> [Card] {
    let due = cards.filter(\.isDue).sorted { $0.due < $1.due }
    let fresh = cards.filter(\.isNew).sorted { $0.createdAt < $1.createdAt }
    return due + Array(fresh.prefix(newLimit))
}
