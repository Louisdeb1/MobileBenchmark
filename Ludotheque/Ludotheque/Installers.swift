import Foundation

/// Applications capables d'installer une IPA à partir d'un lien.
enum IPAInstaller: String, CaseIterable, Identifiable {
    case sideStore
    case altStore
    case trollStore

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sideStore: return "SideStore"
        case .altStore: return "AltStore"
        case .trollStore: return "TrollStore"
        }
    }

    private var scheme: String {
        switch self {
        case .sideStore: return "sidestore"
        case .altStore: return "altstore"
        // TrollStore réutilise le schéma de la Loupe (à activer dans ses réglages).
        case .trollStore: return "apple-magnifier"
        }
    }

    func installURL(for ipaURL: URL) -> URL? {
        URL(string: "\(scheme)://install?url=\(ServerClient.encode(ipaURL.absoluteString))")
    }
}
