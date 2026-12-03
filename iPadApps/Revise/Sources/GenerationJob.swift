import Foundation
import Observation

/// Runs the AI over every chunk of the source text and collects draft cards.
@MainActor
@Observable
final class GenerationJob {
    enum Phase: Equatable {
        case idle
        case running
        case finished
        case stopped
        case failed(String)
    }

    var phase: Phase = .idle
    var drafts: [DraftCard] = []
    var currentChunk = 0
    var totalChunks = 0
    var failedChunks = 0
    var lastError: String?

    private var task: Task<Void, Never>?

    var isRunning: Bool { phase == .running }

    var progress: Double {
        totalChunks == 0 ? 0 : Double(currentChunk) / Double(totalChunks)
    }

    var keptCount: Int { drafts.filter(\.keep).count }

    static func estimate(for text: String, density: Density) -> (chunks: Int, cards: Int) {
        let chunks = TextChunker.chunks(from: text).count
        return (chunks, chunks * density.cardsPerChunk)
    }

    func start(text: String, density: Density, style: CardStyle) {
        let chunks = TextChunker.chunks(from: text)
        guard !chunks.isEmpty else {
            phase = .failed("Le texte est vide.")
            return
        }
        task?.cancel()
        drafts = []
        failedChunks = 0
        lastError = nil
        currentChunk = 0
        totalChunks = chunks.count
        phase = .running

        task = Task { [weak self] in
            for chunk in chunks {
                if Task.isCancelled { break }
                do {
                    let cards = try await CardGenerator.generate(from: chunk, count: density.cardsPerChunk, style: style)
                    guard let self else { return }
                    self.drafts.append(contentsOf: cards)
                } catch {
                    guard let self else { return }
                    if Task.isCancelled { break }
                    self.failedChunks += 1
                    self.lastError = CardGenerator.describe(error)
                }
                self?.currentChunk += 1
            }
            guard let self else { return }
            if Task.isCancelled {
                self.phase = .stopped
            } else if self.drafts.isEmpty {
                self.phase = .failed(self.lastError ?? "Aucune carte n'a pu être générée.")
            } else {
                self.phase = .finished
            }
        }
    }

    func stop() {
        task?.cancel()
        if phase == .running { phase = .stopped }
    }

    func reset() {
        task?.cancel()
        phase = .idle
        drafts = []
        currentChunk = 0
        totalChunks = 0
        failedChunks = 0
        lastError = nil
    }
}
