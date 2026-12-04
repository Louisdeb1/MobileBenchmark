import Foundation

/// Texts of the game (all in French).
enum Lore {
    static let pages: [(title: String, text: String)] = [
        ("Le dernier gardien",
         "Quand le dernier gardien quitta l'archipel, il souffla les sept flammes une à une. « Elles se rallumeront quand quelqu'un aura appris à écouter le vent », écrivit-il sur la porte du Phare du Levant."),
        ("Les éclats d'étoile",
         "Les anciens racontent qu'une étoile s'est brisée au-dessus de la mer. Ses éclats se sont posés sur les sommets, dans les forêts et sur les plages. Qui en porte plusieurs sent son souffle s'allonger."),
        ("Le langage des phares",
         "Chaque phare parle aux autres. Une flamme seule ne suffit pas à guider les navires ; sept flammes tissent un chemin de lumière d'une île à l'autre."),
        ("Carnet d'un cartographe",
         "J'ai compté plus de quarante îles, mais l'archipel change avec les marées. Depuis le sommet le plus haut, par temps clair, on voit les sept phares à la fois."),
        ("Les sanctuaires",
         "Les bâtisseurs ont posé des cercles de pierres sur les crêtes pour garder la mémoire du ciel. Une lueur bleue y dort encore ; elle se réveille au contact d'un voyageur."),
        ("Chanson de Brisemer",
         "« Hisse la voile au matin, suis le vent jusqu'au soir, quand la nuit tombe sur l'eau, cherche la flamme du phare. »"),
        ("La toile du planeur",
         "Les enfants de Ventbrise apprennent à voler avant de savoir nager. Une toile tendue, un peu de courage, et les falaises deviennent des chemins."),
    ]

    static let gliderColors: [(name: String, color: UInt32)] = [
        ("Toile de lin", 0xE8E0CC), ("Toile azur", 0x3E8ED0), ("Toile écarlate", 0xC8423A), ("Toile d'or", 0xE0B040),
    ]

    static let villagerLines: [String] = [
        "Les mouettes volent bas aujourd'hui. Le temps va tourner avant ce soir.",
        "On dit qu'un éclat d'étoile brille au sommet de la grande montagne.",
        "Saute d'une falaise et appuie une seconde fois sur Saut en l'air : ton planeur s'ouvre tout seul.",
        "Mon grand-père gardait un phare. Il disait que la mer ne pardonne pas l'obscurité.",
        "Les barques au ponton sont à tout le monde. Prends-en une si tu veux rejoindre les autres îles.",
        "La nuit, les lucioles dansent dans les prairies. C'est le meilleur moment pour se promener.",
        "Il paraît que les ruines cachent des coffres. Mon cousin y est allé une fois ; il est revenu avec une page de carnet et rien d'autre.",
        "Escalader les falaises fatigue vite. Repose-toi sur un replat avant de continuer.",
        "Quand il pleut, les rochers glissent. Fais attention en montagne.",
        "Les sanctuaires sur les crêtes donnent de l'endurance à ceux qui les éveillent.",
        "Regarde la carte : les régions que tu as parcourues s'y dessinent peu à peu.",
    ]

    static func elderLine(lighthouse: String?, direction: String?) -> String {
        guard let lighthouse, let direction else {
            return "Les sept phares brillent. Cette nuit, pour la première fois depuis le départ du gardien, les barques rentreront sans lanterne."
        }
        return "Le \(lighthouse), vers \(direction), est encore éteint. Par nuit claire, on devrait voir son faisceau d'ici."
    }

    static func direction(from: SIMD2<Float>, to: SIMD2<Float>) -> String {
        let d = to - from
        // World +Z is south, -Z is north, +X is east.
        let a = atan2(d.x, -d.y)
        let names = ["le nord", "le nord-est", "l'est", "le sud-est", "le sud", "le sud-ouest", "l'ouest", "le nord-ouest"]
        var i = Int((a / (2 * .pi) * 8).rounded())
        i = ((i % 8) + 8) % 8
        return names[i]
    }
}

/// Persistent progress.
struct SaveData: Codable {
    var version = 1
    var position: [Float] = []
    var yaw: Float = 0
    var timeOfDay: Float = 0.3
    var lit: Set<Int> = []
    var shards: Set<Int> = []
    var shrines: Set<Int> = []
    var chests: Set<Int> = []
    var lore: [Int] = []
    var gliderColors: [Int] = [0]
    var gliderColor = 0
    var revealedShards: Set<Int> = []
    var discoveredVillages: Set<Int> = []
    var discoveredRuins: Set<Int> = []
    var explored: Data = Data()
    var pin: [Float]? = nil
    var playTime: Double = 0
    var distanceWalked: Float = 0
    var distanceGlided: Float = 0
    var distanceSwum: Float = 0
    var distanceSailed: Float = 0
    var started = false
    var bestiary: [String]? = nil

    static var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("archipel-save.json")
    }

    static func load() -> SaveData? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SaveData.self, from: data)
    }

    func store() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }
}

/// Explored area of the map (fog of war), 256 × 256 cells.
struct FogOfWar {
    static let size = 256
    var cells: [UInt8]

    init(data: Data? = nil) {
        if let data, data.count == Self.size * Self.size {
            cells = [UInt8](data)
        } else {
            cells = [UInt8](repeating: 0, count: Self.size * Self.size)
        }
    }

    var data: Data { Data(cells) }

    /// Reveals a disc (world coordinates). Returns true when something new was revealed.
    @discardableResult
    mutating func reveal(x: Float, z: Float, radius: Float, worldSize: Float) -> Bool {
        let cell = worldSize / Float(Self.size)
        let cx = Int(x / cell), cz = Int(z / cell)
        let r = Int(radius / cell) + 1
        var changed = false
        let j0 = max(cz - r, 0), j1 = min(cz + r, Self.size - 1)
        let i0 = max(cx - r, 0), i1 = min(cx + r, Self.size - 1)
        guard j0 <= j1, i0 <= i1 else { return false }
        for j in j0...j1 {
            for i in i0...i1 {
                let dx = (Float(i) + 0.5) * cell - x, dz = (Float(j) + 0.5) * cell - z
                let d = sqrt(dx * dx + dz * dz)
                if d < radius {
                    let v = UInt8(min(255, Int((1 - max(0, d - radius * 0.7) / (radius * 0.3)) * 255)))
                    let k = j * Self.size + i
                    if v > cells[k] { cells[k] = v; changed = true }
                }
            }
        }
        return changed
    }

    func value(x: Float, z: Float, worldSize: Float) -> Float {
        let cell = worldSize / Float(Self.size)
        let i = min(max(Int(x / cell), 0), Self.size - 1), j = min(max(Int(z / cell), 0), Self.size - 1)
        return Float(cells[j * Self.size + i]) / 255
    }

    var exploredFraction: Float {
        Float(cells.reduce(0) { $0 + ($1 > 128 ? 1 : 0) }) / Float(cells.count)
    }
}

/// Every species the player can observe, with a hint telling where to look.
enum Bestiary {
    struct Entry: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let hint: String
    }

    static let entries: [Entry] = [
        Entry(id: "deer", name: "Cerf élaphe", symbol: "hare.fill", hint: "Prairies et lisières, en petites hardes."),
        Entry(id: "fox", name: "Renard roux", symbol: "pawprint.fill", hint: "Forêts, discret et solitaire."),
        Entry(id: "boar", name: "Sanglier", symbol: "pawprint.fill", hint: "Sous-bois, souvent en famille."),
        Entry(id: "rabbit", name: "Lapin de garenne", symbol: "hare.fill", hint: "Prairies dégagées."),
        Entry(id: "bear", name: "Ours brun", symbol: "pawprint.fill", hint: "Grandes forêts. Garde tes distances."),
        Entry(id: "wolf", name: "Loup gris", symbol: "pawprint.fill", hint: "Montagnes, en meute. On les entend la nuit."),
        Entry(id: "goat", name: "Bouquetin", symbol: "mountain.2.fill", hint: "Pentes rocheuses des montagnes."),
        Entry(id: "hedgehog", name: "Hérisson", symbol: "leaf.fill", hint: "Forêts, surtout au crépuscule."),
        Entry(id: "squirrel", name: "Écureuil roux", symbol: "tree.fill", hint: "Forêts, près des arbres."),
        Entry(id: "sheep", name: "Mouton", symbol: "cloud.fill", hint: "Pâturages des villages, toujours en troupeau."),
        Entry(id: "cow", name: "Vache", symbol: "pawprint.fill", hint: "Prés autour des fermes."),
        Entry(id: "horse", name: "Cheval", symbol: "figure.equestrian.sports", hint: "Grands prés des villages, là où il peut galoper."),
        Entry(id: "pig", name: "Cochon", symbol: "pawprint.fill", hint: "Autour des maisons."),
        Entry(id: "chicken", name: "Poule", symbol: "bird.fill", hint: "Dans chaque village, près des maisons."),
        Entry(id: "rooster", name: "Coq", symbol: "sunrise.fill", hint: "Il chante à l'aube dans les villages."),
        Entry(id: "dog", name: "Chien", symbol: "dog.fill", hint: "Les villages. Il suit volontiers les voyageurs."),
        Entry(id: "cat", name: "Chat", symbol: "cat.fill", hint: "Les ruelles des villages."),
        Entry(id: "duck", name: "Canard colvert", symbol: "bird.fill", hint: "Eaux calmes près des côtes, avec ses petits."),
        Entry(id: "heron", name: "Héron cendré", symbol: "bird.fill", hint: "Eaux peu profondes."),
        Entry(id: "flamingo", name: "Flamant rose", symbol: "bird.fill", hint: "Lagunes peu profondes, en colonie."),
        Entry(id: "crab", name: "Crabe", symbol: "ladybug.fill", hint: "Plages de sable."),
        Entry(id: "turtle", name: "Tortue marine", symbol: "tortoise.fill", hint: "Plages tranquilles et eaux côtières."),
        Entry(id: "seal", name: "Phoque", symbol: "fish.fill", hint: "Plages et rochers au bord de l'eau."),
        Entry(id: "dolphin", name: "Grand dauphin", symbol: "water.waves", hint: "Au large des côtes. Ils sautent !"),
        Entry(id: "whale", name: "Baleine à bosse", symbol: "water.waves", hint: "Haute mer. Guette son souffle."),
        Entry(id: "fishSchool", name: "Banc de sardines", symbol: "fish.fill", hint: "Sous l'eau claire des criques."),
        Entry(id: "salmon", name: "Saumon", symbol: "fish.fill", hint: "Il bondit hors de l'eau près des côtes."),
        Entry(id: "eagle", name: "Aigle royal", symbol: "bird.fill", hint: "Il plane au-dessus des sommets."),
        Entry(id: "owl", name: "Chouette hulotte", symbol: "moon.fill", hint: "Forêts, la nuit."),
        Entry(id: "bat", name: "Chauve-souris", symbol: "moon.stars.fill", hint: "La nuit, partout."),
        Entry(id: "gull", name: "Goéland", symbol: "bird.fill", hint: "Au-dessus des côtes."),
        Entry(id: "songbird", name: "Passereau", symbol: "bird", hint: "Au-dessus des prairies et des bois."),
        Entry(id: "butterfly", name: "Papillon", symbol: "sparkles", hint: "Prairies, par beau temps."),
        Entry(id: "firefly", name: "Luciole", symbol: "sparkle", hint: "Prairies, les nuits sans pluie."),
    ]

    static func name(_ id: String) -> String { entries.first { $0.id == id }?.name ?? id }
}

extension String {
    /// French typography: a narrow no-break space before ? ! : ; and inside « », so punctuation never wraps alone.
    var frenchSpacing: String {
        var out = self
        for mark in ["?", "!", ":", ";", "»"] {
            out = out.replacingOccurrences(of: " " + mark, with: "\u{202F}" + mark)
        }
        return out.replacingOccurrences(of: "« ", with: "«\u{202F}")
    }
}
