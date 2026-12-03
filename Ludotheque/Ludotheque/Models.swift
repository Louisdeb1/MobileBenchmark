import Foundation

/// Un jeu stocké sur le serveur (IPA, ISO, ROM…).
struct Game: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let file: String
    let path: String
    let folder: String?
    let size: Int64
    let platform: String
    let platformName: String
    let kind: String
    let modified: Double?
    let cover: String?
    /// Chemin de l'IPA dont le serveur peut extraire l'icône (/icons/…).
    let icon: String?
    let ipa: IPAInfo?

    var isIPA: Bool { kind == "ipa" }
    var modifiedDate: Date? { modified.map { Date(timeIntervalSince1970: $0) } }
}

struct IPAInfo: Codable, Hashable {
    let bundleId: String?
    let version: String?
    let build: String?
    let minOS: String?
    let displayName: String?
}

struct ServerStorage: Codable, Hashable {
    let total: Int64
    let free: Int64
}

struct ServerInfo: Codable, Hashable {
    let name: String
    let version: String
    let storage: ServerStorage
    let gameCount: Int
    let uploadsEnabled: Bool
}

struct GamesResponse: Decodable {
    let games: [Game]
}

struct FoldersResponse: Decodable {
    let folders: [String]
}

struct ErrorResponse: Decodable {
    let error: String
}

struct PlatformSummary: Identifiable, Hashable {
    let id: String
    let name: String
    let count: Int
}

extension Notification.Name {
    /// Publiée quand le contenu du serveur a changé (ex. : envoi terminé).
    static let ludothequeServerChanged = Notification.Name("ludothequeServerChanged")
}
