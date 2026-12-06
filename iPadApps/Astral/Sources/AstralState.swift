import Combine
import Foundation
import SwiftUI

enum AstralOverlay: Equatable {
    case loading, title, none, station, map, pause, dead, jump, ending
}

struct AstralToast: Equatable {
    var title: String
    var subtitle: String?
    var symbol: String
    var tone: Tone = .info

    enum Tone { case info, good, warning, lore }
}

/// A marker drawn over the 3D view (target, hostile, station…), in view points.
struct HUDMarker: Identifiable, Equatable {
    enum Kind { case target, hostile, station, gate, relic, loot, mission, body, whales, ring, distress, battle }
    var id: String
    var kind: Kind
    var x: CGFloat
    var y: CGFloat
    var onScreen: Bool
    var angle: Double
    var label: String
    var distance: String
    var health: Double
    /// Missile lock on this target: -1 none, 0…1 acquiring, 1 locked.
    var lock: Double = -1
}

/// The capital ship's health bar at the top of the screen.
struct BossInfo: Equatable {
    var name: String
    var hull: Double
    var shield: Double
    var shielded: Bool
    var turrets: Int
    var turretsMax: Int
}

/// A big centred word: kills, streaks, shield down.
struct AstralCallout: Equatable {
    enum Tone { case neutral, gold, danger, cool }
    var id: Int
    var title: String
    var detail: String?
    var tone: Tone
}

struct RadarDot: Identifiable, Equatable {
    enum Kind { case hostile, friend, station, loot, target, rock, creature, ring }
    var id: Int
    var kind: Kind
    var x: CGFloat      // -1…1, right
    var y: CGFloat      // -1…1, forward is up
    var above: Bool
}

/// The clock of a ring race, under the top bar.
struct RaceInfo: Equatable {
    var name: String
    var clock: String
    var gate: String
    var target: String
    /// Medal still in reach: 3 gold, 2 silver, 1 bronze, 0 none.
    var tier: Int
    var best: String?
    var progress: Double
}

struct PromptInfo: Equatable {
    var title: String
    var action: String
    var symbol: String
    var progress: Double?
}

struct NavInfo: Equatable {
    var name: String
    var detail: String
    var distance: String
    var eta: String
    var symbol: String
}

// MARK: Station screen

struct MarketRow: Identifiable, Equatable {
    var id: Int { good.rawValue }
    var good: Good
    var buy: Int
    var sell: Int
    var stock: Int
    var held: Int
    var produced: Bool
    var wanted: Bool
}

struct UpgradeRow: Identifiable, Equatable {
    var id: Int { kind.rawValue }
    var kind: UpgradeKind
    var level: Int
    var price: Int?
    var current: String
    var next: String?
}

/// One line of a ship's sheet in the hangar: label, value and a 0…1 bar.
struct HullStat: Identifiable, Equatable {
    var id: String { label }
    var label: String
    var value: String
    var fraction: Double
}

struct HullRow: Identifiable, Equatable {
    var id: Int { model.rawValue }
    var model: HullModel
    var owned: Bool
    var current: Bool
    var price: Int
    var stats: [HullStat]
}

struct LiveryRow: Identifiable, Equatable {
    var id: Int
    var name: String
    var main: UInt32
    var accent: UInt32
    var price: Int
    var owned: Bool
    var current: Bool
    var trophy: Bool
    var requirement: String?
}

struct StationInfo: Equatable {
    var name: String
    var kind: String
    var blurb: String
    var systemName: String
    var market: [MarketRow]
    var upgrades: [UpgradeRow]
    var repairCost: Int
    var hullPercent: Int
    var offers: [Mission]
    var active: [Mission]
    var rumor: String?
    var rumorRelic: String?
    var canTrade: Bool
    var hulls: [HullRow] = []
    var liveries: [LiveryRow] = []
    /// « de l'Alcyon », « du Bastion »…
    var shipOf = "de l'Alcyon"
}

// MARK: Map

struct MapItem: Identifiable, Equatable {
    enum Kind { case star, planet, moon, station, gate, relic, mission, hole, whales, race }
    var id: String
    var kind: Kind
    var name: String
    var detail: String
    var x: Double       // metres in the orbital plane
    var z: Double
    var radius: Double
    var color: Color
    var navKind: Int
    var navIndex: Int
    var locked: Bool
    /// Screen offset of the glyph, for things that sit right next to a planet or a station.
    var nudgeX: Double = 0
    var nudgeY: Double = 0
}

struct MapInfo: Equatable {
    var systemName: String
    var blurb: String
    var items: [MapItem]
    var belts: [Double]
    var orbits: [Double]
    var playerX: Double
    var playerZ: Double
    var playerHeading: Double
    var current: Int
    var unlockedHeart: Bool
    var visited: Set<Int>
    var routeTarget: Int?
}

/// Everything the SwiftUI overlay shows; written by the game a few times per second.
final class AstralHUDState: ObservableObject {
    @Published var overlay: AstralOverlay = .loading
    @Published var loadingText = "Allumage des étoiles…"
    @Published var hasSave = false

    @Published var credits = 0
    @Published var systemName = ""
    @Published var cargoUsed = 0
    @Published var cargoMax = 20
    @Published var fragments = 0

    @Published var speed: Float = 0
    @Published var throttle: Float = 0
    @Published var cruise = 0               // 0 off, 1 charging, 2 engaged
    @Published var cruiseBlock: String?
    @Published var boost = false
    @Published var boostLevel: Double = 1
    @Published var cruiseCharge: Double = 0
    @Published var shield: Double = 1
    @Published var hull: Double = 1
    @Published var hurt: Double = 0
    @Published var autopilot = false

    @Published var nav: NavInfo?
    @Published var markers: [HUDMarker] = []
    @Published var radar: [RadarDot] = []
    @Published var prompt: PromptInfo?
    @Published var toast: AstralToast?
    @Published var hostiles = 0
    @Published var jumpTarget = ""

    @Published var missiles = 8
    @Published var lockState = 0            // 0 none, 1 acquiring, 2 locked
    @Published var missileWarning = false
    @Published var boss: BossInfo?
    @Published var race: RaceInfo?
    @Published var callout: AstralCallout?
    @Published var hitMarker: Double = 0
    @Published var killMarker: Double = 0

    @Published var station: StationInfo?
    @Published var shipName = "Alcyon"
    @Published var notice: String?
    @Published var map: MapInfo?
    @Published var deathText = ""
    @Published var summary = ""
    @Published var fps = 0
}

/// Player preferences (stored in UserDefaults).
final class AstralSettings: ObservableObject {
    static let shared = AstralSettings()
    private let d = UserDefaults.standard

    @Published var invertPitch: Bool { didSet { d.set(invertPitch, forKey: "invertPitch") } }
    @Published var lookSensitivity: Double { didSet { d.set(lookSensitivity, forKey: "lookSensitivity") } }
    @Published var aimAssist: Bool { didSet { d.set(aimAssist, forKey: "aimAssist") } }
    @Published var renderScale: Double { didSet { d.set(renderScale, forKey: "renderScale") } }
    @Published var fps: Int { didSet { d.set(fps, forKey: "fps") } }
    @Published var music: Double { didSet { d.set(music, forKey: "music") } }
    @Published var effects: Double { didSet { d.set(effects, forKey: "effects") } }
    @Published var showFPS: Bool { didSet { d.set(showFPS, forKey: "showFPS") } }
    @Published var bloom: Double { didSet { d.set(bloom, forKey: "bloom") } }
    @Published var lensFlare: Bool { didSet { d.set(lensFlare, forKey: "lensFlare") } }
    @Published var spaceDust: Bool { didSet { d.set(spaceDust, forKey: "spaceDust") } }

    private init() {
        d.register(defaults: [
            "invertPitch": false, "lookSensitivity": 1.0, "aimAssist": true, "renderScale": 0.85, "fps": 60,
            "music": 0.7, "effects": 0.9, "showFPS": false, "bloom": 1.0, "lensFlare": true, "spaceDust": true,
        ])
        invertPitch = d.bool(forKey: "invertPitch")
        lookSensitivity = d.double(forKey: "lookSensitivity")
        aimAssist = d.bool(forKey: "aimAssist")
        renderScale = d.double(forKey: "renderScale")
        fps = d.integer(forKey: "fps")
        music = d.double(forKey: "music")
        effects = d.double(forKey: "effects")
        showFPS = d.bool(forKey: "showFPS")
        bloom = d.double(forKey: "bloom")
        lensFlare = d.bool(forKey: "lensFlare")
        spaceDust = d.bool(forKey: "spaceDust")
    }
}

/// Saved game (JSON in Documents).
struct AstralSave: Codable {
    var started = false
    var system = 0
    var position: [Double] = []
    var orientation: [Float] = []
    var credits = 1500
    var cargo: [Int] = Array(repeating: 0, count: Good.allCases.count)
    var upgrades: [Int] = Array(repeating: 0, count: UpgradeKind.allCases.count)
    var missions: [Mission] = []
    var fragments: [Int] = []
    var rumors: [Int] = []
    var markets: [String: StationMarket] = [:]
    var marketTime: [String: Double] = [:]
    var visits: [String: Int] = [:]
    var visited: [Int] = [0]
    var lastStation: [Int] = [0, 0]
    var hull: Float = 100
    var playTime: Double = 0
    var kills = 0
    var deaths = 0
    var earned = 0
    var navKind = -1
    var navIndex = 0
    var ended = false
    // Added after release: optional so older saves still load.
    var missileStock: Int?
    var leviathanDefeated: Bool?
    var ship: Int?              // HullModel raw value
    var fleet: [Int]?           // hulls bought
    var paint: Int?             // index in Livery.all
    var paints: [Int]?          // liveries bought
    var songs: [Int]?           // whale herds recorded (system * 100 + body)
    var raceBest: [String: Double]?     // best time per course ("system-station")

    static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("astral-sauvegarde.json")
    }

    static func load() -> AstralSave? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AstralSave.self, from: data)
    }

    func store() {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func erase() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    var levels: [UpgradeKind: Int] {
        var r: [UpgradeKind: Int] = [:]
        for k in UpgradeKind.allCases where k.rawValue < upgrades.count { r[k] = upgrades[k.rawValue] }
        return r
    }

    var cargoCount: Int { cargo.reduce(0, +) }
}
