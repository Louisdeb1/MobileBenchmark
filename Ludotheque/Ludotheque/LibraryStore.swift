import Foundation
import Combine

/// La liste des jeux présents sur le serveur.
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var games: [Game] = []
    @Published private(set) var serverInfo: ServerInfo?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastUpdated: Date?

    func refresh(using client: ServerClient?) async {
        guard let client else {
            games = []
            serverInfo = nil
            errorMessage = ServerError.notConfigured.errorDescription
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            async let infoRequest = client.info()
            async let gamesRequest = client.games()
            let (info, list) = try await (infoRequest, gamesRequest)
            serverInfo = info
            games = list
            errorMessage = nil
            lastUpdated = Date()
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                return
            }
            errorMessage = ServerClient.describe(error)
        }
    }

    var platforms: [PlatformSummary] {
        var counts: [String: (name: String, count: Int)] = [:]
        for game in games {
            let current = counts[game.platform]
            counts[game.platform] = (game.platformName, (current?.count ?? 0) + 1)
        }
        return counts
            .map { PlatformSummary(id: $0.key, name: $0.value.name, count: $0.value.count) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
