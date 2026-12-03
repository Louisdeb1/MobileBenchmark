import Foundation
import SwiftUI

enum Grade: Int, CaseIterable, Identifiable {
    case again, hard, good, easy

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .again: return "À revoir"
        case .hard: return "Difficile"
        case .good: return "Bien"
        case .easy: return "Facile"
        }
    }

    var color: Color {
        switch self {
        case .again: return .red
        case .hard: return .orange
        case .good: return .green
        case .easy: return .blue
        }
    }

    var key: KeyEquivalent {
        switch self {
        case .again: return "1"
        case .hard: return "2"
        case .good: return "3"
        case .easy: return "4"
        }
    }
}

struct ScheduleState: Equatable {
    var ease: Double
    var intervalDays: Int
    var repetitions: Int
    var lapses: Int
}

/// Spaced repetition close to SM-2 (the algorithm behind Anki).
enum Scheduler {
    static func next(_ current: ScheduleState, grade: Grade, now: Date = .now) -> (state: ScheduleState, due: Date) {
        var next = current
        switch grade {
        case .again:
            next.repetitions = 0
            next.lapses += current.repetitions > 0 ? 1 : 0
            next.intervalDays = 0
            next.ease = max(1.3, current.ease - 0.2)
            return (next, now.addingTimeInterval(60))

        case .hard, .good, .easy:
            let interval: Int
            if current.repetitions == 0 {
                interval = grade == .easy ? 4 : 1
            } else if current.repetitions == 1 {
                switch grade {
                case .hard: interval = 2
                case .good: interval = 3
                default: interval = 6
                }
            } else {
                let base = Double(max(current.intervalDays, 1))
                let factor: Double
                switch grade {
                case .hard: factor = 1.2
                case .good: factor = current.ease
                default: factor = current.ease * 1.3
                }
                interval = max(current.intervalDays + 1, Int((base * factor).rounded()))
            }
            next.intervalDays = min(interval, 3650)
            next.repetitions = current.repetitions + 1
            if grade == .hard { next.ease = max(1.3, current.ease - 0.15) }
            if grade == .easy { next.ease = current.ease + 0.15 }

            let calendar = Calendar.current
            let start = calendar.startOfDay(for: now)
            let due = calendar.date(byAdding: .day, value: next.intervalDays, to: start) ?? now
            return (next, due)
        }
    }

    /// "1 min", "3 j", "2 mois"… shown under each answer button.
    static func delayLabel(_ current: ScheduleState, grade: Grade) -> String {
        let result = next(current, grade: grade)
        if grade == .again { return "1 min" }
        let days = result.state.intervalDays
        if days < 30 { return "\(days) j" }
        if days < 365 { return "\(Int((Double(days) / 30).rounded())) mois" }
        let years = Double(days) / 365
        return years < 1.95 ? "1 an" : "\(Int(years.rounded())) ans"
    }
}
