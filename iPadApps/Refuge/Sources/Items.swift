import Foundation

enum ItemCategory {
    case resource, food, tool, equipment
}

/// Everything the player can carry.
enum Item: String, Codable, CaseIterable, Identifiable {
    case wood, stone, fiber, flint, rope, berries, mushroom, rawMeat, cookedMeat, hide, fur, ironOre, iron, arrow, bandage
    case stoneAxe, stonePick, spear, bow, torch, ironAxe, ironPick, furCoat

    var id: String { rawValue }

    var name: String {
        switch self {
        case .wood: return "Bois"
        case .stone: return "Pierre"
        case .fiber: return "Fibres"
        case .flint: return "Silex"
        case .rope: return "Corde"
        case .berries: return "Baies"
        case .mushroom: return "Champignon"
        case .rawMeat: return "Viande crue"
        case .cookedMeat: return "Viande grillée"
        case .hide: return "Cuir"
        case .fur: return "Fourrure"
        case .ironOre: return "Minerai de fer"
        case .iron: return "Lingot de fer"
        case .arrow: return "Flèche"
        case .bandage: return "Bandage"
        case .stoneAxe: return "Hache de pierre"
        case .stonePick: return "Pioche de pierre"
        case .spear: return "Lance"
        case .bow: return "Arc"
        case .torch: return "Torche"
        case .ironAxe: return "Hache de fer"
        case .ironPick: return "Pioche de fer"
        case .furCoat: return "Manteau de fourrure"
        }
    }

    var symbol: String {
        switch self {
        case .wood: return "tree.fill"
        case .stone: return "circle.hexagongrid.fill"
        case .fiber: return "leaf.fill"
        case .flint: return "triangle.fill"
        case .rope: return "lasso"
        case .berries: return "circle.grid.3x3.fill"
        case .mushroom: return "umbrella.fill"
        case .rawMeat: return "fork.knife"
        case .cookedMeat: return "flame.fill"
        case .hide: return "square.fill"
        case .fur: return "pawprint.fill"
        case .ironOre: return "mountain.2.fill"
        case .iron: return "rectangle.fill"
        case .arrow: return "arrow.up.right"
        case .bandage: return "bandage.fill"
        case .stoneAxe, .ironAxe: return "hammer.fill"
        case .stonePick, .ironPick: return "wrench.and.screwdriver.fill"
        case .spear: return "line.diagonal.arrow"
        case .bow: return "scope"
        case .torch: return "flame"
        case .furCoat: return "tshirt.fill"
        }
    }

    var category: ItemCategory {
        switch self {
        case .berries, .mushroom, .rawMeat, .cookedMeat: return .food
        case .stoneAxe, .stonePick, .spear, .bow, .torch, .ironAxe, .ironPick: return .tool
        case .furCoat, .bandage: return .equipment
        default: return .resource
        }
    }

    /// Hunger restored when eaten.
    var food: Float {
        switch self {
        case .berries: return 7
        case .mushroom: return 5
        case .rawMeat: return 10
        case .cookedMeat: return 34
        default: return 0
        }
    }

    /// Damage dealt by the tool in melee.
    var damage: Float {
        switch self {
        case .spear: return 34
        case .ironAxe: return 30
        case .stoneAxe: return 20
        case .ironPick: return 22
        case .stonePick: return 15
        case .torch: return 12
        default: return 7
        }
    }

    /// Harvest power against trees (0 = cannot fell trees).
    var chopPower: Int {
        switch self {
        case .ironAxe: return 3
        case .stoneAxe: return 2
        default: return 0
        }
    }

    /// Harvest power against rocks and ore.
    var minePower: Int {
        switch self {
        case .ironPick: return 3
        case .stonePick: return 2
        default: return 0
        }
    }

    var isTool: Bool { category == .tool }
}

struct Recipe: Identifiable {
    let id: String
    let output: Item
    let count: Int
    let cost: [(Item, Int)]
    let station: Station?

    enum Station: String {
        case campfire = "Feu de camp", workbench = "Établi", furnace = "Four"
    }
}

enum Recipes {
    static let all: [Recipe] = [
        Recipe(id: "rope", output: .rope, count: 1, cost: [(.fiber, 3)], station: nil),
        Recipe(id: "torch", output: .torch, count: 1, cost: [(.wood, 1), (.fiber, 2)], station: nil),
        Recipe(id: "stoneAxe", output: .stoneAxe, count: 1, cost: [(.wood, 3), (.stone, 2), (.rope, 1)], station: nil),
        Recipe(id: "stonePick", output: .stonePick, count: 1, cost: [(.wood, 3), (.stone, 3), (.rope, 1)], station: nil),
        Recipe(id: "spear", output: .spear, count: 1, cost: [(.wood, 4), (.flint, 1), (.rope, 1)], station: nil),
        Recipe(id: "bandage", output: .bandage, count: 1, cost: [(.fiber, 4)], station: nil),
        Recipe(id: "cook", output: .cookedMeat, count: 1, cost: [(.rawMeat, 1)], station: .campfire),
        Recipe(id: "bow", output: .bow, count: 1, cost: [(.wood, 4), (.rope, 3)], station: .workbench),
        Recipe(id: "arrows", output: .arrow, count: 5, cost: [(.wood, 2), (.flint, 1), (.fiber, 1)], station: .workbench),
        Recipe(id: "coat", output: .furCoat, count: 1, cost: [(.fur, 4), (.rope, 2), (.hide, 2)], station: .workbench),
        Recipe(id: "iron", output: .iron, count: 1, cost: [(.ironOre, 2), (.wood, 1)], station: .furnace),
        Recipe(id: "ironAxe", output: .ironAxe, count: 1, cost: [(.iron, 2), (.wood, 2), (.hide, 1)], station: .workbench),
        Recipe(id: "ironPick", output: .ironPick, count: 1, cost: [(.iron, 3), (.wood, 2), (.hide, 1)], station: .workbench),
    ]
}

/// Buildable structures.
enum PieceKind: String, Codable, CaseIterable, Identifiable {
    case foundation, wall, door, window, roof, campfire, workbench, furnace, bed, chest, torchStand, palisade

    var id: String { rawValue }

    var name: String {
        switch self {
        case .foundation: return "Plancher"
        case .wall: return "Mur"
        case .door: return "Porte"
        case .window: return "Fenêtre"
        case .roof: return "Toit"
        case .campfire: return "Feu de camp"
        case .workbench: return "Établi"
        case .furnace: return "Four"
        case .bed: return "Lit"
        case .chest: return "Coffre"
        case .torchStand: return "Torche sur pied"
        case .palisade: return "Palissade"
        }
    }

    var symbol: String {
        switch self {
        case .foundation: return "square.grid.3x3.fill"
        case .wall: return "rectangle.portrait.fill"
        case .door: return "door.left.hand.closed"
        case .window: return "window.casement"
        case .roof: return "house.fill"
        case .campfire: return "flame.fill"
        case .workbench: return "hammer.fill"
        case .furnace: return "cube.fill"
        case .bed: return "bed.double.fill"
        case .chest: return "shippingbox.fill"
        case .torchStand: return "flame"
        case .palisade: return "fence"
        }
    }

    var cost: [(Item, Int)] {
        switch self {
        case .foundation: return [(.wood, 6)]
        case .wall: return [(.wood, 4)]
        case .door: return [(.wood, 4), (.rope, 1)]
        case .window: return [(.wood, 4)]
        case .roof: return [(.wood, 4), (.fiber, 2)]
        case .campfire: return [(.stone, 5), (.wood, 3)]
        case .workbench: return [(.wood, 10), (.stone, 4)]
        case .furnace: return [(.stone, 16), (.wood, 2)]
        case .bed: return [(.wood, 6), (.hide, 2), (.fiber, 4)]
        case .chest: return [(.wood, 8)]
        case .torchStand: return [(.torch, 1), (.wood, 1)]
        case .palisade: return [(.wood, 5)]
        }
    }

    /// Structural pieces snap to the 3 m building grid.
    var isStructural: Bool {
        switch self {
        case .foundation, .wall, .door, .window, .roof: return true
        default: return false
        }
    }

    var isEdgePiece: Bool { self == .wall || self == .door || self == .window }

    /// Light emitted at night (0 = none).
    var light: Float {
        switch self {
        case .campfire: return 1
        case .torchStand: return 0.5
        case .furnace: return 0.4
        default: return 0
        }
    }
}

/// Counts of carried items.
struct Inventory: Codable {
    var counts: [Item: Int] = [:]

    subscript(_ item: Item) -> Int {
        get { counts[item] ?? 0 }
        set { counts[item] = max(0, newValue) }
    }

    func has(_ cost: [(Item, Int)]) -> Bool {
        cost.allSatisfy { self[$0.0] >= $0.1 }
    }

    mutating func pay(_ cost: [(Item, Int)]) -> Bool {
        guard has(cost) else { return false }
        for (item, n) in cost { self[item] -= n }
        return true
    }

    mutating func add(_ item: Item, _ n: Int = 1) { self[item] += n }

    var items: [(Item, Int)] {
        Item.allCases.compactMap { i in self[i] > 0 ? (i, self[i]) : nil }
    }

    var tools: [Item] { Item.allCases.filter { $0.isTool && self[$0] > 0 } }
}
