import Foundation
import Combine

/// Adresse et mot de passe du serveur, conservés entre les lancements.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    static let defaultPort = 8765

    private enum Keys {
        static let address = "serverAddress"
        static let token = "serverToken"
    }

    @Published var serverAddress: String {
        didSet { UserDefaults.standard.set(serverAddress, forKey: Keys.address) }
    }

    @Published var token: String {
        didSet { UserDefaults.standard.set(token, forKey: Keys.token) }
    }

    private init() {
        serverAddress = UserDefaults.standard.string(forKey: Keys.address) ?? ""
        token = UserDefaults.standard.string(forKey: Keys.token) ?? ""
    }

    var baseURL: URL? { Self.normalizedURL(from: serverAddress) }
    var isConfigured: Bool { baseURL != nil }

    var client: ServerClient? {
        guard let baseURL else { return nil }
        return ServerClient(baseURL: baseURL, token: token)
    }

    /// « 192.168.1.20 » → « http://192.168.1.20:8765 ». Une adresse avec http(s):// est gardée telle quelle.
    static func normalizedURL(from raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        let hasScheme = lower.hasPrefix("http://") || lower.hasPrefix("https://")
        if !hasScheme {
            text = "http://" + text
        }
        while text.hasSuffix("/") {
            text.removeLast()
        }
        guard var components = URLComponents(string: text),
              let host = components.host, !host.isEmpty else {
            return nil
        }
        if !hasScheme && components.port == nil {
            components.port = defaultPort
        }
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
