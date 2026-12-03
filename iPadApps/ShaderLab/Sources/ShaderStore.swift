import Foundation
import Metal
import Observation

struct ShaderDocument: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var source: String
    var modified = Date()
}

/// The user's shaders, saved as JSON in the app's Documents folder.
@MainActor
@Observable
final class ShaderStore {
    private(set) var documents: [ShaderDocument] = []
    private var saveTask: Task<Void, Never>?

    private let fileURL: URL = {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("shaders.json")
    }()

    init() {
        load()
        if documents.isEmpty {
            documents = ShaderTemplate.presets.map { ShaderDocument(name: $0.name, source: $0.source) }
            saveNow()
        }
    }

    var sortedDocuments: [ShaderDocument] {
        documents.sorted { $0.modified > $1.modified }
    }

    func document(_ id: ShaderDocument.ID?) -> ShaderDocument? {
        guard let id else { return nil }
        return documents.first { $0.id == id }
    }

    @discardableResult
    func create(name: String = "Sans titre", source: String = ShaderTemplate.newShaderSource) -> ShaderDocument.ID {
        let document = ShaderDocument(name: uniqueName(name), source: source)
        documents.append(document)
        scheduleSave()
        return document.id
    }

    @discardableResult
    func create(from preset: ShaderPreset) -> ShaderDocument.ID {
        create(name: preset.name, source: preset.source)
    }

    @discardableResult
    func duplicate(_ id: ShaderDocument.ID) -> ShaderDocument.ID? {
        guard let original = document(id) else { return nil }
        return create(name: original.name + " copie", source: original.source)
    }

    func updateSource(_ id: ShaderDocument.ID, _ source: String) {
        guard let index = documents.firstIndex(where: { $0.id == id }),
              documents[index].source != source else { return }
        documents[index].source = source
        documents[index].modified = Date()
        scheduleSave()
    }

    func rename(_ id: ShaderDocument.ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[index].name = trimmed
        documents[index].modified = Date()
        scheduleSave()
    }

    func delete(_ id: ShaderDocument.ID) {
        documents.removeAll { $0.id == id }
        scheduleSave()
    }

    private func uniqueName(_ base: String) -> String {
        let names = Set(documents.map(\.name))
        guard names.contains(base) else { return base }
        var n = 2
        while names.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ShaderDocument].self, from: data) else { return }
        documents = decoded
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        guard let data = try? JSONEncoder().encode(documents) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// Compiles the open shader and drives the live preview.
@MainActor
@Observable
final class ShaderSession {
    enum Status: Equatable {
        case idle
        case compiling
        case compiled(milliseconds: Double)
        case failed(count: Int)
    }

    let renderer: PreviewRenderer
    private let compiler: ShaderCompiler

    var status: Status = .idle
    var diagnostics: [ShaderDiagnostic] = []
    var fps: Double = 0
    var autoCompile = true
    var paused = false {
        didSet { renderer.paused = paused }
    }
    private(set) var hasPipeline = false

    private var pendingTask: Task<Void, Never>?
    private var generation = 0

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = PreviewRenderer(device: device) else { return nil }
        self.renderer = renderer
        self.compiler = ShaderCompiler(device: device, pixelFormat: .bgra8Unorm)
        renderer.onFPS = { [weak self] value in
            Task { @MainActor in self?.fps = value }
        }
    }

    var errorLines: Set<Int> {
        Set(diagnostics.compactMap(\.line))
    }

    /// Debounced compile while typing.
    func sourceChanged(_ source: String) {
        guard autoCompile else { return }
        compile(source, delay: .milliseconds(450))
    }

    func compile(_ source: String, delay: Duration = .zero) {
        pendingTask?.cancel()
        generation += 1
        let ticket = generation
        pendingTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
                if Task.isCancelled { return }
            }
            guard let self else { return }
            self.status = .compiling
            let outcome = await self.compiler.compile(source)
            guard ticket == self.generation else { return }
            switch outcome {
            case let .success(pipeline, milliseconds):
                self.renderer.pipeline = pipeline
                self.hasPipeline = true
                self.diagnostics = []
                self.status = .compiled(milliseconds: milliseconds)
            case let .failure(diagnostics):
                self.diagnostics = diagnostics
                self.status = .failed(count: diagnostics.count)
            }
        }
    }

    /// Opening another shader: compile it right away and restart the clock.
    func open(_ source: String) {
        renderer.pipeline = nil
        hasPipeline = false
        diagnostics = []
        renderer.resetTime()
        compile(source)
    }

    func restartClock() {
        renderer.resetTime()
    }
}
