import simd

/// A placed structure.
struct Piece: Codable, Identifiable {
    var id: Int
    var kind: PieceKind
    var x: Float
    var y: Float
    var z: Float
    var yaw: Float
    /// Grid cell and edge for structural pieces.
    var cellX: Int = 0
    var cellZ: Int = 0
    var edge: Int = -1
    var storage: Inventory? = nil

    var position: float3 { float3(x, y, z) }
}

/// Places, stores and queries the player's buildings (3 m grid).
final class BuildingSystem {
    static let cell: Float = 3
    static let wallHeight: Float = 3
    private(set) var pieces: [Piece] = []
    private var nextID = 1

    init(pieces: [Piece] = []) {
        self.pieces = pieces
        nextID = (pieces.map(\.id).max() ?? 0) + 1
    }

    static func cellOf(_ p: float3) -> (Int, Int) {
        (Int((p.x / cell).rounded(.down)), Int((p.z / cell).rounded(.down)))
    }

    static func cellCenter(_ i: Int, _ j: Int) -> float2 {
        float2((Float(i) + 0.5) * cell, (Float(j) + 0.5) * cell)
    }

    func foundation(at i: Int, _ j: Int) -> Piece? {
        pieces.first { $0.kind == .foundation && $0.cellX == i && $0.cellZ == j }
    }

    func roof(at i: Int, _ j: Int) -> Piece? {
        pieces.first { $0.kind == .roof && $0.cellX == i && $0.cellZ == j }
    }

    func edgePiece(_ i: Int, _ j: Int, _ e: Int) -> Piece? {
        pieces.first { $0.kind.isEdgePiece && $0.cellX == i && $0.cellZ == j && $0.edge == e }
    }

    /// Floor height of a cell: on a foundation, or the highest terrain under its corners.
    func baseHeight(_ i: Int, _ j: Int, world: WorldData) -> Float {
        if let f = foundation(at: i, j) { return f.y }
        var h: Float = -1000
        for (dx, dz) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
            h = max(h, world.height(x: Float(i + dx) * Self.cell, z: Float(j + dz) * Self.cell))
        }
        return h
    }

    struct Placement {
        var piece: Piece
        var valid: Bool
        var reason: String?
    }

    /// Where a piece would go when aimed at `aim` (a point in front of the player).
    func placement(kind: PieceKind, aim: float3, playerYaw: Float, rotation: Int, world: WorldData) -> Placement {
        var p = Piece(id: 0, kind: kind, x: aim.x, y: aim.y, z: aim.z, yaw: 0)
        if kind.isStructural {
            let (i, j) = Self.cellOf(aim)
            p.cellX = i
            p.cellZ = j
            let c = Self.cellCenter(i, j)
            switch kind {
            case .foundation:
                var lo: Float = 1000, hi: Float = -1000
                for (dx, dz) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                    let h = world.height(x: Float(i + dx) * Self.cell, z: Float(j + dz) * Self.cell)
                    lo = min(lo, h)
                    hi = max(hi, h)
                }
                p.x = c.x; p.z = c.y
                p.y = hi + 0.25
                if foundation(at: i, j) != nil { return Placement(piece: p, valid: false, reason: "Déjà construit") }
                if hi - lo > 2.2 { return Placement(piece: p, valid: false, reason: "Terrain trop pentu") }
                if lo < 0.2 { return Placement(piece: p, valid: false, reason: "Trop près de l'eau") }
            case .roof:
                p.x = c.x; p.z = c.y
                p.y = baseHeight(i, j, world: world) + Self.wallHeight
                if roof(at: i, j) != nil { return Placement(piece: p, valid: false, reason: "Déjà construit") }
                let supported = (0..<4).contains { edgePiece(i, j, $0) != nil || neighbourEdge(i, j, $0) != nil }
                if !supported { return Placement(piece: p, valid: false, reason: "Il faut un mur pour le soutenir") }
            default:
                // Edge pieces: the edge facing the player's aim direction.
                let local = aim.xz - c
                let e: Int
                if abs(local.x) > abs(local.y) { e = local.x > 0 ? 1 : 3 } else { e = local.y > 0 ? 2 : 0 }
                let edge = (e + rotation) % 4
                p.edge = edge
                let offsets: [float2] = [float2(0, -1.5), float2(1.5, 0), float2(0, 1.5), float2(-1.5, 0)]
                let q = c + offsets[edge]
                p.x = q.x; p.z = q.y
                p.yaw = edge % 2 == 0 ? 0 : .pi / 2
                p.y = baseHeight(i, j, world: world)
                if edgePiece(i, j, edge) != nil || neighbourEdge(i, j, edge) != nil {
                    return Placement(piece: p, valid: false, reason: "Déjà construit")
                }
            }
        } else {
            p.yaw = (playerYaw / (.pi / 4)).rounded() * (.pi / 4) + Float(rotation) * .pi / 2
            let (i, j) = Self.cellOf(aim)
            if let f = foundation(at: i, j) {
                p.y = f.y
            } else {
                p.y = world.height(x: aim.x, z: aim.z)
                if world.slope(x: aim.x, z: aim.z) > 0.45 { return Placement(piece: p, valid: false, reason: "Terrain trop pentu") }
            }
            if p.y < 0.1 { return Placement(piece: p, valid: false, reason: "Trop près de l'eau") }
            for other in pieces where !other.kind.isStructural && simd_distance(other.position.xz, p.position.xz) < 1.2 {
                return Placement(piece: p, valid: false, reason: "Pas assez de place")
            }
        }
        return Placement(piece: p, valid: true, reason: nil)
    }

    /// The same edge seen from the neighbouring cell.
    private func neighbourEdge(_ i: Int, _ j: Int, _ e: Int) -> Piece? {
        switch e {
        case 0: return edgePiece(i, j - 1, 2)
        case 1: return edgePiece(i + 1, j, 3)
        case 2: return edgePiece(i, j + 1, 0)
        default: return edgePiece(i - 1, j, 1)
        }
    }

    @discardableResult
    func add(_ p: Piece) -> Piece {
        var piece = p
        piece.id = nextID
        nextID += 1
        if piece.kind == .chest { piece.storage = Inventory() }
        pieces.append(piece)
        return piece
    }

    func remove(id: Int) -> Piece? {
        guard let i = pieces.firstIndex(where: { $0.id == id }) else { return nil }
        return pieces.remove(at: i)
    }

    func update(_ piece: Piece) {
        if let i = pieces.firstIndex(where: { $0.id == piece.id }) { pieces[i] = piece }
    }

    func nearest(to p: float3, within r: Float, where filter: (Piece) -> Bool = { _ in true }) -> Piece? {
        var best: Piece?
        var bd = r
        for piece in pieces where filter(piece) {
            let d = simd_distance(piece.position + float3(0, 0.5, 0), p + float3(0, 0.9, 0))
            if d < bd { bd = d; best = piece }
        }
        return best
    }

    /// Walkable floors of the foundations.
    var platforms: [Platform] {
        pieces.filter { $0.kind == .foundation }.map {
            Platform(center: $0.position, halfX: Self.cell / 2, halfZ: Self.cell / 2, yaw: 0, top: $0.y)
        }
    }

    /// Is there a roof right above this point?
    func sheltered(_ p: float3) -> Bool {
        let (i, j) = Self.cellOf(p)
        guard let r = roof(at: i, j) else { return false }
        return r.y > p.y
    }

    /// Distance to the nearest lit fire (campfire, furnace, torch stand).
    func nearestHeat(_ p: float3) -> (distance: Float, light: Float) {
        var best: Float = 1000
        var light: Float = 0
        for piece in pieces where piece.kind.light > 0 {
            let d = simd_distance(piece.position, p)
            if d < best { best = d; light = piece.kind.light }
        }
        return (best, light)
    }

    /// Pushes a character out of walls, doors (closed), furniture and palisades.
    func resolveCollisions(_ position: float3, radius: Float, openDoors: Set<Int>) -> float3 {
        var p = position
        for piece in pieces {
            let d = simd_distance(piece.position.xz, p.xz)
            if d > 4 { continue }
            if p.y > piece.y + Self.wallHeight || p.y + 1.8 < piece.y { continue }
            var hx: Float = 0, hz: Float = 0, circle: Float = 0
            switch piece.kind {
            case .wall, .window:
                hx = 1.5; hz = 0.12
            case .door:
                if openDoors.contains(piece.id) { continue }
                hx = 1.5; hz = 0.12
            case .palisade:
                hx = 1.5; hz = 0.25
            case .campfire: circle = 0.7
            case .workbench: hx = 0.9; hz = 0.45
            case .furnace: circle = 0.8
            case .bed: hx = 0.6; hz = 1.1
            case .chest: hx = 0.5; hz = 0.35
            case .torchStand: circle = 0.12
            case .foundation, .roof: continue
            }
            if circle > 0 {
                let rr = circle + radius
                var v = p.xz - piece.position.xz
                let len = simd_length(v)
                if len < rr {
                    v = len > 1e-4 ? v / len : float2(1, 0)
                    let q = piece.position.xz + v * rr
                    p.x = q.x; p.z = q.y
                }
                continue
            }
            let c = cos(piece.yaw), s = sin(piece.yaw)
            let rel = p.xz - piece.position.xz
            var lx = c * rel.x - s * rel.y
            var lz = s * rel.x + c * rel.y
            let ex = hx + radius, ez = hz + radius
            if abs(lx) < ex && abs(lz) < ez {
                if ex - abs(lx) < ez - abs(lz) { lx = lx < 0 ? -ex : ex } else { lz = lz < 0 ? -ez : ez }
                p.x = piece.position.x + c * lx + s * lz
                p.z = piece.position.z - s * lx + c * lz
            }
        }
        return p
    }
}
