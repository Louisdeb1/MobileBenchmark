import Foundation
import Combine

/// Un fichier copié depuis le serveur sur l'iPad.
struct LocalItem: Identifiable, Hashable {
    /// Chemin relatif, identique à celui du serveur.
    let id: String
    let url: URL
    let name: String
    let size: Int64
    let modified: Date?

    var isIPA: Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "ipa" || ext == "tipa"
    }
}

/// Les jeux copiés sur l'iPad, dans Documents/Jeux (visible dans l'app Fichiers).
final class LocalStore: ObservableObject {
    static let shared = LocalStore()

    @Published private(set) var items: [LocalItem] = []
    @Published private(set) var paths: Set<String> = []
    @Published private(set) var deviceFree: Int64 = 0
    @Published private(set) var deviceTotal: Int64 = 0

    static let gamesDirectory: URL = {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var directory = documents.appendingPathComponent("Jeux", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Des dizaines de Go n'ont rien à faire dans la sauvegarde iCloud : ils sont déjà sur le serveur.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        return directory
    }()

    static func localURL(forRelativePath path: String) -> URL {
        path.split(separator: "/").reduce(gamesDirectory) { url, part in
            url.appendingPathComponent(String(part))
        }
    }

    var usedByGames: Int64 {
        items.reduce(0) { $0 + $1.size }
    }

    func localURL(for game: Game) -> URL {
        Self.localURL(forRelativePath: game.path)
    }

    func contains(_ game: Game) -> Bool {
        paths.contains(game.path)
    }

    func refresh() {
        let root = Self.gamesDirectory
        let rootPath = root.resolvingSymlinksInPath().path
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        var found: [LocalItem] = []
        if let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) {
            for case let url as URL in enumerator {
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      values.isRegularFile == true else { continue }
                let fullPath = url.resolvingSymlinksInPath().path
                let relative = fullPath.hasPrefix(rootPath + "/")
                    ? String(fullPath.dropFirst(rootPath.count + 1))
                    : url.lastPathComponent
                found.append(LocalItem(
                    id: relative,
                    url: url,
                    name: url.deletingPathExtension().lastPathComponent,
                    size: Int64(values.fileSize ?? 0),
                    modified: values.contentModificationDate
                ))
            }
        }
        items = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        paths = Set(found.map(\.id))
        refreshDeviceSpace()
    }

    func refreshDeviceSpace() {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        if let values = try? home.resourceValues(forKeys: keys) {
            deviceFree = values.volumeAvailableCapacityForImportantUsage ?? 0
            deviceTotal = Int64(values.volumeTotalCapacity ?? 0)
        }
    }

    func delete(_ item: LocalItem) throws {
        try FileManager.default.removeItem(at: item.url)
        removeEmptyFolders(from: item.url.deletingLastPathComponent())
        refresh()
    }

    func delete(path: String) throws {
        let url = Self.localURL(forRelativePath: path)
        try FileManager.default.removeItem(at: url)
        removeEmptyFolders(from: url.deletingLastPathComponent())
        refresh()
    }

    func deleteAll() throws {
        let manager = FileManager.default
        let contents = try manager.contentsOfDirectory(at: Self.gamesDirectory, includingPropertiesForKeys: nil)
        for url in contents {
            try manager.removeItem(at: url)
        }
        refresh()
    }

    private func removeEmptyFolders(from folder: URL) {
        let rootPath = Self.gamesDirectory.resolvingSymlinksInPath().path
        var current = folder
        while current.resolvingSymlinksInPath().path.hasPrefix(rootPath + "/") {
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: current.path)) ?? ["?"]
            guard contents.isEmpty else { return }
            try? FileManager.default.removeItem(at: current)
            current = current.deletingLastPathComponent()
        }
    }
}
