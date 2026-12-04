import Foundation

/// Everything that survives between sessions, stored as JSON in the Documents folder.
struct RefugeSave: Codable {
    var started = false
    var position: [Float] = []
    var yaw: Float = 0
    var timeOfDay: Float = 0.3
    var day = 1
    var vitals = Vitals()
    var inventory = Inventory()
    var pieces: [Piece] = []
    var openDoors: [Int] = []
    var removedProps: [UInt64] = []
    var towersLit: [Int] = []
    var cabinsSearched: [Int] = []
    var wreckSearched = false
    var equipped: Item?
    var wearingCoat = false
    var respawn: [Float]?
    var playTime: Double = 0
    var shipCalled = false
    var rescued = false
    var deaths = 0

    static var url: URL {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("refuge-sauvegarde.json")
    }

    static func load() -> RefugeSave? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(RefugeSave.self, from: data)
    }

    func store() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }
}
