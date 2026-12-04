import Combine
import SwiftUI

enum RefugeOverlay: Equatable {
    case none, title, bag, pause, dead, rescued
}

struct RefugeToast: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var subtitle: String?
    var symbol: String
    var warning = false
}

struct ItemStack: Identifiable, Equatable {
    var item: Item
    var count: Int
    var id: String { item.rawValue }
}

struct CompassMarker: Identifiable, Equatable {
    var id: String
    /// Relative to the camera heading, in radians.
    var angle: Float
    var symbol: String
    var color: Color
    var distance: Float
}

/// State shown by the SwiftUI interface, refreshed about 12 times per second.
final class RefugeHUDState: ObservableObject {
    @Published var loaded = false
    @Published var loadingText = "Formation de la côte…"
    @Published var overlay: RefugeOverlay = .title
    @Published var hasSave = false

    // Body.
    @Published var health: Float = 1
    @Published var food: Float = 1
    @Published var warmth: Float = 1
    @Published var temperature = 0
    @Published var sheltered = false
    @Published var nearFire = false
    @Published var wet = false
    @Published var stamina: Float = 1
    @Published var staminaVisible = false
    @Published var hurt: Double = 0
    @Published var sleeping = false
    @Published var mode: MoveMode = .ground

    // World.
    @Published var day = 1
    @Published var clock = ""
    @Published var heading: Float = 0
    @Published var markers: [CompassMarker] = []
    @Published var towersLit = 0
    @Published var towersTotal = 3
    @Published var hostile = false

    // Messages.
    @Published var prompt: String?
    @Published var hint: String?
    @Published var toast: RefugeToast?
    @Published var pickup: String?

    // Gear.
    @Published var equipped: Item?
    @Published var tools: [Item] = []
    @Published var arrows = 0
    @Published var coat = false
    @Published var stacks: [ItemStack] = []
    @Published var chestID: Int?
    @Published var chest: [ItemStack] = []
    @Published var stations: Set<Recipe.Station> = []

    // Building.
    @Published var building = false
    @Published var buildKind: PieceKind = .foundation
    @Published var buildValid = false
    @Published var buildReason: String?

    // End screens.
    @Published var deathCause = ""
    @Published var summary = ""
    @Published var fps = 0
}

/// Player preferences, kept in UserDefaults.
final class RefugeSettings: ObservableObject {
    static let shared = RefugeSettings()
    private let defaults = UserDefaults.standard

    @Published var sensitivity: Double { didSet { defaults.set(sensitivity, forKey: "sensitivity") } }
    @Published var invertY: Bool { didSet { defaults.set(invertY, forKey: "invertY") } }
    @Published var autoCamera: Bool { didSet { defaults.set(autoCamera, forKey: "autoCamera") } }
    @Published var renderScale: Double { didSet { defaults.set(renderScale, forKey: "renderScale") } }
    @Published var fps: Int { didSet { defaults.set(fps, forKey: "fps") } }
    @Published var music: Double { didSet { defaults.set(music, forKey: "music") } }
    @Published var effects: Double { didSet { defaults.set(effects, forKey: "effects") } }
    @Published var showFPS: Bool { didSet { defaults.set(showFPS, forKey: "showFPS") } }

    private init() {
        defaults.register(defaults: [
            "sensitivity": 1.0, "invertY": false, "autoCamera": true, "renderScale": 0.85,
            "fps": 60, "music": 0.8, "effects": 1.0, "showFPS": false,
        ])
        sensitivity = defaults.double(forKey: "sensitivity")
        invertY = defaults.bool(forKey: "invertY")
        autoCamera = defaults.bool(forKey: "autoCamera")
        renderScale = defaults.double(forKey: "renderScale")
        fps = defaults.integer(forKey: "fps")
        music = defaults.double(forKey: "music")
        effects = defaults.double(forKey: "effects")
        showFPS = defaults.bool(forKey: "showFPS")
    }
}
