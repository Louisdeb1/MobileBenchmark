import simd

struct Village {
    let id: Int
    let name: String
    let center: float3
    let seaDirection: float2
    var dockStart: float3?
    var boatSpot: float3?
    var windmillHub: float3?
    var windmillYaw: Float = 0
    var houses: [float3] = []
}

struct Lighthouse {
    let id: Int
    let name: String
    let position: float3
    let yaw: Float
    var doorPosition: float3 { position + float3(-sin(yaw), 0, -cos(yaw)) * 3.6 }
    var lanternPosition: float3 { position + float3(0, 24.2, 0) }
}

struct Ruin {
    let id: Int
    let name: String
    let center: float3
    let chestYaw: Float
}

struct Shrine {
    let id: Int
    let position: float3
}

struct Shard {
    let id: Int
    let position: float3
}

/// Flat surfaces the player can stand on (docks).
struct Platform {
    var center: float3
    var halfX: Float
    var halfZ: Float
    var yaw: Float
    var top: Float

    func contains(_ p: float3, margin: Float = 0) -> Bool {
        let rel = p.xz - center.xz
        let c = cos(yaw), s = sin(yaw)
        let lx = c * rel.x - s * rel.y
        let lz = s * rel.x + c * rel.y
        return abs(lx) <= halfX + margin && abs(lz) <= halfZ + margin
    }
}

/// Everything placed by hand-written rules on top of the generated terrain.
final class Landmarks {
    private(set) var villages: [Village] = []
    private(set) var lighthouses: [Lighthouse] = []
    private(set) var ruins: [Ruin] = []
    private(set) var shrines: [Shrine] = []
    private(set) var shards: [Shard] = []
    private(set) var platforms: [Platform] = []
    /// Static props per chunk key, consumed by the placer.
    private(set) var chunkProps: [Int: [PlacedProp]] = [:]
    /// Circles (xz + radius in z of float3) where natural props must not grow, per chunk key.
    private(set) var exclusions: [Int: [float3]] = [:]
    private(set) var spawn = float3(0, 0, 0)
    private(set) var spawnYaw: Float = 0

    private let world: WorldData
    private var rng: SeededRandom

    static let villageNames = ["Port-Lumière", "Brisemer", "Sablonne", "Hautepierre", "Ventbrise",
                               "Rochemousse", "Lavandière", "Clairvent", "Ambrecôte", "Galets-Blancs"]
    static let lighthouseNames = ["Phare du Levant", "Phare des Brumes", "Phare de la Sentinelle", "Phare du Corail",
                                  "Phare des Embruns", "Phare de l'Aube", "Phare du Couchant"]
    static let ruinNames = ["Temple englouti", "Fort des Mouettes", "Tour du Guet", "Cloître oublié", "Bastion moussu",
                            "Autel des Vents", "Citadelle brisée", "Arches du Silence", "Rempart des Pins", "Observatoire ancien",
                            "Sanctum des Falaises", "Porte des Marées", "Colonnade d'Ambre", "Donjon des Brumes"]

    init(world: WorldData, seed: UInt64) {
        self.world = world
        rng = SeededRandom(seed: seed)
        generate()
    }

    // MARK: Terrain helpers

    private func h(_ x: Float, _ z: Float) -> Float { world.height(x: x, z: z) }
    private func h(_ p: float2) -> Float { world.height(x: p.x, z: p.y) }

    private func dir(_ a: Float) -> float2 { float2(cos(a), sin(a)) }

    /// Fraction of directions (out of 16) that reach water within `radius`.
    private func waterFraction(_ p: float2, radius: Float) -> Float {
        var n = 0
        for i in 0..<16 {
            let q = p + dir(Float(i) / 16 * 2 * .pi) * radius
            if !world.contains(x: q.x, z: q.y) || h(q) < 0 { n += 1 }
        }
        return Float(n) / 16
    }

    /// Direction (unit) towards the nearest water, searched up to `maxRadius`.
    private func seaDirection(_ p: float2, maxRadius: Float) -> (float2, Float)? {
        var r: Float = 10
        while r <= maxRadius {
            var best: float2?
            var bestDepth: Float = 0
            for i in 0..<24 {
                let d = dir(Float(i) / 24 * 2 * .pi)
                let q = p + d * r
                let hq = world.contains(x: q.x, z: q.y) ? h(q) : -50
                if hq < bestDepth { bestDepth = hq; best = d }
            }
            if let best { return (best, r) }
            r += 10
        }
        return nil
    }

    private func flatness(_ p: float2, radius: Float) -> Float {
        let c = h(p)
        var m: Float = 0
        for i in 0..<8 {
            m = max(m, abs(h(p + dir(Float(i) / 8 * 2 * .pi) * radius) - c))
        }
        return m
    }

    private func ground(_ p: float2) -> float3 { float3(p.x, h(p), p.y) }

    private func farEnough(_ p: float2, from list: [float2], _ d: Float) -> Bool {
        list.allSatisfy { simd_distance($0, p) >= d }
    }

    private var occupied: [float2] = []

    // MARK: Generation

    private func generate() {
        let size = world.size
        let step: Float = 40
        let n = Int(size / step)
        struct Sample { var p: float2; var h: Float; var r: Float }
        var land: [Sample] = []
        for j in 2..<(n - 2) {
            for i in 2..<(n - 2) {
                let p = float2(Float(i) * step + step * 0.5, Float(j) * step + step * 0.5)
                let hh = h(p)
                if hh > 1 { land.append(Sample(p: p, h: hh, r: rng.float())) }
            }
        }
        // Villages: flat coastal lowlands.
        var villagePoints: [float2] = []
        let villageCandidates = land.filter { $0.h > 3 && $0.h < 40 }.shuffled(using: &rng)
        for s in villageCandidates where villagePoints.count < 9 {
            guard farEnough(s.p, from: villagePoints, 1250) else { continue }
            guard flatness(s.p, radius: 30) < 3.5, world.slope(x: s.p.x, z: s.p.y) < 0.1 else { continue }
            guard flatness(s.p, radius: 15) < 2 else { continue }
            guard let (sea, dist) = seaDirection(s.p, maxRadius: 160), dist > 45 else { continue }
            villagePoints.append(s.p)
            buildVillage(id: villages.count, at: s.p, sea: sea)
        }
        occupied += villagePoints

        // Lighthouses: headlands seen from the sea, spread with farthest-point sampling.
        let coast = land.filter { $0.h > 5 && $0.h < 70 && world.slope(x: $0.p.x, z: $0.p.y) < 0.3 }
            .compactMap { s -> (Sample, Float)? in
                let wf = waterFraction(s.p, radius: 90)
                return wf > 0.3 ? (s, wf) : nil
            }
        var lhPoints: [float2] = []
        if let first = coast.max(by: { $0.1 + $0.0.r * 0.2 < $1.1 + $1.0.r * 0.2 }) { lhPoints.append(first.0.p) }
        while lhPoints.count < 7 && !coast.isEmpty {
            var best: (float2, Float)?
            for (s, wf) in coast where farEnough(s.p, from: occupied, 250) {
                let d = lhPoints.map { simd_distance($0, s.p) }.min() ?? 0
                let score = d * (0.7 + wf * 0.6)
                if best == nil || score > best!.1 { best = (s.p, score) }
            }
            guard let b = best, b.1 > 400 else { break }
            lhPoints.append(b.0)
        }
        for (i, p) in lhPoints.enumerated() {
            let sea = seaDirection(p, maxRadius: 300)?.0 ?? float2(1, 0)
            // Door faces land (away from the sea).
            let toLand = -sea
            let yaw = atan2(-toLand.x, -toLand.y)
            let name = i < Self.lighthouseNames.count ? Self.lighthouseNames[i] : "Phare \(i + 1)"
            let lh = Lighthouse(id: i, name: name, position: ground(p) + float3(0, -0.3, 0), yaw: yaw)
            lighthouses.append(lh)
            exclude(p, radius: 16)
        }
        occupied += lhPoints

        // Ruins.
        var ruinPoints: [float2] = []
        for s in land.filter({ $0.h > 12 && $0.h < 650 }).shuffled(using: &rng) where ruinPoints.count < 14 {
            guard farEnough(s.p, from: ruinPoints, 850), farEnough(s.p, from: occupied, 380) else { continue }
            guard flatness(s.p, radius: 10) < 2.5 else { continue }
            ruinPoints.append(s.p)
            buildRuin(id: ruins.count, at: s.p)
        }
        occupied += ruinPoints

        // Shrines on local summits.
        var shrinePoints: [float2] = []
        let summits = land.filter { s in
            guard s.h > 90 else { return false }
            for k in 0..<8 where h(s.p + dir(Float(k) / 8 * 2 * .pi) * 50) > s.h + 1 { return false }
            return true
        }.sorted { $0.h + $0.r * 80 > $1.h + $1.r * 80 }
        for s in summits where shrinePoints.count < 12 {
            guard farEnough(s.p, from: shrinePoints, 800), farEnough(s.p, from: occupied, 200) else { continue }
            shrinePoints.append(s.p)
        }
        for s in land.shuffled(using: &rng) where shrinePoints.count < 12 {
            guard s.h > 40, farEnough(s.p, from: shrinePoints, 800), farEnough(s.p, from: occupied, 250),
                  flatness(s.p, radius: 6) < 2 else { continue }
            shrinePoints.append(s.p)
        }
        for (i, p) in shrinePoints.enumerated() {
            let g = ground(p)
            shrines.append(Shrine(id: i, position: g))
            addProp(K.shrine, at: g + float3(0, -0.2, 0), yaw: rng.float(0, 6.28), scale: 1)
            exclude(p, radius: 7)
        }
        occupied += shrinePoints

        // Star shards in varied places.
        var shardPoints: [float3] = []
        func addShard(_ p: float2, lift: Float = 1.3) {
            shardPoints.append(ground(p) + float3(0, lift, 0))
        }
        let high = land.filter { $0.h > 220 }.shuffled(using: &rng)
        for s in high where shardPoints.count < 14 {
            if shardPoints.allSatisfy({ simd_distance($0.xz, s.p) > 500 }) { addShard(s.p) }
        }
        let shores = land.filter { $0.h > 1 && $0.h < 6 }.shuffled(using: &rng)
        for s in shores where shardPoints.count < 26 {
            if shardPoints.allSatisfy({ simd_distance($0.xz, s.p) > 600 }) { addShard(s.p) }
        }
        let forests = land.filter { world.biome(x: $0.p.x, z: $0.p.y).z > 0.6 }.shuffled(using: &rng)
        for s in forests where shardPoints.count < 38 {
            if shardPoints.allSatisfy({ simd_distance($0.xz, s.p) > 500 }) { addShard(s.p) }
        }
        for r in ruins where shardPoints.count < 46 {
            let a = rng.float(0, 6.28)
            addShard(r.center.xz + dir(a) * rng.float(25, 60))
        }
        for s in land.shuffled(using: &rng) where shardPoints.count < 50 {
            if shardPoints.allSatisfy({ simd_distance($0.xz, s.p) > 400 }) { addShard(s.p) }
        }
        shards = shardPoints.enumerated().map { Shard(id: $0.offset, position: $0.element) }

        // Spawn on the shore near the first village.
        if let v = villages.first {
            let toSea = v.seaDirection
            var p = v.center.xz + toSea * 20
            for _ in 0..<40 where h(p) > 2.5 { p += toSea * 3 }
            spawn = ground(p)
            spawnYaw = atan2(toSea.x, toSea.y)   // look back at the village
        } else if let s = land.first {
            spawn = ground(s.p)
        } else {
            spawn = float3(world.size / 2, 30, world.size / 2)
        }
    }

    private func exclude(_ p: float2, radius: Float) {
        let cs = WorldData.chunkSize
        let n = world.chunksPerSide
        let minX = max(Int((p.x - radius) / cs), 0), maxX = min(Int((p.x + radius) / cs), n - 1)
        let minZ = max(Int((p.y - radius) / cs), 0), maxZ = min(Int((p.y + radius) / cs), n - 1)
        guard minX <= maxX, minZ <= maxZ else { return }
        for cz in minZ...maxZ { for cx in minX...maxX {
            exclusions[PropSystem.key(cx, cz, n), default: []].append(float3(p.x, p.y, radius))
        } }
    }

    private func addProp(_ kind: Int, at p: float3, yaw: Float, scale: Float = 1, tint: Float = 0, sway: Float = 0) {
        let cs = WorldData.chunkSize
        let n = world.chunksPerSide
        let cx = min(max(Int(p.x / cs), 0), n - 1), cz = min(max(Int(p.z / cs), 0), n - 1)
        chunkProps[PropSystem.key(cx, cz, n), default: []]
            .append(PlacedProp(kind: kind, instance: PropInstance(position: p, scale: scale, yaw: yaw, tint: tint, sway: sway)))
    }

    /// Yaw that turns a prop's front (-Z) towards a direction.
    private func yawFacing(_ d: float2) -> Float { atan2(-d.x, -d.y) }

    private func buildVillage(id: Int, at c: float2, sea: float2) {
        let name = id < Self.villageNames.count ? Self.villageNames[id] : "Village \(id + 1)"
        var v = Village(id: id, name: name, center: ground(c), seaDirection: sea)
        exclude(c, radius: 58)
        addProp(K.well, at: ground(c) + float3(0, -0.1, 0), yaw: 0)
        // Lamps around the plaza.
        for i in 0..<6 {
            let a = Float(i) / 6 * 2 * .pi + 0.3
            let p = c + dir(a) * 9.5
            addProp(K.lamp, at: ground(p) + float3(0, -0.1, 0), yaw: 0)
        }
        // Houses on rings, leaving the side of the sea open.
        var placed: [float2] = []
        let count = 7 + rng.int(5)
        var attempts = 0
        while placed.count < count && attempts < 220 {
            attempts += 1
            let a = rng.float(0, 2 * .pi)
            let d = dir(a)
            if simd_dot(d, sea) > 0.82 { continue }
            let r = rng.float(15, 42)
            let p = c + d * r
            guard placed.allSatisfy({ simd_distance($0, p) > 10.5 }) else { continue }
            let g = h(p)
            guard g > 1.6, flatness(p, radius: 4) < 2.2 else { continue }
            let toCenter = simd_normalize(c - p)
            let kind = rng.chance(0.3) ? K.stoneHouse : K.house
            addProp(kind, at: float3(p.x, g - 0.35, p.y), yaw: yawFacing(toCenter) + rng.float(-0.15, 0.15), tint: rng.float(-0.6, 0.6))
            placed.append(p)
            v.houses.append(float3(p.x, g, p.y))
            // Barrels and crates beside the house.
            if rng.chance(0.6) {
                let side = float2(-toCenter.y, toCenter.x) * 4.2 + toCenter * 1.5
                let q = p + side
                addProp(rng.chance(0.5) ? K.barrel : K.crate, at: ground(q), yaw: rng.float(0, 6.28))
                addProp(K.barrel, at: ground(q + toCenter * 1.0), yaw: rng.float(0, 6.28))
            }
        }
        // Market stalls.
        for i in 0..<2 {
            let a = rng.float(0, 2 * .pi)
            let p = c + dir(a) * (5.5 + Float(i))
            addProp(K.stall, at: ground(p), yaw: yawFacing(simd_normalize(c - p)))
        }
        // Windmill on the land side.
        let landSide = -sea
        let wm = c + simd_normalize(landSide + float2(-landSide.y, landSide.x) * 0.5) * 50
        if h(wm) > 3 && flatness(wm, radius: 4) < 3 {
            let yaw = yawFacing(-sea)
            addProp(K.windmill, at: ground(wm) + float3(0, -0.3, 0), yaw: yaw)
            let front = float2(-sin(yaw), -cos(yaw))
            v.windmillHub = ground(wm) + float3(front.x * 2.5, 9.1, front.y * 2.5)
            v.windmillYaw = yaw
            exclude(wm, radius: 8)
        }
        // Fences along a small field.
        let fieldDir = float2(-sea.y, sea.x)
        let field = c + fieldDir * 48
        if h(field) > 2 && flatness(field, radius: 8) < 3 {
            for k in -2...2 {
                let p = field + fieldDir * Float(k) * 3.1 + sea * 7
                addProp(K.fence, at: ground(p), yaw: yawFacing(sea))
                let q = field + fieldDir * Float(k) * 3.1 - sea * 7
                addProp(K.fence, at: ground(q), yaw: yawFacing(sea))
            }
            exclude(field, radius: 10)
        }
        // Dock towards the sea.
        var p = c
        var steps = 0
        while h(p) > 0.35 && steps < 120 { p += sea * 2; steps += 1 }
        if steps < 120 {
            let start = p - sea * 3
            let yaw = yawFacing(sea)
            addProp(K.dock, at: float3(start.x, 0, start.y), yaw: yaw)
            let mid = start + sea * 7
            platforms.append(Platform(center: float3(mid.x, 1.06, mid.y), halfX: 1.2, halfZ: 7.2, yaw: yaw, top: 1.06))
            v.dockStart = float3(start.x, 1.06, start.y)
            let side = float2(-sea.y, sea.x)
            let boat = start + sea * 12 + side * 2.6
            v.boatSpot = float3(boat.x, 0, boat.y)
            exclude(start + sea * 6, radius: 10)
        }
        villages.append(v)
    }

    private func buildRuin(id: Int, at c: float2) {
        let name = id < Self.ruinNames.count ? Self.ruinNames[id] : "Ruines \(id + 1)"
        let base = ground(c)
        exclude(c, radius: 20)
        let style = id % 3
        let rot = rng.float(0, 2 * .pi)
        func local(_ x: Float, _ z: Float) -> float2 {
            let cs = cos(rot), sn = sin(rot)
            return c + float2(cs * x + sn * z, -sn * x + cs * z)
        }
        switch style {
        case 0:
            // Temple: ring of columns and an arch.
            for i in 0..<8 where rng.chance(0.8) {
                let a = Float(i) / 8 * 2 * .pi
                let p = c + dir(a + rot) * 8
                addProp(K.ruinColumn, at: ground(p) + float3(0, -0.2, 0), yaw: rng.float(0, 6.28), scale: rng.float(0.6, 1.05))
            }
            let a = local(0, -11)
            addProp(K.ruinArch, at: ground(a) + float3(0, -0.3, 0), yaw: rot)
        case 1:
            // Fort: square of broken walls.
            for side in 0..<4 {
                let ang = rot + Float(side) * .pi / 2
                for k in [-1, 1] as [Float] where rng.chance(0.85) {
                    let off = float2(cos(ang), sin(ang)) * 9 + float2(-sin(ang), cos(ang)) * k * 4.2
                    let p = c + off
                    addProp(K.ruinWall, at: ground(p) + float3(0, -0.3, 0), yaw: -ang + .pi / 2, scale: rng.float(0.8, 1.1))
                }
                let corner = c + float2(cos(ang + .pi / 4), sin(ang + .pi / 4)) * 12.7
                addProp(K.ruinColumn, at: ground(corner) + float3(0, -0.2, 0), yaw: 0, scale: 1.2)
            }
        default:
            // Tower ring and scattered blocks.
            for i in 0..<7 {
                let a = Float(i) / 7 * 2 * .pi + rot
                let p = c + dir(a) * 6.5
                addProp(K.ruinWall, at: ground(p) + float3(0, -0.3, 0), yaw: -a + .pi / 2, scale: rng.float(0.5, 0.9))
            }
            addProp(K.ruinArch, at: ground(local(0, -9)) + float3(0, -0.3, 0), yaw: rot, scale: 0.8)
        }
        for _ in 0..<5 {
            let p = c + dir(rng.float(0, 6.28)) * rng.float(9, 16)
            addProp(K.rock, at: ground(p), yaw: rng.float(0, 6.28), scale: rng.float(0.6, 1.3))
        }
        ruins.append(Ruin(id: id, name: name, center: base, chestYaw: rot))
    }
}

/// Places the natural props (vegetation, rocks) and the landmark props of a chunk.
final class ArchipelPlacer: PropPlacer {
    private let landmarks: [Int: [PlacedProp]]
    private let exclusions: [Int: [float3]]
    private let seed: UInt32

    init(landmarks: Landmarks, seed: UInt32) {
        self.landmarks = landmarks.chunkProps
        self.exclusions = landmarks.exclusions
        self.seed = seed
    }

    func placeProps(chunkX cx: Int, chunkZ cz: Int, world: WorldData) -> [PlacedProp] {
        let n = world.chunksPerSide
        let key = PropSystem.key(cx, cz, n)
        var out = landmarks[key] ?? []
        let excl = exclusions[key] ?? []
        let cs = WorldData.chunkSize
        let ox = Float(cx) * cs, oz = Float(cz) * cs
        func excluded(_ x: Float, _ z: Float) -> Bool {
            for e in excl where simd_distance(float2(x, z), float2(e.x, e.y)) < e.z { return true }
            return false
        }
        func put(_ kind: Int, _ x: Float, _ y: Float, _ z: Float, scale: Float, yaw: Float, tint: Float, sway: Float) {
            out.append(PlacedProp(kind: kind, instance: PropInstance(position: float3(x, y, z), scale: scale, yaw: yaw, tint: tint, sway: sway)))
        }

        // Trees on a jittered 8 m grid.
        let step: Float = 8
        let cells = Int(cs / step)
        for j in 0..<cells {
            for i in 0..<cells {
                let gx = cx * cells + i, gz = cz * cells + j
                let r0 = hashFloat(gx, gz, seed &+ 1), r1 = hashFloat(gx, gz, seed &+ 2)
                let r2 = hashFloat(gx, gz, seed &+ 3), r3 = hashFloat(gx, gz, seed &+ 4)
                let x = ox + (Float(i) + r0 * 0.9) * step, z = oz + (Float(j) + r1 * 0.9) * step
                let hh = world.height(x: x, z: z)
                if hh < 0.6 { continue }
                let b = world.biome(x: x, z: z)
                let slope = world.slope(x: x, z: z)
                if slope > 0.42 || hh > 560 { continue }
                let moisture = b.x, temp = b.y, forest = b.z
                let beach = hh < 4.5
                var density: Float = forest * 0.78 + 0.025 + moisture * 0.02
                if beach { density = temp > 0.5 ? 0.09 : 0.0 }
                if hh > 330 { density *= 1 - (hh - 330) / 230 }
                if r2 > density { continue }
                if excluded(x, z) { continue }
                let kind: Int
                if beach {
                    kind = K.palm
                } else if temp < 0.47 || hh > 240 {
                    kind = r3 < 0.85 ? K.pine : K.birch
                } else if moisture < 0.36 && temp > 0.6 {
                    kind = r3 < 0.7 ? K.acacia : K.oak
                } else {
                    kind = r3 < 0.55 ? K.oak : (r3 < 0.78 ? K.birch : K.pine)
                }
                let scale = 0.7 + hashFloat(gx, gz, seed &+ 5) * 0.65
                let yaw = hashFloat(gx, gz, seed &+ 6) * 6.283
                put(kind, x, hh - 0.25, z, scale: scale, yaw: yaw, tint: r3 * 2 - 1, sway: 1)
            }
        }

        // Undergrowth and rocks on a 4 m grid.
        let fine: Float = 4
        let fcells = Int(cs / fine)
        for j in 0..<fcells {
            for i in 0..<fcells {
                let gx = cx * fcells + i, gz = cz * fcells + j
                let r0 = hashFloat(gx, gz, seed &+ 11), r1 = hashFloat(gx, gz, seed &+ 12)
                let r2 = hashFloat(gx, gz, seed &+ 13), r3 = hashFloat(gx, gz, seed &+ 14)
                let x = ox + (Float(i) + r0) * fine, z = oz + (Float(j) + r1) * fine
                let hh = world.height(x: x, z: z)
                if hh < -0.2 { continue }
                let b = world.biome(x: x, z: z)
                let slope = world.slope(x: x, z: z)
                let forest = b.z, moisture = b.x
                var kind = -1
                var scale: Float = 1
                var sway: Float = 0
                if hh < 1.4 {
                    if moisture > 0.5 && b.y < 0.62 && r2 < 0.12 { kind = K.reeds; sway = 1 }
                    else if r2 < 0.012 { kind = K.rock; scale = 0.5 + r3 * 0.6 }
                } else if slope > 0.5 {
                    if r2 < 0.06 { kind = K.rock; scale = 0.8 + r3 * 1.4 }
                } else if hh > 420 {
                    if r2 < 0.04 { kind = K.rock; scale = 0.6 + r3 * 1.2 }
                } else {
                    let pBush = 0.03 + forest * 0.07
                    let pFern = forest * 0.16
                    let pFlower = (1 - forest) * moisture * 0.05 + 0.004
                    let pRock = 0.012 + slope * 0.08
                    let pLog = forest * 0.006
                    let pMush = forest * 0.02
                    var acc = r2
                    if acc < pBush { kind = K.bush; scale = 0.7 + r3 * 0.7; sway = 0.4 }
                    else { acc -= pBush
                        if acc < pFern { kind = K.fern; scale = 0.8 + r3 * 0.6; sway = 1 }
                        else { acc -= pFern
                            if acc < pFlower { kind = K.flowers; scale = 0.8 + r3 * 0.5; sway = 1 }
                            else { acc -= pFlower
                                if acc < pRock { kind = K.rock; scale = 0.4 + r3 * 1.0 }
                                else { acc -= pRock
                                    if acc < pLog { kind = K.log; scale = 0.8 + r3 * 0.4 }
                                    else { acc -= pLog
                                        if acc < pMush { kind = K.mushroom; scale = 0.8 + r3 * 0.8 }
                                    }
                                }
                            }
                        }
                    }
                }
                if kind < 0 || excluded(x, z) { continue }
                put(kind, x, hh - 0.08, z, scale: scale, yaw: hashFloat(gx, gz, seed &+ 15) * 6.283, tint: r3 * 2 - 1, sway: sway)
            }
        }

        // Boulders (24 m grid) and sea stacks (64 m grid).
        let bstep: Float = 32
        let bcells = Int(cs / bstep)
        for j in 0..<bcells {
            for i in 0..<bcells {
                let gx = cx * bcells + i, gz = cz * bcells + j
                let r2 = hashFloat(gx, gz, seed &+ 21)
                let x = ox + (Float(i) + hashFloat(gx, gz, seed &+ 22)) * bstep
                let z = oz + (Float(j) + hashFloat(gx, gz, seed &+ 23)) * bstep
                let hh = world.height(x: x, z: z)
                if hh > 3 && r2 < 0.09 && !excluded(x, z) {
                    put(K.boulder, x, hh - 0.6, z, scale: 0.6 + hashFloat(gx, gz, seed &+ 24) * 0.9,
                        yaw: hashFloat(gx, gz, seed &+ 25) * 6.28, tint: 0, sway: 0)
                } else if hh < -4 && hh > -28 && r2 < 0.035 {
                    put(K.stack, x, hh, z, scale: 0.55 + hashFloat(gx, gz, seed &+ 26) * 0.7,
                        yaw: hashFloat(gx, gz, seed &+ 27) * 6.28, tint: 0, sway: 0)
                }
            }
        }
        return out
    }
}
