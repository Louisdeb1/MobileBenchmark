import Foundation
import Combine

struct Transfer: Identifiable, Equatable {
    enum Direction: Equatable {
        case download
        case upload
    }

    enum Status: Equatable {
        case waiting
        case running
        case finished
        case failed(String)
    }

    let id: String
    let direction: Direction
    let title: String
    let relativePath: String
    var bytesDone: Int64
    var bytesTotal: Int64
    var bytesPerSecond: Double
    var status: Status
    var canResume: Bool

    var isActive: Bool { status == .waiting || status == .running }

    var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    var fraction: Double {
        guard bytesTotal > 0 else { return 0 }
        return min(1, max(0, Double(bytesDone) / Double(bytesTotal)))
    }

    var remainingSeconds: Double? {
        guard bytesPerSecond > 1, bytesTotal > bytesDone else { return nil }
        return Double(bytesTotal - bytesDone) / bytesPerSecond
    }
}

/// Infos d'un téléchargement, stockées dans `taskDescription` pour survivre à un redémarrage de l'app.
private struct DownloadMeta: Codable {
    let id: String
    let relativePath: String
    let title: String
    let size: Int64
}

/// Téléchargements serveur → iPad (en arrière-plan, reprenables) et envois iPad → serveur.
final class TransferManager: NSObject, ObservableObject {
    static let shared = TransferManager()
    static let sessionIdentifier = "com.louis.ludotheque.downloads"

    @Published private(set) var transfers: [Transfer] = []

    /// Fourni par iPadOS quand l'app est réveillée pour finir des téléchargements.
    var backgroundCompletionHandler: (() -> Void)?

    private var tasks: [String: URLSessionTask] = [:]
    private var resumeData: [String: Data] = [:]
    private var failures: [String: String] = [:]
    private var cancelledIDs: Set<String> = []
    private var uploadSources: [String: URL] = [:]
    private var uploadBodies: [String: Data] = [:]
    private var lastSample: [String: (date: Date, bytes: Int64)] = [:]
    private var didReconnect = false

    private lazy var downloadSession: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: TransferManager.sessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.allowsCellularAccess = true
        configuration.timeoutIntervalForRequest = 120
        configuration.timeoutIntervalForResource = 60 * 60 * 24
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()

    private lazy var uploadSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 120
        configuration.timeoutIntervalForResource = 60 * 60 * 24
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()

    var activeCount: Int {
        transfers.filter(\.isActive).count
    }

    /// Le dernier téléchargement (en cours ou échoué) d'un fichier du serveur.
    func download(forPath path: String) -> Transfer? {
        transfers.first { $0.direction == .download && $0.relativePath == path && $0.status != .finished }
    }

    /// Rattache les téléchargements lancés avant un redémarrage de l'app.
    func reconnect() {
        guard !didReconnect else { return }
        didReconnect = true
        downloadSession.getAllTasks { [weak self] tasks in
            DispatchQueue.main.async {
                guard let self else { return }
                for task in tasks {
                    self.adopt(task)
                }
            }
        }
    }

    // MARK: - Actions

    func download(_ game: Game, using client: ServerClient) {
        if let existing = download(forPath: game.path), existing.isActive {
            return
        }
        transfers.removeAll { $0.direction == .download && $0.relativePath == game.path }
        let meta = DownloadMeta(id: UUID().uuidString, relativePath: game.path, title: game.name, size: game.size)
        var request = client.authorizedRequest(client.fileURL(for: game.path))
        request.timeoutInterval = 120
        let task = downloadSession.downloadTask(with: request)
        task.taskDescription = Self.encode(meta)
        task.countOfBytesClientExpectsToReceive = game.size
        tasks[meta.id] = task
        transfers.insert(Transfer(
            id: meta.id,
            direction: .download,
            title: game.name,
            relativePath: game.path,
            bytesDone: 0,
            bytesTotal: game.size,
            bytesPerSecond: 0,
            status: .waiting,
            canResume: false
        ), at: 0)
        task.resume()
    }

    func retry(_ id: String, using client: ServerClient?) {
        guard let index = index(of: id), transfers[index].direction == .download else { return }
        var transfer = transfers[index]
        let task: URLSessionDownloadTask
        if let data = resumeData.removeValue(forKey: id) {
            task = downloadSession.downloadTask(withResumeData: data)
        } else if let client {
            var request = client.authorizedRequest(client.fileURL(for: transfer.relativePath))
            request.timeoutInterval = 120
            task = downloadSession.downloadTask(with: request)
            transfer.bytesDone = 0
        } else {
            return
        }
        let meta = DownloadMeta(id: id, relativePath: transfer.relativePath, title: transfer.title, size: transfer.bytesTotal)
        task.taskDescription = Self.encode(meta)
        tasks[id] = task
        transfer.status = .waiting
        transfer.canResume = false
        transfer.bytesPerSecond = 0
        transfers[index] = transfer
        task.resume()
    }

    func upload(_ fileURL: URL, toFolder folder: String, using client: ServerClient, overwrite: Bool) {
        let accessing = fileURL.startAccessingSecurityScopedResource()
        let name = fileURL.lastPathComponent
        let relative = folder.isEmpty ? name : folder + "/" + name
        let size = Int64((try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        let request = client.authorizedRequest(client.fileURL(for: relative, overwrite: overwrite), method: "PUT")
        let id = UUID().uuidString
        let task = uploadSession.uploadTask(with: request, fromFile: fileURL)
        task.taskDescription = id
        tasks[id] = task
        if accessing {
            uploadSources[id] = fileURL
        }
        transfers.insert(Transfer(
            id: id,
            direction: .upload,
            title: name,
            relativePath: relative,
            bytesDone: 0,
            bytesTotal: size,
            bytesPerSecond: 0,
            status: .waiting,
            canResume: false
        ), at: 0)
        task.resume()
    }

    /// Annule un transfert en cours, ou retire de la liste un transfert terminé.
    func cancel(_ id: String) {
        if let task = tasks.removeValue(forKey: id) {
            cancelledIDs.insert(id)
            task.cancel()
        }
        resumeData[id] = nil
        transfers.removeAll { $0.id == id }
    }

    func clearFinished() {
        let removed = transfers.filter { !$0.isActive }.map(\.id)
        transfers.removeAll { !$0.isActive }
        for id in removed {
            resumeData[id] = nil
        }
    }

    // MARK: - Interne

    private func index(of id: String) -> Int? {
        transfers.firstIndex { $0.id == id }
    }

    private static func encode(_ meta: DownloadMeta) -> String? {
        guard let data = try? JSONEncoder().encode(meta) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeMeta(_ text: String?) -> DownloadMeta? {
        guard let data = text?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(DownloadMeta.self, from: data)
    }

    private func adopt(_ task: URLSessionTask) {
        guard let meta = Self.decodeMeta(task.taskDescription) else {
            task.cancel()
            return
        }
        tasks[meta.id] = task
        if index(of: meta.id) == nil {
            transfers.append(Transfer(
                id: meta.id,
                direction: .download,
                title: meta.title,
                relativePath: meta.relativePath,
                bytesDone: task.countOfBytesReceived,
                bytesTotal: max(meta.size, task.countOfBytesExpectedToReceive),
                bytesPerSecond: 0,
                status: task.state == .running ? .running : .waiting,
                canResume: false
            ))
        }
    }

    @discardableResult
    private func ensureDownloadEntry(_ meta: DownloadMeta) -> Int {
        if let index = index(of: meta.id) {
            return index
        }
        transfers.append(Transfer(
            id: meta.id,
            direction: .download,
            title: meta.title,
            relativePath: meta.relativePath,
            bytesDone: 0,
            bytesTotal: meta.size,
            bytesPerSecond: 0,
            status: .running,
            canResume: false
        ))
        return transfers.count - 1
    }

    private func updateProgress(id: String, done: Int64, total: Int64) {
        guard let index = index(of: id) else { return }
        var transfer = transfers[index]
        let now = Date()
        if let last = lastSample[id] {
            let elapsed = now.timeIntervalSince(last.date)
            // Limite les rafraîchissements de l'interface à ~4 par seconde.
            guard elapsed >= 0.25 || (total > 0 && done >= total) else { return }
            let instant = max(0, Double(done - last.bytes) / max(elapsed, 0.001))
            transfer.bytesPerSecond = transfer.bytesPerSecond == 0 ? instant : transfer.bytesPerSecond * 0.7 + instant * 0.3
        }
        lastSample[id] = (now, done)
        transfer.bytesDone = done
        if total > 0 {
            transfer.bytesTotal = total
        }
        transfer.status = .running
        transfers[index] = transfer
    }

    private func finishDownload(_ task: URLSessionTask, error: Error?) {
        guard let meta = Self.decodeMeta(task.taskDescription) else { return }
        tasks[meta.id] = nil
        lastSample[meta.id] = nil
        let failure = failures.removeValue(forKey: meta.id)
        if cancelledIDs.remove(meta.id) != nil {
            return
        }
        let index = ensureDownloadEntry(meta)
        var transfer = transfers[index]
        transfer.bytesPerSecond = 0
        if let failure {
            transfer.status = .failed(failure)
            transfer.canResume = false
        } else if let error {
            let nsError = error as NSError
            if let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                resumeData[meta.id] = data
                transfer.canResume = true
            } else {
                transfer.canResume = false
            }
            transfer.status = .failed(ServerClient.describe(error))
        } else {
            transfer.status = .finished
            transfer.bytesDone = transfer.bytesTotal
            LocalStore.shared.refresh()
        }
        transfers[index] = transfer
    }

    private func finishUpload(_ task: URLSessionTask, error: Error?) {
        guard let id = task.taskDescription else { return }
        tasks[id] = nil
        lastSample[id] = nil
        if let source = uploadSources.removeValue(forKey: id) {
            source.stopAccessingSecurityScopedResource()
        }
        let body = uploadBodies.removeValue(forKey: id)
        if cancelledIDs.remove(id) != nil {
            return
        }
        guard let index = index(of: id) else { return }
        var transfer = transfers[index]
        transfer.bytesPerSecond = 0
        if let error {
            transfer.status = .failed(ServerClient.describe(error))
        } else if let http = task.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = ServerClient.errorMessage(from: body)
            transfer.status = .failed(message ?? "Erreur \(http.statusCode) du serveur.")
        } else {
            transfer.status = .finished
            transfer.bytesDone = transfer.bytesTotal
            NotificationCenter.default.post(name: .ludothequeServerChanged, object: nil)
        }
        transfers[index] = transfer
    }
}

// Toutes les méthodes de délégué sont appelées sur la file principale (delegateQueue: .main).
extension TransferManager: URLSessionDownloadDelegate, URLSessionDataDelegate {
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let meta = Self.decodeMeta(downloadTask.taskDescription), !cancelledIDs.contains(meta.id) else { return }
        ensureDownloadEntry(meta)
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : meta.size
        updateProgress(id: meta.id, done: totalBytesWritten, total: total)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didResumeAtOffset fileOffset: Int64,
        expectedTotalBytes: Int64
    ) {
        guard let meta = Self.decodeMeta(downloadTask.taskDescription), !cancelledIDs.contains(meta.id) else { return }
        ensureDownloadEntry(meta)
        lastSample[meta.id] = nil
        updateProgress(id: meta.id, done: fileOffset, total: expectedTotalBytes > 0 ? expectedTotalBytes : meta.size)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let meta = Self.decodeMeta(downloadTask.taskDescription) else { return }
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = ServerClient.errorMessage(from: try? Data(contentsOf: location))
            failures[meta.id] = message ?? "Erreur \(http.statusCode) du serveur."
            return
        }
        // Le fichier temporaire est supprimé dès le retour de cette méthode : on le déplace maintenant.
        let destination = LocalStore.localURL(forRelativePath: meta.relativePath)
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.fileExists(atPath: destination.path) {
                try manager.removeItem(at: destination)
            }
            try manager.moveItem(at: location, to: destination)
        } catch {
            failures[meta.id] = "Impossible d'enregistrer le fichier sur l'iPad : \(error.localizedDescription)"
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard let id = task.taskDescription else { return }
        updateProgress(id: id, done: totalBytesSent, total: totalBytesExpectedToSend)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let id = dataTask.taskDescription else { return }
        uploadBodies[id, default: Data()].append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if session.configuration.identifier == Self.sessionIdentifier {
            finishDownload(task, error: error)
        } else {
            finishUpload(task, error: error)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletionHandler?()
            self.backgroundCompletionHandler = nil
        }
    }
}
