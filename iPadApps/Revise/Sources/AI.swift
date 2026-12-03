import Foundation
import FoundationModels

// MARK: - Availability

enum AIStatus: Equatable {
    case available
    case notEnabled
    case notEligible
    case notReady
    case unknown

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

    var isAvailable: Bool { self == .available }

    var message: String {
        switch self {
        case .available:
            return "Apple Intelligence est prête : la génération se fait entièrement sur l'iPad."
        case .notEnabled:
            return "Activez Apple Intelligence dans Réglages › Apple Intelligence et Siri pour générer des cartes."
        case .notEligible:
            return "Cet appareil ne prend pas en charge Apple Intelligence. Vous pouvez quand même créer des cartes à la main."
        case .notReady:
            return "Le modèle d'Apple Intelligence est en cours de téléchargement. Réessayez dans quelques minutes."
        case .unknown:
            return "Apple Intelligence n'est pas disponible pour le moment."
        }
    }
}

// MARK: - Structured output

@Generable
struct GeneratedFlashcard {
    @Guide(description: "La question (ou le recto). Courte, précise, compréhensible seule. Une seule notion par carte.")
    var question: String

    @Guide(description: "La réponse (ou le verso), exacte et tirée du texte, en une à trois phrases.")
    var answer: String
}

@Generable
struct FlashcardBatch {
    @Guide(description: "Les flashcards qui couvrent les notions les plus importantes de l'extrait.")
    var cards: [GeneratedFlashcard]
}

// MARK: - Options

enum CardStyle: String, CaseIterable, Identifiable {
    case questions, definitions, cloze

    var id: String { rawValue }

    var label: String {
        switch self {
        case .questions: return "Questions"
        case .definitions: return "Définitions"
        case .cloze: return "Textes à trous"
        }
    }

    var instruction: String {
        switch self {
        case .questions:
            return "Chaque carte pose une question ouverte sur une notion clé (fait, cause, date, mécanisme, chiffre) et donne la réponse."
        case .definitions:
            return "Chaque carte a pour question un terme ou un concept important du texte, et pour réponse sa définition claire."
        case .cloze:
            return "Chaque carte reprend une phrase importante du texte dans laquelle un mot ou une expression clé est remplacé par « ____ ». La réponse est le mot manquant, suivi de la phrase complète."
        }
    }
}

enum Density: String, CaseIterable, Identifiable {
    case few, normal, many

    var id: String { rawValue }

    var label: String {
        switch self {
        case .few: return "Essentiel"
        case .normal: return "Normal"
        case .many: return "Détaillé"
        }
    }

    var cardsPerChunk: Int {
        switch self {
        case .few: return 4
        case .normal: return 7
        case .many: return 10
        }
    }
}

// MARK: - Generation

enum CardGenerator {
    private static func instructions(for style: CardStyle) -> String {
        """
        Tu es un professeur qui prépare des flashcards de révision à partir d'extraits de cours.
        \(style.instruction)
        Règles :
        - Rédige les cartes dans la même langue que l'extrait.
        - N'invente rien : tout doit venir de l'extrait.
        - Ne fais jamais référence à « l'extrait », « le texte » ou « le document ».
        - Évite les questions trop vagues ou les doublons.
        """
    }

    static func generate(from text: String, count: Int, style: CardStyle) async throws -> [DraftCard] {
        let session = LanguageModelSession(instructions: instructions(for: style))
        let prompt = """
        Crée \(count) flashcards à partir de l'extrait suivant.

        EXTRAIT :
        \(text)
        """
        do {
            let response = try await session.respond(to: prompt, generating: FlashcardBatch.self)
            return response.content.cards.compactMap { card in
                let question = card.question.trimmingCharacters(in: .whitespacesAndNewlines)
                let answer = card.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !question.isEmpty, !answer.isEmpty else { return nil }
                return DraftCard(question: question, answer: answer)
            }
        } catch let error as LanguageModelSession.GenerationError {
            if case .exceededContextWindowSize = error, text.count > 600 {
                let middle = text.index(text.startIndex, offsetBy: text.count / 2)
                let half = max(2, count / 2)
                let first = try await generate(from: String(text[..<middle]), count: half, style: style)
                let second = try await generate(from: String(text[middle...]), count: half, style: style)
                return first + second
            }
            throw error
        }
    }

    static func explain(question: String, answer: String) async throws -> String {
        let session = LanguageModelSession(instructions: """
        Tu es un professeur bienveillant. Tu expliques simplement et brièvement (5 phrases au maximum), \
        dans la langue de la question, puis tu proposes une astuce pour s'en souvenir.
        """)
        let response = try await session.respond(to: """
        Question : \(question)
        Réponse : \(answer)
        Explique cette réponse.
        """)
        return response.content
    }

    static func describe(_ error: Error) -> String {
        if let generationError = error as? LanguageModelSession.GenerationError {
            switch generationError {
            case .guardrailViolation:
                return "Ce passage a été bloqué par les filtres de sécurité d'Apple Intelligence."
            case .unsupportedLanguageOrLocale:
                return "La langue de ce texte n'est pas prise en charge."
            case .assetsUnavailable:
                return "Le modèle n'est pas encore prêt sur cet appareil."
            case .exceededContextWindowSize:
                return "Le passage est trop long pour le modèle."
            case .rateLimited:
                return "Trop de demandes d'un coup, réessayez dans un instant."
            default:
                return generationError.localizedDescription
            }
        }
        return error.localizedDescription
    }
}

/// A generated card the user can still edit or discard before saving.
struct DraftCard: Identifiable, Hashable {
    let id = UUID()
    var question: String
    var answer: String
    var keep = true
}
