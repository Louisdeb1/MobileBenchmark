import simd

/// Points of interest of the wild northern coast: the wreck where the player wakes up,
/// abandoned cabins, cairns along the old trail and the signal towers on the summits.
final class RefugeLandmarks {
    struct Site {
        let position: float3
        let yaw: Float
    }

    private(set) var spawn = float3(0, 0, 0)
    private(set) var spawnYaw: Float = 0
    private(set) var wreck = Site(position: .zero, yaw: 0)
    private(set) var towers: [Site] = []
    private(set) var cabins: [Site] = []
    private(set) var cairns: [Site] = []
    /// Hand-placed props per chunk key.
    private(set) var chunkProps: [Int: [PlacedProp]] = [:]
    /// Circles (x, z, radius) kept free of generated vegetation, per chunk key.
    private(set) var exclusions: [Int: [float3]] = [:]

    static let towerNames = ["Tour du Guetteur", "Tour des Neiges", "Tour du Cap Gris"]

    private let world: WorldData
    private var rng: SeededRandom

    init(world: WorldData, seed: UInt64) {
        self.world = world
        rng = SeededRandom(seed: seed)
        placeWreck()
        placeTowers()
        placeCabins()
        placeCairns()
    }

    private func ground(_ p: float2) -> float3 { float3(p.x, world.height(p), p.y) }

    private func add(_ kind: Int, _ p: float3, yaw: Float, scale: Float = 1, clear: Float) {
        let n = world.chunksPerSide
        let cx = min(max(Int(p.x / WorldData.chunkSize), 0), n - 1)
        let cz = min(max(Int(p.z / WorldData.chunkSize), 0), n - 1)
        let key = PropSystem.key(cx, cz, n)
        chunkProps[key, default: []].append(PlacedProp(kind: kind, instance: PropInstance(position: p, scale: scale, yaw: yaw, tint: 0, sway: 0)))
        guard clear > 0 else { return }
        // The clearing may straddle chunk borders.
        for dz in -1...1 {
            for dx in -1...1 {
                let k = PropSystem.key(min(max(cx + dx, 0), n - 1), min(max(cz + dz, 0), n - 1), n)
                if !(exclusions[k]?.contains(float3(p.x, p.z, clear)) ?? false) {
                    exclusions[k, default: []].append(float3(p.x, p.z, clear))
                }
            }
        }
    }

    /// A flat beach facing open sea: the wreck lies on it and the player wakes up beside it.
    private func placeWreck() {
        let size = world.size
        let center = float2(size, size) * 0.5
        var best: (score: Float, p: float2, sea: float2)?
        for k in 0..<720 {
            let a = Float(k) / 720 * 2 * .pi
            // Walk outward from the centre until the sea, and keep the first beach.
            var r: Float = size * 0.18
            while r < size * 0.49 {
                let p = center + float2(cos(a), sin(a)) * r
                let h = world.height(p)
                if h < 0.5 {
                    let beach = center + float2(cos(a), sin(a)) * (r - 14)
                    let hb = world.height(beach)
                    let slope = world.slope(x: beach.x, z: beach.y)
                    if hb > 0.8 && hb < 4 && slope < 0.18 {
                        // Prefer the south-west (warmer light in the morning) and gentle ground inland.
                        let inland = world.height(center + float2(cos(a), sin(a)) * (r - 60))
                        let score = -abs(a - 3.9) * 0.4 - slope * 4 - max(0, inland - 30) * 0.02
                        if best == nil || score > best!.score { best = (score, beach, float2(cos(a), sin(a))) }
                    }
                    break
                }
                r += 12
            }
        }
        let b = best ?? (score: 0, p: center, sea: float2(1, 0))
        let wreckPos = ground(b.p + b.sea * 6)
        wreck = Site(position: wreckPos - float3(0, 0.4, 0), yaw: atan2(b.sea.x, b.sea.y) + 0.6)
        add(RK.wreck, wreck.position, yaw: wreck.yaw, clear: 14)
        let inland = b.p - b.sea * 9
        spawn = ground(inland)
        spawnYaw = atan2(b.sea.x, b.sea.y) + .pi   // back to the sea, facing the land
    }

    /// Signal towers on three of the highest reachable summits, far apart.
    private func placeTowers() {
        var peaks: [(h: Float, p: float2)] = []
        let step: Float = 96
        let n = Int(world.size / step)
        for j in 2..<(n - 2) {
            for i in 2..<(n - 2) {
                let p = float2(Float(i), Float(j)) * step
                let h = world.height(p)
                guard h > 160 && h < 620 else { continue }
                // Local maximum over a 3x3 neighbourhood of samples.
                var top = true
                for dz in -1...1 where top {
                    for dx in -1...1 where !(dx == 0 && dz == 0) {
                        if world.height(p + float2(Float(dx), Float(dz)) * step) > h { top = false; break }
                    }
                }
                if top { peaks.append((h, p)) }
            }
        }
        peaks.sort { $0.h > $1.h }
        let spawn2 = spawn.xz
        for peak in peaks {
            guard towers.count < Self.towerNames.count else { break }
            let far = towers.allSatisfy { simd_distance($0.position.xz, peak.p) > world.size * 0.18 }
            let reachable = simd_distance(peak.p, spawn2) > 500
            guard far && reachable else { continue }
            // Settle on the flattest spot near the summit.
            var spot = peak.p
            var bestSlope = world.slope(x: spot.x, z: spot.y)
            for _ in 0..<24 {
                let q = peak.p + float2(rng.float(-30, 30), rng.float(-30, 30))
                let s = world.slope(x: q.x, z: q.y)
                if s < bestSlope { bestSlope = s; spot = q }
            }
            let site = Site(position: ground(spot) - float3(0, 0.3, 0), yaw: rng.float(0, 6.28))
            towers.append(site)
            add(RK.tower, site.position, yaw: site.yaw, clear: 10)
        }
    }

    /// A few abandoned trappers' cabins in forest clearings.
    private func placeCabins() {
        var tries = 0
        while cabins.count < 7 && tries < 4000 {
            tries += 1
            let p = float2(rng.float(0.15, 0.85), rng.float(0.15, 0.85)) * world.size
            let h = world.height(p)
            guard h > 8 && h < 260, world.slope(x: p.x, z: p.y) < 0.08 else { continue }
            guard world.biome(x: p.x, z: p.y).z > 0.35 else { continue }
            guard cabins.allSatisfy({ simd_distance($0.position.xz, p) > 700 }) else { continue }
            let first = cabins.isEmpty
            if first && simd_distance(p, spawn.xz) > 900 { continue }
            let site = Site(position: ground(p) - float3(0, 0.2, 0), yaw: rng.float(0, 6.28))
            cabins.append(site)
            add(RK.cabin, site.position, yaw: site.yaw, clear: 9)
        }
    }

    /// Cairns mark the old trail from the wreck towards each tower.
    private func placeCairns() {
        for tower in towers {
            let a = spawn.xz, b = tower.position.xz
            let length = simd_distance(a, b)
            var d: Float = 180
            while d < length - 120 {
                var p = a + (b - a) * (d / length)
                p += float2(rng.float(-25, 25), rng.float(-25, 25))
                if world.height(p) > 2 && world.slope(x: p.x, z: p.y) < 0.35 {
                    let site = Site(position: ground(p), yaw: rng.float(0, 6.28))
                    cairns.append(site)
                    add(RK.cairn, site.position, yaw: site.yaw, scale: rng.float(0.8, 1.15), clear: 2)
                }
                d += 260
            }
        }
    }
}

/// Generated vegetation and minerals of the wild continent.
final class RefugePlacer: PropPlacer {
    private let landmarks: [Int: [PlacedProp]]
    private let exclusions: [Int: [float3]]
    private let seed: UInt32

    init(landmarks: RefugeLandmarks, seed: UInt32) {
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

        // Conifer forest on a jittered 7 m grid: spruce in the valleys, pine higher up, birch at the edges.
        let step: Float = 7
        let cells = Int(cs / step)
        for j in 0..<cells {
            for i in 0..<cells {
                let gx = cx * cells + i, gz = cz * cells + j
                let r0 = hashFloat(gx, gz, seed &+ 1), r1 = hashFloat(gx, gz, seed &+ 2)
                let r2 = hashFloat(gx, gz, seed &+ 3), r3 = hashFloat(gx, gz, seed &+ 4)
                let x = ox + (Float(i) + r0 * 0.9) * step, z = oz + (Float(j) + r1 * 0.9) * step
                let hh = world.height(x: x, z: z)
                if hh < 2.5 || hh > 470 { continue }
                let slope = world.slope(x: x, z: z)
                if slope > 0.45 { continue }
                let b = world.biome(x: x, z: z)
                var density = b.z * 0.85 + 0.03
                if hh > 300 { density *= 1 - (hh - 300) / 170 }
                if r2 > density || excluded(x, z) { continue }
                let kind: Int
                if r3 < 0.03 { kind = RK.deadTree }
                else if hh > 220 || b.y < 0.35 { kind = r3 < 0.8 ? RK.pine : RK.spruce }
                else if b.z < 0.45 { kind = r3 < 0.55 ? RK.birch : RK.spruce }
                else { kind = r3 < 0.7 ? RK.spruce : (r3 < 0.85 ? RK.pine : RK.birch) }
                let scale = 0.7 + hashFloat(gx, gz, seed &+ 5) * 0.6
                put(kind, x, hh - 0.25, z, scale: scale, yaw: hashFloat(gx, gz, seed &+ 6) * 6.283, tint: r3 * 2 - 1, sway: 1)
            }
        }

        // Undergrowth, resources and rocks on a 4 m grid.
        let fine: Float = 4
        let fcells = Int(cs / fine)
        for j in 0..<fcells {
            for i in 0..<fcells {
                let gx = cx * fcells + i, gz = cz * fcells + j
                let r0 = hashFloat(gx, gz, seed &+ 11), r1 = hashFloat(gx, gz, seed &+ 12)
                let r2 = hashFloat(gx, gz, seed &+ 13), r3 = hashFloat(gx, gz, seed &+ 14)
                let x = ox + (Float(i) + r0) * fine, z = oz + (Float(j) + r1) * fine
                let hh = world.height(x: x, z: z)
                if hh < 0.4 { continue }
                let slope = world.slope(x: x, z: z)
                let b = world.biome(x: x, z: z)
                let forest = b.z
                var kind = -1
                var scale: Float = 1
                var sway: Float = 0
                if hh < 3 {
                    // Shingle beaches: pebbles, flint and driftwood.
                    if r2 < 0.03 { kind = RK.pebbles; scale = 0.8 + r3 * 0.5 }
                    else if r2 < 0.045 { kind = RK.flint }
                    else if r2 < 0.06 { kind = RK.branches; scale = 0.9 + r3 * 0.4 }
                } else if slope > 0.5 {
                    if r2 < 0.05 { kind = r3 < 0.18 ? RK.oreRock : RK.rock; scale = 0.8 + r3 * 0.8 }
                } else if hh > 380 {
                    if r2 < 0.035 { kind = r3 < 0.25 ? RK.oreRock : RK.rock; scale = 0.6 + r3 * 0.9 }
                    else if r2 < 0.05 { kind = RK.flint }
                } else {
                    let table: [(Int, Float)] = [
                        (RK.berryBush, 0.006 + forest * 0.012),
                        (RK.bush, 0.02 + forest * 0.05),
                        (RK.fern, forest * 0.14),
                        (RK.grassTuft, (1 - forest) * 0.08),
                        (RK.branches, 0.006 + forest * 0.02),
                        (RK.pebbles, 0.008 + slope * 0.03),
                        (RK.flint, 0.003 + slope * 0.01),
                        (RK.rock, 0.006 + slope * 0.06),
                        (RK.oreRock, hh > 140 ? 0.003 + slope * 0.02 : 0),
                        (RK.mushroom, forest * 0.012),
                        (RK.stump, forest * 0.004),
                    ]
                    var acc = r2
                    for (k, pk) in table {
                        if acc < pk { kind = k; break }
                        acc -= pk
                    }
                    switch kind {
                    case RK.berryBush, RK.bush: scale = 0.7 + r3 * 0.6; sway = 0.4
                    case RK.fern, RK.grassTuft: scale = 0.8 + r3 * 0.6; sway = 1
                    case RK.rock, RK.oreRock: scale = 0.5 + r3 * 0.9
                    default: scale = 0.8 + r3 * 0.5
                    }
                }
                if kind < 0 || excluded(x, z) { continue }
                put(kind, x, hh - 0.08, z, scale: scale, yaw: hashFloat(gx, gz, seed &+ 15) * 6.283, tint: r3 * 2 - 1, sway: sway)
            }
        }

        // Erratic boulders left by the glaciers.
        let bstep: Float = 36
        let bcells = Int(cs / bstep)
        for j in 0..<bcells {
            for i in 0..<bcells {
                let gx = cx * bcells + i, gz = cz * bcells + j
                let r2 = hashFloat(gx, gz, seed &+ 21)
                let x = ox + (Float(i) + hashFloat(gx, gz, seed &+ 22)) * bstep
                let z = oz + (Float(j) + hashFloat(gx, gz, seed &+ 23)) * bstep
                let hh = world.height(x: x, z: z)
                if hh > 3 && r2 < 0.07 && !excluded(x, z) {
                    put(RK.boulder, x, hh - 0.6, z, scale: 0.6 + hashFloat(gx, gz, seed &+ 24) * 0.9,
                        yaw: hashFloat(gx, gz, seed &+ 25) * 6.28, tint: 0, sway: 0)
                }
            }
        }
        return out
    }
}
