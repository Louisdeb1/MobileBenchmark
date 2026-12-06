import Foundation
import simd

// Goods, station markets, ship upgrades and contracts.

enum Good: Int, CaseIterable, Codable {
    case food, water, ore, alloys, parts, medicine, crystals, luxuries

    var name: String {
        switch self {
        case .food: return "Vivres"
        case .water: return "Eau"
        case .ore: return "Minerai"
        case .alloys: return "Alliages"
        case .parts: return "Composants"
        case .medicine: return "Médicaments"
        case .crystals: return "Cristaux"
        case .luxuries: return "Produits de luxe"
        }
    }

    var symbol: String {
        switch self {
        case .food: return "leaf.fill"
        case .water: return "drop.fill"
        case .ore: return "mountain.2.fill"
        case .alloys: return "cube.fill"
        case .parts: return "cpu.fill"
        case .medicine: return "cross.case.fill"
        case .crystals: return "diamond.fill"
        case .luxuries: return "sparkles"
        }
    }

    var basePrice: Double {
        switch self {
        case .food: return 60
        case .water: return 40
        case .ore: return 95
        case .alloys: return 230
        case .parts: return 420
        case .medicine: return 380
        case .crystals: return 640
        case .luxuries: return 880
        }
    }
}

/// Stock and price pressure of one station (saved).
struct StationMarket: Codable {
    var stock: [Int]
    var pressure: [Double]
}

struct MarketQuote {
    let good: Good
    let buy: Int        // price the player pays
    let sell: Int       // price the player receives
    let stock: Int
    let produced: Bool
    let wanted: Bool
}

enum Market {
    /// Stable identifier of a station across systems.
    static func key(system: Int, station: Int) -> String { "\(system)-\(station)" }

    static func initial(kind: StationKind, seed: Int) -> StationMarket {
        var rng = SeededRandom(seed: UInt64(seed &* 7919 &+ 17))
        var stock: [Int] = []
        for g in Good.allCases {
            if kind == .ancient { stock.append(0); continue }
            if kind.produces.contains(g) { stock.append(60 + rng.int(90)) }
            else if kind.consumes.contains(g) { stock.append(rng.int(8)) }
            else { stock.append(8 + rng.int(30)) }
        }
        return StationMarket(stock: stock, pressure: Array(repeating: 1, count: Good.allCases.count))
    }

    static func quote(_ g: Good, kind: StationKind, market: StationMarket, seed: Int) -> MarketQuote {
        let produced = kind.produces.contains(g)
        let wanted = kind.consumes.contains(g)
        var factor = produced ? 0.62 : (wanted ? 1.38 : 1.0)
        if kind == .pirate { factor *= wanted ? 1.15 : 0.9 }
        let jitter = 0.92 + 0.16 * Double(hashFloat(seed, g.rawValue, 404))
        let p = g.basePrice * factor * jitter * market.pressure[g.rawValue]
        return MarketQuote(good: g, buy: max(1, Int((p * 1.06).rounded())), sell: max(1, Int((p * 0.94).rounded())),
                           stock: market.stock[g.rawValue], produced: produced, wanted: wanted)
    }

    /// Prices drift back to normal and stocks refill while the player is away.
    static func relax(_ m: inout StationMarket, kind: StationKind, seconds: Double) {
        let k = min(seconds / 600, 1)
        for g in Good.allCases {
            let i = g.rawValue
            m.pressure[i] += (1 - m.pressure[i]) * k
            let target = kind.produces.contains(g) ? 100 : (kind.consumes.contains(g) ? 3 : 20)
            m.stock[i] += Int((Double(target - m.stock[i]) * k).rounded())
        }
    }
}

// MARK: - Upgrades

enum UpgradeKind: Int, CaseIterable {
    case lasers, shield, hull, engine, cargo, cruise

    var name: String {
        switch self {
        case .lasers: return "Lasers"
        case .shield: return "Bouclier"
        case .hull: return "Coque"
        case .engine: return "Propulseurs"
        case .cargo: return "Soute"
        case .cruise: return "Moteur de croisière"
        }
    }

    var symbol: String {
        switch self {
        case .lasers: return "scope"
        case .shield: return "shield.lefthalf.filled"
        case .hull: return "hexagon.fill"
        case .engine: return "flame.fill"
        case .cargo: return "shippingbox.fill"
        case .cruise: return "forward.fill"
        }
    }

    static let maxLevel = 2

    /// Price of reaching `level` (1 or 2).
    func price(toLevel level: Int) -> Int {
        let table: [UpgradeKind: [Int]] = [
            .lasers: [0, 4500, 14000], .shield: [0, 4000, 12500], .hull: [0, 3500, 11000],
            .engine: [0, 3800, 12000], .cargo: [0, 3000, 9500], .cruise: [0, 5000, 15000],
        ]
        return table[self]?[min(max(level, 0), 2)] ?? 0
    }

    func summary(level: Int, hull: HullModel = .alcyon) -> String {
        let s = ShipStats(levels: Dictionary(uniqueKeysWithValues: UpgradeKind.allCases.map { ($0, $0 == self ? level : 0) }), hull: hull)
        switch self {
        case .lasers: return "\(Int(s.laserDamage)) dégâts par tir"
        case .shield: return "\(Int(s.maxShield)) points de bouclier"
        case .hull: return "\(Int(s.maxHull)) points de coque"
        case .engine: return "\(Int(s.maxSpeed)) m/s, virages plus vifs"
        case .cargo: return "\(s.cargo) unités de fret"
        case .cruise: return "jusqu'à \(Int(s.cruiseMax / 1000)) km/s en croisière"
        }
    }
}

struct ShipStats {
    var laserDamage: Float
    var maxShield: Float
    var maxHull: Float
    var maxSpeed: Float
    var accel: Float
    var turnRate: Float
    var cargo: Int
    var cruiseMax: Float
    var fireInterval: Float
    var missiles: Int

    /// Upgrade levels on top of a hull's own traits.
    init(levels: [UpgradeKind: Int], hull: HullModel = .alcyon) {
        func l(_ k: UpgradeKind) -> Int { min(max(levels[k] ?? 0, 0), 2) }
        let t = hull.traits
        let baseCargo: Int = [20, 45, 90][l(.cargo)]
        laserDamage = [9, 15, 24][l(.lasers)]
        maxShield = [100, 170, 280][l(.shield)]
        maxHull = [100, 160, 250][l(.hull)]
        maxSpeed = [210, 250, 300][l(.engine)]
        accel = [75, 95, 120][l(.engine)]
        turnRate = [1.3, 1.5, 1.75][l(.engine)]
        cruiseMax = [120_000, 220_000, 350_000][l(.cruise)]
        laserDamage *= t.laser
        maxShield *= t.shield
        maxHull *= t.hull
        maxSpeed *= t.speed
        accel *= t.accel
        turnRate *= t.turn
        cruiseMax *= t.cruise
        cargo = Int((Float(baseCargo) * t.cargo).rounded())
        fireInterval = t.fireInterval
        missiles = t.missiles
    }
}

// MARK: - Contracts

enum MissionKind: Int, Codable {
    case courier, supply, bounty

    var label: String {
        switch self {
        case .courier: return "Livraison"
        case .supply: return "Fret"
        case .bounty: return "Prime"
        }
    }

    var symbol: String {
        switch self {
        case .courier: return "envelope.fill"
        case .supply: return "shippingbox.fill"
        case .bounty: return "scope"
        }
    }
}

struct Mission: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: MissionKind
    var title: String
    var detail: String
    var reward: Int
    var system: Int
    var station: Int?
    var good: Good?
    var quantity: Int = 0
    var location: [Double]?
    var targetName: String
    var spawned = false

    var locationVector: double3? {
        guard let l = location, l.count == 3 else { return nil }
        return double3(l[0], l[1], l[2])
    }
}

enum Contracts {
    /// The pirate dreadnought guarding the Lanterne; its bounty is offered there and at military stations.
    static let leviathanName = "Le Léviathan"

    static let pirateNames = [
        "Vasco Ferraille", "la Hyène", "Margot Six-Doigts", "Capitaine Rouille", "les Frères Sorbier",
        "Bec-de-Lièvre", "Ysolde la Grise", "Tonnerre Mauduit", "la Veuve de Scorie", "Anselme Crochet",
    ]

    static let courierLines = [
        "Des pièces de rechange attendues à %@.",
        "Un pli scellé pour l'intendance de %@.",
        "Des semences sous vide pour les serres de %@.",
        "Un module médical à remettre au dispensaire de %@.",
        "Les archives d'un contrat de fret, à rendre en main propre à %@.",
    ]

    /// Offers on a station's board, stable for one visit.
    static func offers(system: Int, station: Int, visit: Int, cargo: Int) -> [Mission] {
        let sys = Galaxy.systems[system]
        var rng = SeededRandom(seed: UInt64(system * 1000 + station * 37 + visit * 7919 + 5))
        var result: [Mission] = []
        let here = sys.stations[station]
        if here.kind == .ancient { return [] }

        // Courier: same system or a neighbour.
        var targets: [(Int, Int)] = []
        for (i, s) in sys.stations.enumerated() where i != station && s.kind != .ancient { targets.append((system, i)) }
        for n in Galaxy.neighbours(system) where n != Galaxy.heart {
            for (i, s) in Galaxy.systems[n].stations.enumerated() where s.kind != .ancient { targets.append((n, i)) }
        }
        for _ in 0..<2 where !targets.isEmpty {
            let t = targets[rng.int(targets.count)]
            let dest = Galaxy.systems[t.0].stations[t.1].name
            let far = t.0 != system
            let reward = far ? 2600 + rng.int(1800) : 900 + rng.int(900)
            let where_ = far ? "\(dest) (\(Galaxy.systems[t.0].name))" : dest
            let line = String(format: rng.pick(courierLines), where_)
            result.append(Mission(kind: .courier, title: "Livraison pour \(dest)", detail: line, reward: reward,
                                  system: t.0, station: t.1, targetName: dest))
        }

        // Supply: a good wanted by another station of this system.
        let local = sys.stations.indices.filter { $0 != station && sys.stations[$0].kind != .ancient }
        if !local.isEmpty {
            let t = local[rng.int(local.count)]
            let wanted = Array(sys.stations[t].kind.consumes).sorted { $0.rawValue < $1.rawValue }
            if !wanted.isEmpty {
                let g = wanted[rng.int(wanted.count)]
                let q = min(max(4, 4 + rng.int(10)), max(cargo, 4))
                let reward = Int(Double(q) * g.basePrice * 1.55) + 300
                let dest = sys.stations[t].name
                result.append(Mission(kind: .supply, title: "\(q) \(g.name.lowercased()) pour \(dest)",
                                      detail: "\(dest) manque de \(g.name.lowercased()). Achetez-en où ils sont bon marché et livrez-les.",
                                      reward: reward, system: system, station: t, good: g, quantity: q, targetName: dest))
            }
        }

        // Bounty, in systems where pirates operate.
        if sys.pirates > 0 && !sys.bodies.isEmpty {
            let name = rng.pick(pirateNames)
            let b = rng.int(sys.bodies.count)
            let body = sys.bodies[b]
            let system_ = StarSystem(index: system)
            let dir = simd_normalize(double3(Double(rng.float(-1, 1)), Double(rng.float(-0.3, 0.3)), Double(rng.float(-1, 1))) + double3(0.001, 0, 0))
            let p = system_.bodyPos[b] + dir * (body.radius + 60_000 + Double(rng.float(0, 60_000)))
            let reward = 3200 + sys.pirates * 1200 + rng.int(1500)
            let wing = 2 + rng.int(2)
            result.append(Mission(kind: .bounty, title: "Prime : \(name)",
                                  detail: "Repéré près de \(body.name) avec \(wing) ailiers. La prime est versée dès la destruction de son vaisseau.",
                                  reward: reward, system: system, quantity: wing, location: [p.x, p.y, p.z], targetName: name))
        }

        // Le Léviathan, near Fanal in the Lanterne: offered at the Lanterne's honest outpost and at military stations.
        if (system == Galaxy.lanterne && here.kind != .pirate) || here.kind == .military {
            let lanterne = Galaxy.systems[Galaxy.lanterne]
            if let b = lanterne.bodies.firstIndex(where: { $0.ring != nil }) {
                let body = lanterne.bodies[b]
                let center = StarSystem(index: Galaxy.lanterne).bodyPos[b]
                let p = center + simd_normalize(double3(0.6, 0.12, -0.8)) * body.radius * 4.2
                result.append(Mission(kind: .bounty, title: "Prime : \(leviathanName)",
                                      detail: "Le cuirassé pirate qui garde la Lanterne rôde près de \(body.name). Quatre tourelles alimentent son bouclier : détruisez-les, puis la coque.",
                                      reward: 24_000, system: Galaxy.lanterne, quantity: 0, location: [p.x, p.y, p.z],
                                      targetName: leviathanName))
            }
        }
        return result
    }
}
