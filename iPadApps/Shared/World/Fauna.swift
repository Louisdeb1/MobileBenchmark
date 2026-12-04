import simd

/// Every animal of an open world: wild ones spawned around the player according to their habitat,
/// and residents (farm animals, pets) living around villages.
final class FaunaSystem {
    enum Mode { case idle, graze, walk, run, follow, swim, dive, leap, rest }

    struct Animal {
        var species: Int
        var position: float3
        var yaw: Float
        var speed: Float = 0
        var mode: Mode = .idle
        var timer: Float = 0
        var phase: Float = 0
        var headPitch: Float = 0
        var headYaw: Float = 0
        var tailWag: Float = 0
        var group: Int
        var home: float3
        var homeRadius: Float = 0
        var resident = false
        var size: Float = 1
        var tint = float4(1, 1, 1, 0)
        var callTimer: Float = 10
        var seen = false
        var center = float3.zero
        var angle: Float = 0
        var radius: Float = 0
        var alt: Float = 0
        var t: Float = 0
        var leader: Int? = nil
        var pitch: Float = 0
        var swimming = false
    }

    struct Meshes {
        var torso: Int
        var head: Int?
        var leg: Int?
        var tail: Int?
        var parts: AnimalParts
    }

    let species: [FaunaSpecies]
    private(set) var animals: [Animal] = []
    private var meshes: [Meshes] = []
    private var rng = SeededRandom(seed: 4242)
    private var spawnTimer: Float = 0.5
    private var nextGroup = 1
    private var alerted: Set<Int> = []

    /// 0.5 … 1.5, from the settings (affects wild animal counts).
    var density: Float = 1
    var onCall: ((FaunaCall, float3) -> Void)?
    var onSighted: ((String) -> Void)?
    var onSplash: ((float3, Float) -> Void)?
    var onSpout: ((float3) -> Void)?

    init(gpu: GPU, batch: ObjectBatch, species: [FaunaSpecies] = FaunaCatalog.all()) {
        self.species = species
        for sp in species {
            let parts = FaunaMeshes.build(sp.shape)
            func reg(_ b: MeshBuilder, _ label: String) -> Int? {
                guard !b.indices.isEmpty else { return nil }
                return batch.register(GPUMesh(gpu: gpu, builder: b, label: "\(sp.id) \(label)"))
            }
            let torso = reg(parts.torso, "body") ?? 0
            meshes.append(Meshes(torso: torso, head: reg(parts.head, "head"), leg: reg(parts.leg, "leg"),
                                 tail: reg(parts.tail, "tail"), parts: parts))
        }
    }

    func index(of id: String) -> Int? { species.firstIndex { $0.id == id } }

    func reset() {
        animals.removeAll { !$0.resident }
    }

    // MARK: Spawning

    @discardableResult
    func spawn(_ s: Int, at p: float3, yaw: Float? = nil, home: float3? = nil, homeRadius: Float = 0,
               resident: Bool = false, group: Int? = nil) -> Int {
        let sp = species[s]
        var a = Animal(species: s, position: p, yaw: yaw ?? rng.float(0, 2 * .pi), group: group ?? nextGroup,
                       home: home ?? p, homeRadius: homeRadius, resident: resident)
        if group == nil { nextGroup += 1 }
        a.size = rng.float(0.88, 1.12)
        let v = rng.pick(sp.variants)
        a.tint = float4(v, 0)
        a.timer = rng.float(0.5, 5)
        a.callTimer = rng.float(sp.callInterval.lowerBound, sp.callInterval.upperBound)
        a.mode = rng.chance(0.5) ? .graze : .idle
        a.t = rng.float(0, 20)
        animals.append(a)
        return animals.count - 1
    }

    /// Farm animals and pets around a village (call once when the world is created).
    func populateVillage(center: float3, seaDirection: float2, world: WorldData, seed: UInt64) {
        var r = SeededRandom(seed: seed)
        // Find a flat, grassy pasture inland.
        var pasture = center
        var best: Float = -1
        for k in 0..<24 {
            let a = Float(k) / 24 * 2 * .pi
            let d = float2(cos(a), sin(a))
            let inland = -simd_dot(d, seaDirection)
            let q = center.xz + d * r.float(28, 60)
            let h = world.height(x: q.x, z: q.y)
            let sl = world.slope(x: q.x, z: q.y)
            guard h > 3, sl < 0.22 else { continue }
            let score = inland + (0.22 - sl) * 4 + r.float(0, 0.4)
            if score > best { best = score; pasture = float3(q.x, h, q.y) }
        }
        func ground(_ q: float2) -> float3 { float3(q.x, world.height(x: q.x, z: q.y), q.y) }
        func around(_ c: float3, _ radius: Float) -> float3 {
            let a = r.float(0, 2 * .pi)
            return ground(c.xz + float2(cos(a), sin(a)) * r.float(0, radius))
        }
        func add(_ id: String, count: Int, near c: float3, radius: Float, roam: Float) {
            guard let s = index(of: id), count > 0 else { return }
            let g = nextGroup
            nextGroup += 1
            for _ in 0..<count {
                let p = around(c, radius)
                if p.y > 0.5 { spawn(s, at: p, home: c, homeRadius: roam, resident: true, group: g) }
            }
        }
        if best > -1 {
            add("sheep", count: 4 + r.int(5), near: pasture, radius: 8, roam: 22)
            add("cow", count: 1 + r.int(3), near: pasture, radius: 10, roam: 26)
            add("horse", count: r.int(3), near: pasture, radius: 12, roam: 30)
            if r.chance(0.5) { add("goat", count: 1 + r.int(3), near: pasture, radius: 8, roam: 20) }
        }
        add("pig", count: 1 + r.int(3), near: center, radius: 10, roam: 16)
        add("chicken", count: 3 + r.int(5), near: center, radius: 9, roam: 14)
        add("rooster", count: 1, near: center, radius: 6, roam: 12)
        add("dog", count: 1 + r.int(2), near: center, radius: 10, roam: 30)
        add("cat", count: 1 + r.int(2), near: center, radius: 8, roam: 18)
    }

    private func habitatOK(_ h: FaunaHabitat, _ q: float2, world: WorldData) -> Bool {
        let inside = world.contains(x: q.x, z: q.y, margin: 20)
        let hgt = world.height(x: q.x, z: q.y)
        if h == .deepSea { return !inside || hgt < -30 }
        guard inside else { return false }
        let sl = world.slope(x: q.x, z: q.y)
        let b = world.biome(x: q.x, z: q.y)
        switch h {
        case .meadow: return hgt > 3 && hgt < 260 && sl < 0.25 && b.z < 0.5
        case .forest: return hgt > 4 && hgt < 400 && sl < 0.35 && b.z > 0.4
        case .mountain: return hgt > 120 && sl > 0.12 && sl < 0.7
        case .summit: return hgt > 200
        case .beach: return hgt > 0.15 && hgt < 2.2 && sl < 0.3
        case .shallows: return hgt < -0.08 && hgt > -0.8
        case .coastSea: return hgt < -6 && hgt > -60
        case .underwater: return hgt < -1.5 && hgt > -9
        case .anyLand, .village: return hgt > 2 && sl < 0.4
        case .deepSea: return false
        }
    }

    private func populate(player: float3, world: WorldData, night: Float) {
        for _ in 0..<3 {
            let s = rng.int(species.count)
            let sp = species[s]
            guard sp.behavior != .farm, sp.behavior != .dog, sp.behavior != .cat,
                  sp.id != "chicken", sp.id != "rooster" else { continue }
            if sp.nocturnal > 0.75 && night < 0.5 { continue }
            if sp.nocturnal < -0.5 && night > 0.5 { continue }
            let groups = Set(animals.lazy.filter { $0.species == s && !$0.resident }.map(\.group)).count
            let maxG = max(1, Int((Float(sp.maxGroups) * density).rounded()))
            guard groups < maxG else { continue }
            let big = sp.behavior == .whale || sp.behavior == .soarer || sp.behavior == .dolphin
            let minR: Float = big ? 140 : (sp.drawDistance < 100 ? 18 : 60)
            let maxR: Float = big ? 420 : min(sp.drawDistance * 0.8, 220)
            let a = rng.float(0, 2 * .pi)
            let q = player.xz + float2(cos(a), sin(a)) * rng.float(minR, maxR)
            guard habitatOK(sp.habitat, q, world: world) else { continue }
            let g = nextGroup
            nextGroup += 1
            let count = rng.int(sp.group.upperBound - sp.group.lowerBound + 1) + sp.group.lowerBound
            var leaderIndex: Int?
            for k in 0..<count {
                let spread: Float = sp.behavior == .fishSchool ? 0 : (sp.behavior == .dolphin ? 6 : 5)
                let pq = q + float2(rng.float(-spread, spread), rng.float(-spread, spread))
                var p = float3(pq.x, world.height(x: pq.x, z: pq.y), pq.y)
                let i = spawn(s, at: p, group: g)
                var an = animals[i]
                switch sp.behavior {
                case .duck:
                    p.y = 0
                    an.position = p
                    an.swimming = true
                    if k == 0 { leaderIndex = i } else { an.leader = leaderIndex; an.size = 0.55 }
                case .dolphin:
                    an.position = float3(pq.x, -1.2, pq.y)
                    an.t = rng.float(0, 4)
                    an.yaw = k == 0 ? a + .pi : animals[i - 1].yaw
                case .whale:
                    an.position = float3(q.x, -0.8, q.y)
                case .fishSchool:
                    an.center = float3(q.x, 0, q.y)
                    an.angle = rng.float(0, 2 * .pi)
                    an.radius = rng.float(1.2, 4)
                    an.alt = rng.float(0.5, 2.2)
                    an.size = rng.float(0.8, 1.3)
                case .soarer:
                    an.center = float3(q.x, world.height(x: q.x, z: q.y), q.y)
                    an.radius = sp.id == "owl" ? rng.float(10, 18) : rng.float(30, 70)
                    an.alt = an.center.y + (sp.id == "owl" ? rng.float(8, 14) : rng.float(35, 70))
                    an.angle = rng.float(0, 2 * .pi)
                case .bat:
                    an.center = float3(q.x, world.height(x: q.x, z: q.y), q.y)
                    an.radius = rng.float(4, 10)
                    an.alt = an.center.y + rng.float(3, 8)
                    an.angle = rng.float(0, 2 * .pi)
                default: break
                }
                animals[i] = an
            }
        }
    }

    // MARK: Simulation

    func update(dt: Float, player: float3, playerRunning: Bool, camera: float3, cameraForward: float3,
                world: WorldData, time: Float, timeOfDay: Float, night: Float) {
        spawnTimer -= dt
        if spawnTimer <= 0 {
            spawnTimer = 0.8
            populate(player: player, world: world, night: night)
        }
        alerted.removeAll(keepingCapacity: true)
        for i in animals.indices {
            let sp = species[animals[i].species]
            let d = simd_distance(animals[i].position.xz, player.xz)
            if animals[i].resident && d > 500 { continue }
            if sp.fleeDistance > 0 && d < sp.fleeDistance * (playerRunning ? 1.6 : 1) && animals[i].mode != .run {
                alerted.insert(animals[i].group)
            }
        }
        for i in animals.indices {
            var a = animals[i]
            let sp = species[a.species]
            let toPlayer = player.xz - a.position.xz
            let dist = simd_length(toPlayer)
            if a.resident && dist > 500 { continue }
            switch sp.behavior {
            case .wild, .farm, .hopper, .groundBird, .wader, .cat:
                updateWalker(&a, sp, dt: dt, toPlayer: toPlayer, dist: dist, world: world, time: time)
            case .dog: updateDog(&a, sp, dt: dt, player: player, toPlayer: toPlayer, dist: dist, world: world, time: time)
            case .duck: updateDuck(&a, sp, dt: dt, toPlayer: toPlayer, dist: dist, world: world, time: time)
            case .crab: updateCrab(&a, sp, dt: dt, toPlayer: toPlayer, dist: dist, world: world)
            case .turtle: updateTurtle(&a, sp, dt: dt, world: world)
            case .seal: updateSeal(&a, sp, dt: dt, toPlayer: toPlayer, dist: dist, world: world, time: time)
            case .dolphin: updateDolphin(&a, sp, dt: dt, player: player, world: world)
            case .whale: updateWhale(&a, sp, dt: dt, player: player, world: world)
            case .fishSchool: updateFish(&a, dt: dt, world: world, time: time)
            case .soarer, .bat: updateFlyer(&a, sp, dt: dt, time: time)
            }
            a.phase += a.speed / max(sp.stride * sp.scale * a.size, 0.05) * 2 * .pi * dt
            if a.phase > 1000 { a.phase -= 200 * .pi }
            // Calls.
            if let call = sp.call {
                a.callTimer -= dt
                if a.callTimer <= 0 {
                    a.callTimer = rng.float(sp.callInterval.lowerBound, sp.callInterval.upperBound)
                    var ok = dist < (sp.behavior == .whale ? 400 : 90)
                    if call == .rooster { ok = ok && timeOfDay > 0.2 && timeOfDay < 0.38 }
                    if call == .howl || call == .owl { ok = ok && night > 0.5 }
                    if ok { onCall?(call, a.position) }
                }
            }
            // Sightings for the bestiary.
            if !a.seen {
                let toA = a.position - camera
                let ad = simd_length(toA)
                if ad < sp.sightDistance && simd_dot(toA / max(ad, 0.01), cameraForward) > 0.55 {
                    a.seen = true
                    onSighted?(sp.id)
                }
            }
            animals[i] = a
        }
        // Despawn wild animals far away.
        animals.removeAll { a in
            guard !a.resident else { return false }
            let sp = species[a.species]
            let limit: Float = sp.behavior == .whale || sp.behavior == .soarer ? 900 : max(sp.drawDistance * 1.6, 160)
            return simd_distance(a.position.xz, player.xz) > limit
        }
    }

    /// Moves a land animal forward, turning back at water, cliffs and the edge of its home.
    private func stepLand(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, world: WorldData, minH: Float = 0.35, maxH: Float = 2000) {
        guard a.speed > 0.01 else { return }
        let fwd = float2(-sin(a.yaw), -cos(a.yaw))
        let next = a.position.xz + fwd * a.speed * dt
        let h = world.height(x: next.x, z: next.y)
        if h < minH || h > maxH || world.slope(x: next.x, z: next.y) > sp.maxSlope || !world.contains(x: next.x, z: next.y, margin: 8) {
            a.yaw += .pi * 0.5 + rng.float(0, 1.2)
            a.speed *= 0.4
            return
        }
        a.position = float3(next.x, h, next.y)
    }

    private func steer(_ a: inout Animal, toward dir: float2, rate: Float, dt: Float) {
        let target = atan2(-dir.x, -dir.y)
        a.yaw += angleDelta(a.yaw, target) * damp(rate, dt)
    }

    private func updateWalker(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, toPlayer: float2, dist: Float,
                              world: WorldData, time: Float) {
        a.timer -= dt
        var target: Float = 0
        if alerted.contains(a.group) && sp.fleeDistance > 0 && a.mode != .run {
            a.mode = .run
            a.timer = sp.behavior == .farm || sp.behavior == .groundBird || sp.behavior == .cat ? 1.5 : 5
        }
        switch a.mode {
        case .run:
            steer(&a, toward: -toPlayer / max(dist, 0.01), rate: 5, dt: dt)
            target = sp.runSpeed
            if a.timer <= 0 && dist > sp.fleeDistance * 1.8 { a.mode = .walk; a.timer = 3 }
        case .walk:
            target = sp.walkSpeed
            if a.timer <= 0 {
                a.mode = rng.chance(0.6) ? .graze : .idle
                a.timer = rng.float(3, 10)
            }
        default:
            target = 0
            if a.timer <= 0 {
                a.mode = .walk
                a.timer = rng.float(2, 6)
                a.yaw += rng.float(-1.4, 1.4)
            }
        }
        // Bears and wild animals that do not flee still keep their distance.
        if sp.fleeDistance == 0 && sp.behavior == .wild && dist < 12 {
            steer(&a, toward: -toPlayer / max(dist, 0.01), rate: 2, dt: dt)
            target = max(target, sp.walkSpeed)
            if a.mode != .walk { a.mode = .walk; a.timer = 4 }
        }
        if a.homeRadius > 0 {
            let toHome = a.home.xz - a.position.xz
            if simd_length(toHome) > a.homeRadius { steer(&a, toward: toHome, rate: 3, dt: dt); if a.mode != .run { a.mode = .walk } }
        }
        a.speed += (target - a.speed) * damp(3, dt)
        if sp.behavior == .wader {
            stepLand(&a, sp, dt: dt, world: world, minH: -0.85, maxH: 0.6)
        } else {
            stepLand(&a, sp, dt: dt, world: world)
        }
        // Head: graze, peck or look at the player.
        var pitch: Float = 0, hy: Float = 0
        if a.mode == .graze {
            pitch = sp.behavior == .groundBird || sp.behavior == .wader ? 0.9 + max(0, sin(time * 9 + a.t)) * 0.5 : 1.0
        } else if a.mode == .idle {
            hy = sin(time * 0.6 + a.t) * 0.5
            if dist < 9 {
                let local = rotateLocal(toPlayer, yaw: a.yaw)
                hy = clampf(atan2(-local.x, -local.y), -0.9, 0.9)
            }
        }
        if sp.behavior == .groundBird && a.speed > 0.1 { pitch = 0.2 + sin(a.phase * 2) * 0.15 }
        a.headPitch += (pitch - a.headPitch) * damp(4, dt)
        a.headYaw += (hy - a.headYaw) * damp(3, dt)
        a.tailWag = sin(time * (sp.behavior == .farm ? 2.2 : 3) + a.t) * (sp.behavior == .farm ? 0.25 : 0.1)
    }

    private func updateDog(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, player: float3, toPlayer: float2, dist: Float,
                           world: WorldData, time: Float) {
        a.timer -= dt
        var target: Float = 0
        let fromHome = simd_distance(player.xz, a.home.xz)
        if a.mode != .follow && dist < 13 && fromHome < 50 {
            a.mode = .follow
            a.timer = rng.float(25, 60)
            onCall?(.bark, a.position)
        }
        if a.mode == .follow {
            if dist > 2.6 {
                steer(&a, toward: toPlayer / max(dist, 0.01), rate: 6, dt: dt)
                target = min(sp.runSpeed, (dist - 2) * 1.6)
            }
            if a.timer <= 0 || fromHome > 60 || dist > 40 { a.mode = .walk; a.timer = 4 }
            a.tailWag = sin(time * 14) * 0.6
        } else {
            a.tailWag = sin(time * 4 + a.t) * 0.2
            if a.mode == .walk {
                target = sp.walkSpeed
                if a.timer <= 0 { a.mode = .idle; a.timer = rng.float(3, 8) }
            } else if a.timer <= 0 {
                a.mode = .walk
                a.timer = rng.float(2, 6)
                a.yaw += rng.float(-1.5, 1.5)
            }
            let toHome = a.home.xz - a.position.xz
            if simd_length(toHome) > a.homeRadius { steer(&a, toward: toHome, rate: 3, dt: dt); a.mode = .walk }
        }
        a.speed += (target - a.speed) * damp(4, dt)
        stepLand(&a, sp, dt: dt, world: world)
        let local = rotateLocal(toPlayer, yaw: a.yaw)
        let hy = dist < 10 ? clampf(atan2(-local.x, -local.y), -0.8, 0.8) : sin(time * 0.7 + a.t) * 0.4
        a.headYaw += (hy - a.headYaw) * damp(4, dt)
        a.headPitch += ((a.mode == .follow ? -0.2 : 0.1) - a.headPitch) * damp(4, dt)
    }

    private func updateDuck(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, toPlayer: float2, dist: Float,
                            world: WorldData, time: Float) {
        a.timer -= dt
        var target: Float = 0.35
        if let l = a.leader, l < animals.count, animals[l].group == a.group {
            let leader = animals[l]
            let behind = leader.position.xz - float2(-sin(leader.yaw), -cos(leader.yaw)) * 0.9
            let d = behind - a.position.xz
            let len = simd_length(d)
            if len > 0.2 { steer(&a, toward: d / len, rate: 4, dt: dt) }
            target = min(len * 1.2, 1.4)
        } else {
            if dist < sp.fleeDistance { steer(&a, toward: -toPlayer / max(dist, 0.01), rate: 3, dt: dt); target = 1.2 }
            else if a.timer <= 0 { a.timer = rng.float(3, 8); a.yaw += rng.float(-1, 1) }
        }
        a.speed += (target - a.speed) * damp(2, dt)
        let fwd = float2(-sin(a.yaw), -cos(a.yaw))
        let next = a.position.xz + fwd * a.speed * dt
        let h = world.height(x: next.x, z: next.y)
        if h > -0.12 || h < -6 { a.yaw += 1.2; a.speed *= 0.5 } else { a.position = float3(next.x, 0, next.y) }
        a.position.y = sin(time * 2 + a.t) * 0.02 - 0.02
        a.swimming = true
        a.headPitch = max(0, sin(time * 0.8 + a.t * 3)) > 0.97 ? 1.2 : 0
        a.tailWag = sin(time * 3 + a.t) * 0.2
    }

    private func updateCrab(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, toPlayer: float2, dist: Float, world: WorldData) {
        a.timer -= dt
        var target: Float = 0
        if dist < sp.fleeDistance {
            target = sp.runSpeed
            a.angle = simd_dot(rotateLocal(toPlayer, yaw: a.yaw), float2(1, 0)) > 0 ? -1 : 1
        } else if a.mode == .walk {
            target = sp.walkSpeed
            if a.timer <= 0 { a.mode = .idle; a.timer = rng.float(1, 4) }
        } else if a.timer <= 0 {
            a.mode = .walk
            a.timer = rng.float(0.5, 2)
            a.angle = rng.chance(0.5) ? 1 : -1
            a.yaw += rng.float(-0.5, 0.5)
        }
        a.speed += (target - a.speed) * damp(8, dt)
        // Sideways scuttle.
        let side = float2(cos(a.yaw), -sin(a.yaw)) * (a.angle == 0 ? 1 : a.angle)
        let next = a.position.xz + side * a.speed * dt
        let h = world.height(x: next.x, z: next.y)
        if h < -0.3 || h > 3 { a.angle = -a.angle } else { a.position = float3(next.x, h, next.y) }
    }

    private func updateTurtle(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, world: WorldData) {
        a.timer -= dt
        if a.timer <= 0 {
            a.timer = rng.float(4, 12)
            a.mode = a.mode == .walk ? .rest : .walk
            a.yaw += rng.float(-0.8, 0.8)
        }
        let target: Float = a.mode == .walk ? (a.swimming ? 0.9 : sp.walkSpeed) : 0
        a.speed += (target - a.speed) * damp(2, dt)
        let fwd = float2(-sin(a.yaw), -cos(a.yaw))
        let next = a.position.xz + fwd * a.speed * dt
        let h = world.height(x: next.x, z: next.y)
        if h > 2.5 || h < -12 { a.yaw += 1.5; return }
        a.swimming = h < -0.4
        a.position = float3(next.x, a.swimming ? max(h + 0.3, -0.35) : h, next.y)
        a.headPitch = a.mode == .rest ? 0.3 : 0
    }

    private func updateSeal(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, toPlayer: float2, dist: Float,
                            world: WorldData, time: Float) {
        a.timer -= dt
        var target: Float = 0
        if dist < sp.fleeDistance && !a.swimming {
            a.mode = .run
            a.timer = 6
        }
        if a.mode == .run {
            // Slide towards the sea (lowest neighbour).
            var bestDir = -toPlayer / max(dist, 0.01)
            var bestH: Float = 1000
            for k in 0..<8 {
                let ang = Float(k) / 8 * 2 * .pi
                let dir = float2(cos(ang), sin(ang))
                let h = world.height(x: a.position.x + dir.x * 6, z: a.position.z + dir.y * 6)
                if h < bestH { bestH = h; bestDir = dir }
            }
            steer(&a, toward: bestDir, rate: 3, dt: dt)
            target = sp.runSpeed
            if a.timer <= 0 { a.mode = .rest; a.timer = rng.float(10, 30) }
        } else if a.timer <= 0 {
            a.mode = a.swimming ? .walk : .rest
            a.timer = rng.float(5, 20)
            a.yaw += rng.float(-1, 1)
            if a.swimming && rng.chance(0.4) {
                // Haul out on the nearest beach.
                a.mode = .walk
            }
        }
        if a.mode == .walk { target = a.swimming ? 1.5 : sp.walkSpeed * 0.5 }
        a.speed += (target - a.speed) * damp(2, dt)
        let fwd = float2(-sin(a.yaw), -cos(a.yaw))
        let next = a.position.xz + fwd * a.speed * dt
        let h = world.height(x: next.x, z: next.y)
        if h > 2.5 || h < -30 { a.yaw += 1.3; return }
        a.swimming = h < -0.5
        a.position = float3(next.x, a.swimming ? -0.25 + sin(time + a.t) * 0.05 : h, next.y)
        a.headPitch = a.mode == .rest ? (sin(time * 0.3 + a.t) > 0.6 ? -0.6 : 0.4) : 0
        a.tailWag = sin(time * 2 + a.t) * 0.3
    }

    private func updateDolphin(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, player: float3, world: WorldData) {
        let fwd = float2(-sin(a.yaw), -cos(a.yaw))
        let ahead = a.position.xz + fwd * 25
        let hAhead = world.height(x: ahead.x, z: ahead.y)
        if hAhead > -5 && world.contains(x: ahead.x, z: ahead.y) { a.yaw += 0.8 * dt * 2 }
        let toPlayer = player.xz - a.position.xz
        if simd_length(toPlayer) > 260 { steer(&a, toward: simd_normalize(toPlayer), rate: 0.3, dt: dt) }
        a.speed = sp.walkSpeed
        let next = a.position.xz + fwd * a.speed * dt
        // Swim / leap cycle (4 s).
        let prev = a.t
        a.t += dt
        let cycle: Float = 4.2
        let u = a.t.truncatingRemainder(dividingBy: cycle)
        let leapStart: Float = 2.8, leapLen: Float = 1.2
        var y: Float = -1.3
        a.pitch = 0
        if u > leapStart {
            let k = (u - leapStart) / leapLen
            y = -1.3 + sin(k * .pi) * 3.3
            a.pitch = cos(k * .pi) * 0.9
            let pu = prev.truncatingRemainder(dividingBy: cycle)
            if pu < leapStart + 0.12 && u >= leapStart + 0.12 { onSplash?(float3(next.x, 0, next.y), 0.6) }
            if pu < leapStart + leapLen - 0.12 && u >= leapStart + leapLen - 0.12 { onSplash?(float3(next.x, 0, next.y), 1) }
        } else {
            a.pitch = sin(u * 3) * 0.1
        }
        a.position = float3(next.x, y, next.y)
        a.tailWag = sin(a.t * 6) * 0.35
    }

    private func updateWhale(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, player: float3, world: WorldData) {
        let fwd = float2(-sin(a.yaw), -cos(a.yaw))
        let ahead = a.position.xz + fwd * 80
        if world.contains(x: ahead.x, z: ahead.y) && world.height(x: ahead.x, z: ahead.y) > -25 { a.yaw += 0.15 * dt }
        let toPlayer = player.xz - a.position.xz
        if simd_length(toPlayer) > 650 { steer(&a, toward: simd_normalize(toPlayer), rate: 0.1, dt: dt) }
        a.speed = sp.walkSpeed
        let prev = a.t
        a.t += dt
        let cycle: Float = 70
        let u = a.t.truncatingRemainder(dividingBy: cycle)
        var y: Float = -0.9
        if u < 34 {
            y = -0.9 + sin(u * 0.4) * 0.15
            a.pitch = sin(u * 0.4) * 0.03
            let pu = prev.truncatingRemainder(dividingBy: cycle)
            for mark: Float in [4, 13, 22, 31] where pu < mark && u >= mark {
                onSpout?(a.position + float3(fwd.x, 0, fwd.y) * 4.5 + float3(0, 1.2, 0))
            }
            a.tailWag = sin(a.t * 0.8) * 0.15
        } else if u < 40 {
            // Dive: head down, flukes up.
            let k = (u - 34) / 6
            a.pitch = -k * 0.55
            y = -0.9 - k * 3
            a.tailWag = -k * 1.1
            let pu = prev.truncatingRemainder(dividingBy: cycle)
            if pu < 38 && u >= 38 { onSplash?(a.position + float3(-fwd.x, 0, -fwd.y) * 9, 2.5) }
        } else if u < 64 {
            y = -30
            a.pitch = 0
        } else {
            let k = (u - 64) / 6
            y = -30 + k * 29.1
            a.pitch = 0.25 * (1 - k)
            a.tailWag = 0
        }
        let next = a.position.xz + fwd * a.speed * dt
        a.position = float3(next.x, y, next.y)
    }

    private func updateFish(_ a: inout Animal, dt: Float, world: WorldData, time: Float) {
        a.angle += dt * (0.9 + a.size * 0.2)
        let drift = float3(sin(time * 0.05 + Float(a.group)) * 6, 0, cos(time * 0.04 + Float(a.group) * 1.7) * 6)
        let c = a.center + drift
        let p = c + float3(cos(a.angle) * a.radius, 0, sin(a.angle) * a.radius)
        let floor = world.height(x: p.x, z: p.z)
        a.position = float3(p.x, max(floor + 0.4, -a.alt + sin(time * 1.3 + a.angle) * 0.2), p.z)
        a.yaw = -a.angle + .pi
        a.speed = 1
    }

    private func updateFlyer(_ a: inout Animal, _ sp: FaunaSpecies, dt: Float, time: Float) {
        let bat = sp.behavior == .bat
        a.angle += dt * (bat ? 1.6 : sp.walkSpeed) * (a.group % 2 == 0 ? 1 : -1)
        var p = a.center + float3(cos(a.angle) * a.radius, 0, sin(a.angle) * a.radius)
        if bat {
            p += float3(sin(a.angle * 3.1) * 2, 0, cos(a.angle * 2.3) * 2)
            p.y = a.alt + sin(a.angle * 5) * 1.5
        } else {
            p.y = a.alt + sin(a.angle * 0.7) * 4
        }
        let v = p - a.position
        if simd_length(v.xz) > 1e-4 { a.yaw = atan2(-v.x, -v.z) }
        a.position = p
        a.t += dt
        a.speed = bat ? 5 : 8
    }

    @inline(__always) private func rotateLocal(_ v: float2, yaw: Float) -> float2 {
        let c = cos(yaw), s = sin(yaw)
        return float2(c * v.x - s * v.y, s * v.x + c * v.y)
    }

    // MARK: Drawing

    func draw(_ batch: ObjectBatch, frustum: Frustum, camera: float3, time: Float) {
        for a in animals {
            let sp = species[a.species]
            let dist = simd_distance(a.position, camera)
            guard dist < sp.drawDistance else { continue }
            let s = sp.scale * a.size
            let radius = max(sp.shape.bodyLength, 1) * s * (sp.behavior == .whale ? 14 : 1.5)
            guard frustum.intersects(center: a.position + float3(0, 0.5 * s, 0), radius: radius) else { continue }
            let m = meshes[a.species]
            let shadows = dist < 90 && a.position.y > -0.5
            switch sp.behavior {
            case .crab:
                let jitter = a.speed > 0.05 ? abs(sin(time * 30 + a.t)) * 0.01 : 0
                let root = float4x4(translation: a.position + float3(0, jitter, 0)) * .rotationY(a.yaw) * float4x4(uniformScale: s)
                batch.add(m.torso, root, tint: a.tint, castsShadow: shadows)
            case .fishSchool:
                let root = float4x4(translation: a.position) * .rotationY(a.yaw) * .rotationY(sin(time * 9 + a.angle) * 0.2)
                    * float4x4(uniformScale: s)
                batch.add(m.torso, root, tint: a.tint, castsShadow: false)
            case .dolphin, .whale:
                let root = float4x4(translation: a.position) * .rotationY(a.yaw) * .rotationX(a.pitch) * float4x4(uniformScale: s)
                batch.add(m.torso, root, tint: a.tint, castsShadow: false)
                if let tail = m.tail {
                    batch.add(tail, root * float4x4(translation: m.parts.tailBase) * .rotationX(a.tailWag), tint: a.tint, castsShadow: false)
                }
            case .soarer, .bat:
                let bank: Float = (a.group % 2 == 0 ? 1 : -1) * (sp.behavior == .bat ? 0.5 : 0.3)
                let root = float4x4(translation: a.position) * .rotationY(a.yaw) * .rotationZ(bank) * float4x4(uniformScale: s)
                batch.add(m.torso, root, tint: a.tint, castsShadow: false)
                if let wing = m.leg {
                    let flapRate: Float = sp.behavior == .bat ? 18 : 5
                    let flapping = sp.behavior == .bat || sin(a.t * 0.35 + Float(a.group)) > 0.6
                    let f = flapping ? sin(a.t * flapRate) * (sp.behavior == .bat ? 0.9 : 0.5) : 0.08
                    batch.add(wing, root * .rotationZ(f), tint: a.tint, castsShadow: false)
                    batch.add(wing, root * float4x4(scale: float3(-1, 1, 1)) * .rotationZ(f), tint: a.tint, castsShadow: false)
                }
            default:
                drawWalker(batch, a, sp, m, scale: s, shadows: shadows, time: time)
            }
        }
    }

    private func drawWalker(_ batch: ObjectBatch, _ a: Animal, _ sp: FaunaSpecies, _ m: Meshes, scale s: Float,
                            shadows: Bool, time: Float) {
        let running = a.speed > sp.walkSpeed * 1.5
        var amp = min(a.speed / max(sp.walkSpeed, 0.1) * 0.35, running ? 0.75 : 0.45)
        if sp.behavior == .turtle || sp.behavior == .seal { amp = a.speed > 0.05 ? 0.5 : 0 }
        var bob = sin(a.phase * 2) * 0.015 * amp
        var bodyPitch: Float = 0
        var y = a.position.y
        if sp.behavior == .hopper && a.speed > 0.15 {
            bob = abs(sin(a.phase * 0.5)) * 0.35 * sp.shape.bodyHeight
            bodyPitch = cos(a.phase * 0.5) * 0.25
        }
        if sp.behavior == .duck || (sp.behavior == .turtle && a.swimming) || (sp.behavior == .seal && a.swimming) {
            // Float: the waterline cuts the body.
            y = a.position.y - (sp.behavior == .duck ? m.parts.bodyCenter - 0.02 : m.parts.bodyCenter * 0.6) * s
        }
        let root = float4x4(translation: float3(a.position.x, y, a.position.z)) * .rotationY(a.yaw) * float4x4(uniformScale: s)
        let body = root * float4x4(translation: float3(0, bob, 0)) * .rotationX(bodyPitch)
        batch.add(m.torso, body, tint: a.tint, castsShadow: shadows)
        if let head = m.head {
            batch.add(head, body * float4x4(translation: m.parts.neckBase) * .rotationX(-a.headPitch) * .rotationY(a.headYaw),
                      tint: a.tint, castsShadow: shadows)
        }
        if let leg = m.leg, !(sp.behavior == .duck && a.swimming) {
            let n = m.parts.legPositions.count
            for (i, lp) in m.parts.legPositions.enumerated() {
                var off: Float = n == 4 ? ((i == 0 || i == 3) ? 0 : .pi) : (i == 0 ? 0 : .pi)
                if sp.behavior == .hopper { off = i < 2 ? 0 : 0.6 }
                var swing = sin(a.phase + off) * amp
                var legM = body * float4x4(translation: lp)
                if sp.shape.flippers {
                    swing = sin(a.phase + off) * amp * 0.8
                    legM = legM * .rotationY((lp.z < 0 ? 0.3 : -0.3) * (lp.x < 0 ? -1 : 1) + swing)
                } else {
                    legM = legM * .rotationX(swing)
                }
                batch.add(leg, legM, tint: a.tint, castsShadow: shadows)
            }
        }
        if let tail = m.tail {
            batch.add(tail, body * float4x4(translation: m.parts.tailBase) * .rotationY(a.tailWag) * .rotationX(sin(time * 1.3 + a.t) * 0.05),
                      tint: a.tint, castsShadow: shadows)
        }
    }

    /// Animals near a point (for the HUD, the camera or interactions).
    func nearest(to p: float3, within r: Float) -> Int? {
        var best: Int?
        var bd = r
        for (i, a) in animals.enumerated() {
            let d = simd_distance(a.position, p)
            if d < bd { bd = d; best = i }
        }
        return best
    }
}
