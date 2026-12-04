import Foundation
import simd

// The six star systems of Astral: their stars, worlds, stations, gates, belts and the five relics.
// Distances are in metres. The orbital plane is XZ, Y points "north".

enum BodyKind: Int {
    case terran = 0, desert = 1, ocean = 2, ice = 3, lava = 4, gas = 5, barren = 6, toxic = 7

    var label: String {
        switch self {
        case .terran: return "Monde tempéré"
        case .desert: return "Monde désertique"
        case .ocean: return "Monde océan"
        case .ice: return "Monde glacé"
        case .lava: return "Monde de lave"
        case .gas: return "Géante gazeuse"
        case .barren: return "Rocher stérile"
        case .toxic: return "Monde toxique"
        }
    }
}

struct RingDef {
    var inner: Float
    var outer: Float
    var color: UInt32
    var opacity: Float
}

struct BodyDef {
    var name: String
    var kind: BodyKind
    var radius: Double
    var parent: Int?
    var orbit: Double
    var angle: Double
    var palette: [UInt32]
    var seed: UInt32
    var blurb: String
    var seaLevel: Float = -1
    var clouds: Float = 0
    var cloudColor: UInt32 = 0xF2F4F8
    var atmosphere: UInt32? = nil
    var atmoThickness: Float = 0.045
    var glow: UInt32? = nil
    var glowStrength: Float = 0
    var cities: Float = 0
    var polarIce: Float = 0.12
    var craters: Float = 0
    var relief: Float = 0.05
    var ring: RingDef? = nil
    var spin: Float = 0.003
    var tilt: Float = 0.25
}

enum StationKind: Int, CaseIterable {
    case commerce, agri, mining, industry, research, refinery, military, pirate, ancient

    var label: String {
        switch self {
        case .commerce: return "Port marchand"
        case .agri: return "Station agricole"
        case .mining: return "Station minière"
        case .industry: return "Complexe industriel"
        case .research: return "Institut de recherche"
        case .refinery: return "Raffinerie"
        case .military: return "Base militaire"
        case .pirate: return "Repaire"
        case .ancient: return "Structure ancienne"
        }
    }

    var produces: Set<Good> {
        switch self {
        case .commerce: return [.luxuries]
        case .agri: return [.food, .water]
        case .mining: return [.ore, .crystals]
        case .industry: return [.alloys, .parts]
        case .research: return [.medicine]
        case .refinery: return [.water, .alloys]
        case .military: return []
        case .pirate: return [.luxuries, .crystals]
        case .ancient: return []
        }
    }

    var consumes: Set<Good> {
        switch self {
        case .commerce: return [.food, .medicine]
        case .agri: return [.parts, .alloys, .medicine]
        case .mining: return [.food, .water, .medicine, .parts]
        case .industry: return [.ore, .food, .water]
        case .research: return [.crystals, .parts, .water]
        case .refinery: return [.ore, .crystals]
        case .military: return [.food, .water, .medicine, .parts, .alloys]
        case .pirate: return [.medicine, .food, .parts]
        case .ancient: return []
        }
    }

    /// Accent colour of the station lights.
    var accent: UInt32 {
        switch self {
        case .commerce: return 0xFFC870
        case .agri: return 0x9CFF8A
        case .mining: return 0xFF9A4A
        case .industry: return 0xFFE070
        case .research: return 0x7AD8FF
        case .refinery: return 0x6AFFD8
        case .military: return 0x8AA8FF
        case .pirate: return 0xFF4A5A
        case .ancient: return 0xFFD9A0
        }
    }
}

struct StationDef {
    var name: String
    var kind: StationKind
    var parent: Int?
    /// Altitude above the parent's surface, or orbit radius around the star when there is no parent.
    var altitude: Double
    var angle: Double
    var elevation: Double
    var blurb: String
}

struct GateDef {
    var target: Int
    var orbit: Double
    var angle: Double
}

struct BeltDef {
    var name: String
    var radius: Double
    var width: Double
    var thickness: Double
    var density: Float
    var crystal: Float
    var color: UInt32
}

struct RelicDef {
    var name: String
    var parent: Int?
    var altitude: Double
    var angle: Double
    var elevation: Double
    var rumor: String
    var lore: String
}

struct StarDef {
    var name: String
    var radius: Double
    var color: UInt32
    var light: float3
}

struct HoleDef {
    var name: String
    var rs: Double
    var diskOuter: Float
    var diskNormal: float3
    var light: float3
}

struct SystemDef {
    var name: String
    var star: StarDef?
    var hole: HoleDef?
    var nebulaA: UInt32
    var nebulaB: UInt32
    var galaxy: UInt32
    var nebulaStrength: Float
    var galaxyStrength: Float
    var galaxyNormal: float3
    var bodies: [BodyDef]
    var stations: [StationDef]
    var gates: [GateDef]
    var belts: [BeltDef]
    var relic: RelicDef?
    var pirates: Int
    var police: Int
    var mapPosition: float2
    var blurb: String
}

private func body(_ name: String, _ kind: BodyKind, radius: Double, parent: Int? = nil, orbit: Double, angle: Double,
                  palette: [UInt32], seed: UInt32, _ blurb: String, _ configure: (inout BodyDef) -> Void = { _ in }) -> BodyDef {
    var b = BodyDef(name: name, kind: kind, radius: radius, parent: parent, orbit: orbit, angle: angle,
                    palette: palette, seed: seed, blurb: blurb)
    configure(&b)
    return b
}

enum Galaxy {
    static let startSystem = 0
    static let heart = 5
    static let lanterne = 4

    static let systems: [SystemDef] = [aube, corail, fournaise, givre, lanterne_, coeur]

    /// Gate links, both ways.
    static func neighbours(_ s: Int) -> [Int] { systems[s].gates.map(\.target) }

    /// Shortest route between two systems (list of systems after the start), or nil.
    static func route(from a: Int, to b: Int) -> [Int]? {
        if a == b { return [] }
        var previous: [Int: Int] = [a: a]
        var queue = [a]
        while !queue.isEmpty {
            let s = queue.removeFirst()
            for n in neighbours(s) where previous[n] == nil {
                previous[n] = s
                if n == b {
                    var path = [b]
                    var c = b
                    while let p = previous[c], p != a { path.insert(p, at: 0); c = p }
                    return path
                }
                queue.append(n)
            }
        }
        return nil
    }

    // MARK: Aube

    static let aube = SystemDef(
        name: "Aube",
        star: StarDef(name: "Aube", radius: 260_000, color: 0xFFF1D6, light: float3(3.0, 2.85, 2.6)),
        hole: nil,
        nebulaA: 0x2B3F8C, nebulaB: 0x7A4FA8, galaxy: 0xC8C0E8,
        nebulaStrength: 0.45, galaxyStrength: 0.9, galaxyNormal: float3(0.3, 0.9, 0.2),
        bodies: [
            body("Cendre", .barren, radius: 22_000, orbit: 1_700_000, angle: 2.4,
                 palette: [0x6E625A, 0x9A8C80, 0x4A403A, 0xB8AEA4], seed: 11,
                 "Roche calcinée trop proche de l'étoile. Les mineurs n'y travaillent que du côté nuit.") {
                $0.craters = 1; $0.relief = 0.08; $0.spin = 0.001
            },
            body("Néria", .terran, radius: 62_000, orbit: 3_400_000, angle: 0.6,
                 palette: [0x0F3D6E, 0x3F7A3A, 0xB49A6A, 0xEDEFF2], seed: 12,
                 "Le monde-jardin d'Aube. La nuit, ses villes côtières dessinent les contours des continents.") {
                $0.seaLevel = 0.53; $0.clouds = 0.55; $0.atmosphere = 0x5A9CFF; $0.atmoThickness = 0.05
                $0.glow = 0xFFC27A; $0.glowStrength = 2.2; $0.cities = 0.9; $0.polarIce = 0.14; $0.relief = 0.06
            },
            body("Lys", .barren, radius: 13_000, parent: 1, orbit: 240_000, angle: 2.0,
                 palette: [0x8A8680, 0xB0ACA6, 0x5E5A56, 0xD0CCC6], seed: 13,
                 "Petite lune grise de Néria, criblée de cratères.") { $0.craters = 1; $0.relief = 0.08 },
            body("Ombel", .gas, radius: 150_000, orbit: 7_600_000, angle: 3.6,
                 palette: [0xC9A57A, 0xE8D7B5, 0x9C6B45, 0xD9734A], seed: 14,
                 "Géante de sable et de crème. Ses anneaux fournissent la glace de tout le système.") {
                $0.atmosphere = 0xE0C9A0; $0.atmoThickness = 0.025; $0.spin = 0.006
                $0.ring = RingDef(inner: 1.35, outer: 2.3, color: 0xCDB89A, opacity: 0.85); $0.tilt = 0.35
            },
            body("Tessé", .ice, radius: 19_000, parent: 3, orbit: 520_000, angle: 4.0,
                 palette: [0xDDE8F0, 0xB8CCDA, 0x6E93B8, 0xFFFFFF], seed: 15,
                 "Lune de glace d'Ombel, fendue par les marées de la géante.") { $0.craters = 0.5 },
        ],
        stations: [
            StationDef(name: "Port-Aube", kind: .commerce, parent: 1, altitude: 32_000, angle: 0.9, elevation: 0.05,
                       blurb: "Grand port orbital de Néria. La moitié du fret d'Aube passe par ses quais."),
            StationDef(name: "Forge d'Ombel", kind: .industry, parent: 3, altitude: 420_000, angle: 1.2, elevation: 0.15,
                       blurb: "Fonderies en orbite haute d'Ombel. On y coule les alliages avec la glace des anneaux."),
            StationDef(name: "Carrière de Vey", kind: .mining, parent: nil, altitude: 5_300_000, angle: 4.4, elevation: 0,
                       blurb: "Station minière ancrée dans la ceinture de Vey. Ici, on paie le minerai comptant."),
        ],
        gates: [GateDef(target: 1, orbit: 10_200_000, angle: 1.1), GateDef(target: 2, orbit: 9_800_000, angle: 4.9)],
        belts: [BeltDef(name: "Ceinture de Vey", radius: 5_300_000, width: 260_000, thickness: 22_000,
                        density: 1.0, crystal: 0.04, color: 0x8A7E70)],
        relic: RelicDef(name: "Épave du Sillon", parent: nil, altitude: 5_330_000, angle: 1.25, elevation: 0.002,
                        rumor: "Un mineur de Vey jure avoir croisé une coque sans soudures dans la ceinture, à l'opposé de la Carrière. Elle ne renvoie aucun écho radar.",
                        lore: "Fragment I. La coque ne porte aucune soudure : elle a été cultivée, pas assemblée. L'ordinateur de bord traduit une seule phrase de sa mémoire : « Nous avons compté les étoiles qui tombaient vers l'Œil. »"),
        pirates: 1, police: 3,
        mapPosition: float2(0.2, 0.62),
        blurb: "Le système natal : une étoile jaune, un monde-jardin et beaucoup de trafic."
    )

    // MARK: Corail

    static let corail = SystemDef(
        name: "Corail",
        star: StarDef(name: "Corail", radius: 230_000, color: 0xFFD2A0, light: float3(3.1, 2.5, 1.9)),
        hole: nil,
        nebulaA: 0xB8505A, nebulaB: 0x2F8C8A, galaxy: 0xF0D0C0,
        nebulaStrength: 0.6, galaxyStrength: 0.7, galaxyNormal: float3(-0.5, 0.8, 0.3),
        bodies: [
            body("Ilo", .ocean, radius: 70_000, orbit: 2_900_000, angle: 5.5,
                 palette: [0x0B4A6E, 0x3D8A55, 0xC9B27A, 0xF0F0F0], seed: 21,
                 "Un océan sans rivage, à quelques archipels près. Les fermes flottantes nourrissent trois systèmes.") {
                $0.seaLevel = 0.68; $0.clouds = 0.65; $0.atmosphere = 0x6CB4FF; $0.atmoThickness = 0.055
                $0.glow = 0xFFD08A; $0.glowStrength = 1.6; $0.cities = 0.5; $0.polarIce = 0.1
            },
            body("Écume", .ice, radius: 11_000, parent: 0, orbit: 200_000, angle: 1.0,
                 palette: [0xE6EEF4, 0xC2D4E2, 0x7EA2C2, 0xFFFFFF], seed: 22,
                 "Minuscule lune de glace d'Ilo. Des pêcheurs de glace y campent.") { $0.craters = 0.6 },
            body("Dune", .desert, radius: 48_000, orbit: 4_600_000, angle: 2.3,
                 palette: [0x6B3E26, 0xC98A4E, 0xE7C08A, 0xF2E8DA], seed: 23,
                 "Désert rouge balayé de tempêtes de poussière. Ses canyons cachent des filons de cristal.") {
                $0.clouds = 0.25; $0.cloudColor = 0xD9B48A; $0.atmosphere = 0xE3A26A; $0.atmoThickness = 0.03
                $0.craters = 0.4; $0.polarIce = 0.06; $0.relief = 0.07
            },
            body("Varech", .gas, radius: 120_000, orbit: 8_200_000, angle: 0.4,
                 palette: [0x2E7F7A, 0x8FD1C0, 0x1D4E5A, 0xE6F2D8], seed: 24,
                 "Géante vert d'eau. Ses vents emportent des nuages d'ammoniac plus grands que Néria.") {
                $0.atmosphere = 0x8FE0D0; $0.atmoThickness = 0.02; $0.spin = 0.005
            },
        ],
        stations: [
            StationDef(name: "Havre d'Ilo", kind: .agri, parent: 0, altitude: 28_000, angle: 1.8, elevation: -0.04,
                       blurb: "Les silos d'Ilo. L'eau douce et les vivres partent d'ici vers toute la région."),
            StationDef(name: "Station Dune", kind: .mining, parent: 2, altitude: 22_000, angle: 4.0, elevation: 0.1,
                       blurb: "Avant-poste poussiéreux au-dessus des canyons de Dune."),
            StationDef(name: "Comptoir Varech", kind: .refinery, parent: 3, altitude: 160_000, angle: 2.6, elevation: 0.05,
                       blurb: "Raffinerie qui écume la haute atmosphère de Varech."),
        ],
        gates: [GateDef(target: 0, orbit: 9_600_000, angle: 3.3), GateDef(target: 3, orbit: 10_400_000, angle: 5.9)],
        belts: [BeltDef(name: "Récif de Corail", radius: 6_300_000, width: 200_000, thickness: 18_000,
                        density: 0.8, crystal: 0.08, color: 0x8C6A5A)],
        relic: RelicDef(name: "Phare noir", parent: 3, altitude: 900_000, angle: 4.8, elevation: 0.6,
                        rumor: "Les pêcheurs de glace d'Écume parlent d'une lumière noire au-dessus de Varech, très haut, loin du plan des orbites.",
                        lore: "Fragment II. Un phare qui n'émet rien. Il boit la lumière d'une seule étoile et consigne chacune de ses variations. Les relevés couvrent onze mille ans."),
        pirates: 1, police: 2,
        mapPosition: float2(0.42, 0.8),
        blurb: "Une étoile orange, un monde-océan et les meilleures fermes de la région."
    )

    // MARK: Fournaise

    static let fournaise = SystemDef(
        name: "Fournaise",
        star: StarDef(name: "Fournaise", radius: 520_000, color: 0xFFB27A, light: float3(3.2, 2.1, 1.3)),
        hole: nil,
        nebulaA: 0x8C2A1A, nebulaB: 0xD9822B, galaxy: 0xFFD0A0,
        nebulaStrength: 0.7, galaxyStrength: 0.6, galaxyNormal: float3(0.6, 0.7, -0.4),
        bodies: [
            body("Brasier", .lava, radius: 44_000, orbit: 2_600_000, angle: 1.0,
                 palette: [0x1E1A1A, 0x3A332F, 0x5A1C0A, 0x2A2420], seed: 31,
                 "La croûte de Brasier se reforme chaque nuit et se rompt chaque matin.") {
                $0.glow = 0xFF6A1A; $0.glowStrength = 6; $0.clouds = 0.3; $0.cloudColor = 0x3A3434
                $0.atmosphere = 0xFF8050; $0.atmoThickness = 0.03; $0.relief = 0.07
            },
            body("Scorie", .barren, radius: 30_000, orbit: 4_100_000, angle: 3.9,
                 palette: [0x5A4C44, 0x7E6E62, 0x3E3430, 0x9A8A7E], seed: 32,
                 "Un caillou noir et riche en métaux. Le Puits y descend à plus de dix kilomètres.") {
                $0.craters = 1; $0.relief = 0.09
            },
            body("Calcine", .gas, radius: 135_000, orbit: 7_000_000, angle: 5.4,
                 palette: [0x8A4A2A, 0xC98B5A, 0x5A2A1A, 0xE8B080], seed: 33,
                 "Géante rouillée aux anneaux sombres.") {
                $0.atmosphere = 0xE8A070; $0.atmoThickness = 0.02
                $0.ring = RingDef(inner: 1.5, outer: 2.0, color: 0x9A6A4A, opacity: 0.6); $0.tilt = 0.2
            },
        ],
        stations: [
            StationDef(name: "Fonderie Brasier", kind: .industry, parent: 0, altitude: 30_000, angle: 2.2, elevation: 0.02,
                       blurb: "Ses creusets sont chauffés par la lave de Brasier, captée depuis l'orbite."),
            StationDef(name: "Puits de Scorie", kind: .mining, parent: 1, altitude: 18_000, angle: 0.7, elevation: 0.08,
                       blurb: "Tête de mine orbitale. L'ascenseur remonte du minerai jour et nuit."),
            StationDef(name: "Halte Calcine", kind: .commerce, parent: 2, altitude: 380_000, angle: 1.4, elevation: 0.12,
                       blurb: "Relais marchand où se croisent les convois d'Aube et de la Lanterne."),
        ],
        gates: [GateDef(target: 0, orbit: 9_200_000, angle: 2.0), GateDef(target: 4, orbit: 9_900_000, angle: 5.0)],
        belts: [BeltDef(name: "Couronne de Scories", radius: 5_200_000, width: 320_000, thickness: 26_000,
                        density: 1.3, crystal: 0.1, color: 0x6E5446)],
        relic: RelicDef(name: "Coque d'Astre", parent: nil, altitude: 5_220_000, angle: 2.25, elevation: -0.002,
                        rumor: "Au Puits de Scorie, on raconte qu'une épave très ancienne est prise dans la Couronne, presque à l'opposé de Calcine.",
                        lore: "Fragment III. Des quartiers d'équipage pour des êtres deux fois plus grands que nous. Sur une cloison, une carte : six étoiles reliées par des traits, et la sixième n'a pas de lumière."),
        pirates: 2, police: 1,
        mapPosition: float2(0.34, 0.3),
        blurb: "Une géante rouge, de la lave et du métal. Les pirates rôdent dans la Couronne."
    )

    // MARK: Givre

    static let givre = SystemDef(
        name: "Givre",
        star: StarDef(name: "Givre", radius: 200_000, color: 0xD8E6FF, light: float3(2.5, 2.8, 3.3)),
        hole: nil,
        nebulaA: 0x2A6A9A, nebulaB: 0x9AE0F0, galaxy: 0xD0E8FF,
        nebulaStrength: 0.55, galaxyStrength: 1.0, galaxyNormal: float3(-0.2, 0.6, 0.8),
        bodies: [
            body("Boréa", .terran, radius: 58_000, orbit: 3_600_000, angle: 4.2,
                 palette: [0x163A5A, 0x5A7A5A, 0x8A8A7A, 0xF2F6FA], seed: 41,
                 "Monde froid aux calottes immenses. Ses villes se serrent le long de l'équateur.") {
                $0.seaLevel = 0.5; $0.clouds = 0.6; $0.atmosphere = 0x7AB0FF; $0.atmoThickness = 0.05
                $0.glow = 0xBFD8FF; $0.glowStrength = 1.6; $0.cities = 0.6; $0.polarIce = 0.38
            },
            body("Opale", .ice, radius: 40_000, orbit: 5_100_000, angle: 1.5,
                 palette: [0xE6F0F8, 0xBCD4E6, 0x4E86B8, 0xFFFFFF], seed: 42,
                 "Monde de glace sous une brume légère. Les fissures bleues font des centaines de kilomètres.") {
                $0.atmosphere = 0xA8D8FF; $0.atmoThickness = 0.025; $0.clouds = 0.2; $0.craters = 0.3
            },
            body("Azur", .gas, radius: 160_000, orbit: 8_800_000, angle: 2.9,
                 palette: [0x2A5AA8, 0x8FB8E8, 0x1A3A78, 0xE0F0FF], seed: 43,
                 "Géante bleue, la plus belle de la région selon les guides. Ses anneaux sont de glace pure.") {
                $0.atmosphere = 0x9AC8FF; $0.atmoThickness = 0.02
                $0.ring = RingDef(inner: 1.4, outer: 2.6, color: 0xC8DAF0, opacity: 0.9); $0.tilt = 0.45
            },
            body("Névé", .ice, radius: 15_000, parent: 2, orbit: 600_000, angle: 0.5,
                 palette: [0xD8E2EA, 0xA8BCCC, 0x5A7A98, 0xF4F8FC], seed: 44,
                 "Petite lune d'Azur. L'Institut Boréa y étudiait la glace profonde.") { $0.craters = 0.8 },
        ],
        stations: [
            StationDef(name: "Institut Boréa", kind: .research, parent: 0, altitude: 30_000, angle: 0.4, elevation: 0.06,
                       blurb: "Laboratoires en orbite polaire. On y paie cher les cristaux bien taillés."),
            StationDef(name: "Relais Opale", kind: .mining, parent: 1, altitude: 20_000, angle: 3.3, elevation: -0.05,
                       blurb: "Station de forage. On extrait de la glace d'Opale une eau très pure."),
            StationDef(name: "Bastion Azur", kind: .military, parent: 2, altitude: 480_000, angle: 5.0, elevation: 0.1,
                       blurb: "Base de la flotte de patrouille. Elle achète au prix fort tout ce qui la ravitaille."),
        ],
        gates: [GateDef(target: 1, orbit: 10_000_000, angle: 0.6), GateDef(target: 4, orbit: 10_600_000, angle: 3.8)],
        belts: [BeltDef(name: "Anneau de Glace", radius: 6_500_000, width: 240_000, thickness: 20_000,
                        density: 0.8, crystal: 0.18, color: 0xA8B8C8)],
        relic: RelicDef(name: "Sonde Mémoire", parent: 3, altitude: 40_000, angle: 2.7, elevation: 0.3,
                        rumor: "L'Institut Boréa a perdu le contact d'une sonde qui étudiait Névé, la petite lune d'Azur. Elle aurait trouvé quelque chose de plus vieux qu'elle.",
                        lore: "Fragment IV. La sonde de l'Institut s'est posée contre une balise des Veilleurs, puis s'est tue. La balise, elle, parle encore : elle répète une position au-delà de la Lanterne."),
        pirates: 1, police: 2,
        mapPosition: float2(0.66, 0.64),
        blurb: "Une étoile blanc-bleu, des glaces et la flotte de patrouille."
    )

    // MARK: Lanterne

    static let lanterne_ = SystemDef(
        name: "Lanterne",
        star: StarDef(name: "Lanterne", radius: 240_000, color: 0xEFFFD0, light: float3(2.7, 3.0, 2.3)),
        hole: nil,
        nebulaA: 0x1A7A4A, nebulaB: 0x7A3AA0, galaxy: 0xE0F0D0,
        nebulaStrength: 0.65, galaxyStrength: 0.8, galaxyNormal: float3(0.7, 0.5, 0.5),
        bodies: [
            body("Mirage", .toxic, radius: 52_000, orbit: 3_000_000, angle: 2.0,
                 palette: [0x5A6A1A, 0x8A7A3A, 0xB8A060, 0xD8D0A0], seed: 51,
                 "Mers d'acide et ciel jaune. Seuls quelques avant-postes tiennent en orbite.") {
                $0.seaLevel = 0.5; $0.clouds = 0.75; $0.cloudColor = 0xE8E0A0; $0.atmosphere = 0xC8E060
                $0.atmoThickness = 0.06; $0.glow = 0xFFB060; $0.glowStrength = 0.8; $0.cities = 0.2; $0.polarIce = 0
            },
            body("Fanal", .gas, radius: 170_000, orbit: 6_600_000, angle: 4.6,
                 palette: [0x5A3A8A, 0xB88AD8, 0x2A1A5A, 0xF0C0E0], seed: 52,
                 "Géante violette ceinte d'anneaux immenses. Le Refuge se cache dans son ombre.") {
                $0.atmosphere = 0xC09AF0; $0.atmoThickness = 0.02
                $0.ring = RingDef(inner: 1.3, outer: 2.8, color: 0xD0B0E0, opacity: 0.9); $0.tilt = 0.3
            },
            body("Écho", .barren, radius: 20_000, parent: 1, orbit: 700_000, angle: 2.2,
                 palette: [0x5E5A62, 0x8A8690, 0x3E3A42, 0xB0ACB4], seed: 53,
                 "Lune morte de Fanal.") { $0.craters = 1 },
        ],
        stations: [
            StationDef(name: "Refuge du Fanal", kind: .pirate, parent: 1, altitude: 520_000, angle: 0.8, elevation: -0.08,
                       blurb: "Repaire sans loi. On y vend tout ce qui a été volé ailleurs, sans poser de questions."),
            StationDef(name: "Avant-poste Mirage", kind: .commerce, parent: 0, altitude: 26_000, angle: 5.1, elevation: 0.04,
                       blurb: "Le dernier comptoir honnête avant le Cœur."),
        ],
        gates: [GateDef(target: 2, orbit: 9_400_000, angle: 0.9), GateDef(target: 3, orbit: 9_700_000, angle: 2.9),
                GateDef(target: 5, orbit: 11_500_000, angle: 5.6)],
        belts: [BeltDef(name: "Les Brisants", radius: 4_800_000, width: 420_000, thickness: 30_000,
                        density: 1.4, crystal: 0.12, color: 0x6A6A5A)],
        relic: RelicDef(name: "Arche brisée", parent: nil, altitude: 4_820_000, angle: 3.5, elevation: 0.004,
                        rumor: "Au Refuge, personne ne s'approche d'un recoin des Brisants, à l'opposé de Fanal : une arche de métal y flotte et les radars s'y affolent.",
                        lore: "Fragment V. L'arche était une porte. Avec les quatre autres fragments, le code est complet : la porte de la Lanterne vers le Cœur s'ouvrira pour vous."),
        pirates: 3, police: 0,
        mapPosition: float2(0.6, 0.2),
        blurb: "Une étoile pâle, un repaire de pirates et la porte scellée du Cœur."
    )

    // MARK: Le Cœur

    static let coeur = SystemDef(
        name: "Le Cœur",
        star: nil,
        hole: HoleDef(name: "l'Œil", rs: 40_000, diskOuter: 12, diskNormal: simd_normalize(float3(0.25, 1, 0.12)),
                      light: float3(2.6, 2.0, 1.5)),
        nebulaA: 0x3A1A6A, nebulaB: 0xD08A3A, galaxy: 0xF0D8B0,
        nebulaStrength: 0.85, galaxyStrength: 1.2, galaxyNormal: float3(0.1, 0.4, 0.9),
        bodies: [
            body("Veille", .barren, radius: 26_000, orbit: 2_600_000, angle: 1.2,
                 palette: [0x2A2830, 0x403C48, 0x1A181E, 0x58545E], seed: 61,
                 "Planète errante capturée par l'Œil. Rien n'y vit.") { $0.craters = 1 },
        ],
        stations: [
            StationDef(name: "La Vigie", kind: .ancient, parent: nil, altitude: 1_500_000, angle: 0.3, elevation: 0.02,
                       blurb: "L'observatoire des Veilleurs, tourné vers l'Œil depuis onze mille ans."),
        ],
        gates: [GateDef(target: 4, orbit: 3_200_000, angle: 3.4)],
        belts: [BeltDef(name: "Anneau des Naufrages", radius: 2_000_000, width: 120_000, thickness: 10_000,
                        density: 0.6, crystal: 0.35, color: 0x5A5060)],
        relic: nil,
        pirates: 0, police: 0,
        mapPosition: float2(0.86, 0.12),
        blurb: "Pas d'étoile : un trou noir, l'Œil, et l'anneau de lumière qui tourne autour."
    )

    static let endingText = "La Vigie est vide depuis longtemps, mais ses instruments tournent toujours vers l'Œil. Les Veilleurs n'ont laissé ni armes ni trésors : seulement onze mille ans de mesures, et une place libre devant les écrans."
}

/// A star system with its positions resolved (immutable during play: orbits do not move).
final class StarSystem {
    let index: Int
    let def: SystemDef
    private(set) var bodyPos: [double3] = []
    private(set) var stationPos: [double3] = []
    private(set) var stationAxis: [float3] = []
    private(set) var gatePos: [double3] = []
    private(set) var gateAxis: [float3] = []
    private(set) var relicPos: double3?

    init(index: Int) {
        self.index = index
        def = Galaxy.systems[index]
        for i in def.bodies.indices { bodyPos.append(computeBody(i)) }
        for s in def.stations {
            let center = s.parent.map { bodyPos[$0] } ?? .zero
            let r = s.parent.map { def.bodies[$0].radius + s.altitude } ?? s.altitude
            let p = center + orbitPoint(radius: r, angle: s.angle, elevation: s.elevation)
            stationPos.append(p)
            // The docking bay faces away from the parent body.
            stationAxis.append(simd_normalize(f3(p - center) + float3(0, 0.0001, 0)))
        }
        for g in def.gates {
            let p = orbitPoint(radius: g.orbit, angle: g.angle, elevation: 0.01)
            gatePos.append(p)
            gateAxis.append(simd_normalize(f3(-p)))
        }
        if let r = def.relic {
            let center = r.parent.map { bodyPos[$0] } ?? .zero
            let radius = r.parent.map { def.bodies[$0].radius + r.altitude } ?? r.altitude
            relicPos = center + orbitPoint(radius: radius, angle: r.angle, elevation: r.elevation)
        }
    }

    private func computeBody(_ i: Int) -> double3 {
        let b = def.bodies[i]
        if let p = b.parent {
            return computeBody(p) + orbitPoint(radius: b.orbit, angle: b.angle, elevation: 0.06)
        }
        return orbitPoint(radius: b.orbit, angle: b.angle)
    }

    /// Radius of the star or of the black hole's danger zone.
    var centralRadius: Double {
        if let s = def.star { return s.radius }
        if let h = def.hole { return h.rs * 3 }
        return 0
    }

    /// Top of a body's atmosphere (or its surface).
    func ceiling(_ i: Int) -> Double {
        let b = def.bodies[i]
        return b.radius * (1 + Double(b.atmosphere == nil ? 0 : b.atmoThickness)) + 1500
    }

    /// Closest body surface to a point (the star counts as body -1).
    func nearestSurface(to p: double3) -> (index: Int, distance: Double) {
        var best = (index: -1, distance: simd_length(p) - centralRadius)
        for i in def.bodies.indices {
            let d = simd_length(p - bodyPos[i]) - def.bodies[i].radius
            if d < best.distance { best = (i, d) }
        }
        return best
    }

    /// Docking approach point in front of a station's bay.
    func dockPoint(_ i: Int) -> double3 {
        stationPos[i] + d3(stationAxis[i]) * StationGeometry.dockOffset
    }
}

/// Dimensions shared by the station meshes, the colliders and docking.
enum StationGeometry {
    static let hubRadius: Float = 95
    static let hubHalfLength: Float = 230
    static let ringRadius: Float = 430
    static let ringTube: Float = 42
    static let dockOffset: Double = 340
    static let dockRange: Double = 650
}

/// Dimensions of the jump gates.
enum GateGeometry {
    static let radius: Float = 280
    static let tube: Float = 26
}
