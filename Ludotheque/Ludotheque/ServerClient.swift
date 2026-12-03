import Foundation

enum ServerError: LocalizedError {
    case notConfigured
    case unauthorized
    case http(Int, String?)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Aucun serveur configuré. Saisis son adresse dans l'onglet Serveur."
        case .unauthorized:
            return "Mot de passe refusé par le serveur. Vérifie-le dans l'onglet Serveur."
        case .http(let code, let message):
            return message ?? "Le serveur a répondu avec l'erreur \(code)."
        case .invalidResponse:
            return "Réponse inattendue. L'adresse pointe-t-elle bien vers le serveur Ludothèque ?"
        }
    }
}

/// Parle au serveur Ludothèque (voir Server/ludotheque_server.py).
struct ServerClient {
    let baseURL: URL
    let token: String

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }

    func url(_ path: String, query: [String: String] = [:]) -> URL {
        var string = baseURL.absoluteString + path
        if !query.isEmpty {
            let items = query.keys.sorted().map { key in
                "\(Self.encode(key))=\(Self.encode(query[key] ?? ""))"
            }
            string += "?" + items.joined(separator: "&")
        }
        return URL(string: string) ?? baseURL
    }

    /// URL d'un fichier du serveur. `tokenInQuery` sert aux clients qui ne peuvent pas
    /// envoyer d'en-tête (images, installateurs d'IPA).
    func fileURL(for relativePath: String, overwrite: Bool = false, tokenInQuery: Bool = false) -> URL {
        let encodedPath = Self.encodePath(relativePath)
        var query: [String: String] = [:]
        if overwrite {
            query["overwrite"] = "1"
        }
        if tokenInQuery && !token.isEmpty {
            query["token"] = token
        }
        return url("/files/" + encodedPath, query: query)
    }

    /// Icône extraite d'une IPA par le serveur.
    func iconURL(for relativePath: String) -> URL {
        url("/icons/" + Self.encodePath(relativePath), query: tokenQuery)
    }

    /// Source au format AltStore à ajouter dans FlareStore, SideStore, Feather…
    var sourceURL: URL {
        url("/source.json", query: tokenQuery)
    }

    private var tokenQuery: [String: String] {
        token.isEmpty ? [:] : ["token": token]
    }

    static func encodePath(_ relativePath: String) -> String {
        relativePath
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { encode(String($0)) }
            .joined(separator: "/")
    }

    func authorizedRequest(_ url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func info() async throws -> ServerInfo {
        try await get("/api/info", as: ServerInfo.self)
    }

    func games() async throws -> [Game] {
        try await get("/api/games", as: GamesResponse.self).games
    }

    func folders() async throws -> [String] {
        try await get("/api/folders", as: FoldersResponse.self).folders
    }

    private func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        var request = authorizedRequest(url(path))
        request.timeoutInterval = 60
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.check(response, body: data)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ServerError.invalidResponse
        }
    }

    static func check(_ response: URLResponse?, body: Data?) throws {
        guard let http = response as? HTTPURLResponse else {
            throw ServerError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 {
                throw ServerError.unauthorized
            }
            throw ServerError.http(http.statusCode, errorMessage(from: body))
        }
    }

    static func errorMessage(from body: Data?) -> String? {
        guard let body, !body.isEmpty else { return nil }
        return (try? JSONDecoder().decode(ErrorResponse.self, from: body))?.error
    }

    /// Message lisible pour une erreur réseau.
    static func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cannotConnectToHost, .cannotFindHost, .timedOut, .networkConnectionLost:
                return "Serveur injoignable. Vérifie que le serveur Ludothèque tourne, que l'iPad est sur le même réseau, "
                    + "et que l'accès au réseau local est autorisé (Réglages › Confidentialité › Réseau local)."
            case .notConnectedToInternet:
                return "L'iPad n'est connecté à aucun réseau."
            case .cancelled:
                return "Annulé."
            case .appTransportSecurityRequiresSecureConnection, .secureConnectionFailed,
                 .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid:
                return "Connexion sécurisée impossible. Essaie l'adresse en http://."
            default:
                return urlError.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
