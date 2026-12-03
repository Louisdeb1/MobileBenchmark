import Foundation

/// A built-in example shader shipped in the app bundle.
struct ShaderPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let summary: String
    let source: String
}

/// Wraps the user's `shade(...)` function with the shared header and footer.
enum ShaderTemplate {
    static let header: String = loadText("header")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    static let footer: String = loadText("footer")
    static let newShaderSource: String = loadText("template-new")

    /// Number of lines that come before the user's first line.
    static var userLineOffset: Int {
        header.components(separatedBy: "\n").count
    }

    static func assemble(_ userSource: String) -> String {
        header + "\n" + userSource + "\n" + footer
    }

    static let presets: [ShaderPreset] = {
        let urls = resourceURLs().filter { $0.lastPathComponent.hasPrefix("preset-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return urls.compactMap { url in
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let meta = metadata(of: source)
            return ShaderPreset(id: url.deletingPathExtension().lastPathComponent,
                                name: meta.name ?? url.deletingPathExtension().lastPathComponent,
                                summary: meta.summary,
                                source: source)
        }
    }()

    /// Reads `// Nom : …` and the following comment line.
    static func metadata(of source: String) -> (name: String?, summary: String) {
        var name: String?
        var summary = ""
        for line in source.components(separatedBy: "\n").prefix(4) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("//") else { break }
            let body = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
            if body.lowercased().hasPrefix("nom") {
                if let colon = body.firstIndex(of: ":") {
                    name = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                }
            } else if summary.isEmpty {
                summary = body
            }
        }
        return (name, summary)
    }

    private static func resourceURLs() -> [URL] {
        var urls = Bundle.main.urls(forResourcesWithExtension: "txt", subdirectory: nil) ?? []
        urls += Bundle.main.urls(forResourcesWithExtension: "txt", subdirectory: "Shaders") ?? []
        return urls
    }

    private static func loadText(_ name: String) -> String {
        let url = Bundle.main.url(forResource: name, withExtension: "txt")
            ?? Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "Shaders")
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }
}
