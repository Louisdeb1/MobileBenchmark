import simd

enum CreatureKind: Int, Codable {
    case deer, rabbit, wolf, bear

    var maxHealth: Float {
        switch self {
        case .deer: return 40
        case .rabbit: return 10
        case .wolf: return 55
        case .bear: return 170
        }
    }

    var name: String {
        switch self {
        case .deer: return "Cerf"
        case .rabbit: return "Lièvre"
        case .wolf: return "Loup"
        case .bear: return "Ours"
        }
    }

    var hostile: Bool { self == .wolf || self == .bear }

    var drops: [(Item, Int)] {
        switch self {
        case .deer: return [(.rawMeat, 3), (.hide, 2)]
        case .rabbit: return [(.rawMeat, 1), (.fur, 1)]
        case .wolf: return [(.rawMeat, 2), (.fur, 2)]
        case .bear: return [(.rawMeat, 5), (.fur, 3), (.hide, 2)]
        }
    }
}

struct Creature {
    enum State { case idle, wander, flee, stalk, chase, dead }
    var id: Int
    var kind: CreatureKind
    var position: float3
    var yaw: Float
    var speed: Float = 0
    var health: Float
    var state: State = .idle
    var timer: Float = 0
    var phase: Float = 0
    var cooldown: Float = 0
    var hurt: Float = 0
    var looted = false
    var deadTime: Float = 0
    var pack: Int = 0
    var circleSign: Float = 1
}

/// Animals of the wild continent, with simple behaviours (grazing, fleeing, hunting).
final class Creatures {
    private(set) var list: [Creature] = []
    private var nextID = 1
    private var rng = SeededRandom(seed: 99)
    private var spawnTimer: Float = 0
    private var nextPack = 1

    private let deerBody: Int, deerLeg: Int, rabbitBody: Int, wolfBody: Int, wolfLeg: Int, bearBody: Int, bearLeg: Int

    /// Events for the game (sounds, damage).
    var onPlayerHit: ((Float, CreatureKind) -> Void)?
    var onHowl: ((float3) -> Void)?

    init(gpu: GPU, batch: ObjectBatch) {
        func make(_ name: String, _ build: (inout MeshBuilder) -> Void) -> Int {
            var b = MeshBuilder()
            build(&b)
            return batch.register(GPUMesh(gpu: gpu, builder: b, label: name))
        }
        deerBody = make("Deer") { b in
            let fur = rgb(0x8A6040), light = rgb(0xD8C0A0)
            b.addIcosphere(center: float3(0, 1.1, 0), radius: float3(0.32, 0.36, 0.75), subdivisions: 1, color: fur, colorVariation: 0.05)
            b.addIcosphere(center: float3(0, 1.0, 0.72), radius: float3(0.12, 0.12, 0.1), subdivisions: 0, color: light)
            b.transform = float4x4(translation: float3(0, 1.3, -0.6)) * .rotationX(-0.6)
            b.addCylinder(base: .zero, height: 0.6, r0: 0.14, r1: 0.11, segments: 5, color: fur)
            b.transform = .identity
            b.addIcosphere(center: float3(0, 1.85, -0.98), radius: float3(0.13, 0.13, 0.25), subdivisions: 0, color: fur)
            for x: Float in [-0.12, 0.12] {
                b.transform = float4x4(translation: float3(x * 0.6, 1.98, -0.92)) * .rotationZ(x > 0 ? -0.35 : 0.35)
                b.addCylinder(base: .zero, height: 0.55, r0: 0.03, r1: 0.015, segments: 3, color: rgb(0xD8C8A8), caps: false)
                b.transform = float4x4(translation: float3(x * 1.4, 2.3, -0.92)) * .rotationZ(x > 0 ? -1.2 : 1.2)
                b.addCylinder(base: .zero, height: 0.25, r0: 0.02, r1: 0.01, segments: 3, color: rgb(0xD8C8A8), caps: false)
                b.transform = .identity
            }
        }
        deerLeg = make("Deer leg") { b in
            b.addCylinder(base: float3(0, -0.9, 0), height: 0.9, r0: 0.04, r1: 0.07, segments: 4, color: rgb(0x7A5034))
        }
        rabbitBody = make("Rabbit") { b in
            let fur = rgb(0x9A8A78)
            b.addIcosphere(center: float3(0, 0.18, 0.02), radius: float3(0.13, 0.13, 0.2), subdivisions: 1, color: fur)
            b.addIcosphere(center: float3(0, 0.28, -0.16), radius: float3(0.08, 0.08, 0.09), subdivisions: 0, color: fur)
            for x: Float in [-0.035, 0.035] {
                b.addIcosphere(center: float3(x, 0.42, -0.14), radius: float3(0.02, 0.09, 0.03), subdivisions: 0, color: fur)
            }
            b.addIcosphere(center: float3(0, 0.2, 0.22), radius: float3(repeating: 0.045), subdivisions: 0, color: rgb(0xF0F0F0))
        }
        wolfBody = make("Wolf") { b in
            let fur = rgb(0x6A6A70), dark = rgb(0x3A3A40)
            b.addIcosphere(center: float3(0, 0.72, 0.05), radius: float3(0.24, 0.27, 0.62), subdivisions: 1, color: fur, colorVariation: 0.06)
            b.addIcosphere(center: float3(0, 0.85, -0.48), radius: float3(0.26, 0.28, 0.25), subdivisions: 1, color: fur)
            b.addIcosphere(center: float3(0, 0.88, -0.78), radius: float3(0.13, 0.13, 0.2), subdivisions: 0, color: fur)
            b.addIcosphere(center: float3(0, 0.84, -0.98), radius: float3(0.07, 0.07, 0.1), subdivisions: 0, color: dark)
            for x: Float in [-0.08, 0.08] {
                b.addTriangle(float3(x, 1.0, -0.72), float3(x * 1.6, 1.2, -0.68), float3(x * 0.4, 1.02, -0.62), color: dark, inside: float3(0, 0.9, -0.7))
                b.addIcosphere(center: float3(x, 0.93, -0.9), radius: float3(repeating: 0.02), subdivisions: 0, color: rgb(0xF0D060, emissive: 0.8))
            }
            b.transform = float4x4(translation: float3(0, 0.82, 0.6)) * .rotationX(1.9)
            b.addCylinder(base: .zero, height: 0.5, r0: 0.08, r1: 0.03, segments: 5, color: fur)
            b.transform = .identity
        }
        wolfLeg = make("Wolf leg") { b in
            b.addCylinder(base: float3(0, -0.55, 0), height: 0.55, r0: 0.04, r1: 0.06, segments: 4, color: rgb(0x5A5A60))
        }
        bearBody = make("Bear") { b in
            let fur = rgb(0x4A3426)
            b.addIcosphere(center: float3(0, 1.0, 0.1), radius: float3(0.55, 0.58, 0.95), subdivisions: 1, color: fur, colorVariation: 0.06)
            b.addIcosphere(center: float3(0, 1.15, -0.85), radius: float3(0.32, 0.3, 0.3), subdivisions: 1, color: fur)
            b.addIcosphere(center: float3(0, 1.08, -1.15), radius: float3(0.15, 0.13, 0.15), subdivisions: 0, color: rgb(0x6A5040))
            for x: Float in [-0.2, 0.2] {
                b.addIcosphere(center: float3(x, 1.42, -0.85), radius: float3(repeating: 0.08), subdivisions: 0, color: fur)
            }
        }
        bearLeg = make("Bear leg") { b in
            b.addCylinder(base: float3(0, -0.7, 0), height: 0.7, r0: 0.12, r1: 0.15, segments: 5, color: rgb(0x3E2A1E))
        }
    }

    func reset() { list.removeAll() }

    private func spawn(_ kind: CreatureKind, at p: float3, pack: Int = 0) {
        var c = Creature(id: nextID, kind: kind, position: p, yaw: rng.float(0, 6.28), health: kind.maxHealth)
        c.pack = pack
        c.circleSign = rng.chance(0.5) ? 1 : -1
        c.timer = rng.float(1, 5)
        nextID += 1
        list.append(c)
    }

    private func randomPoint(around p: float3, minR: Float, maxR: Float) -> float2 {
        let a = rng.float(0, 2 * .pi)
        return p.xz + float2(cos(a), sin(a)) * rng.float(minR, maxR)
    }

    private func populate(player: float3, world: WorldData, night: Float, safeZones: [float3]) {
        let alive = list.filter { $0.state != .dead }
        func count(_ k: CreatureKind) -> Int { alive.filter { $0.kind == k }.count }
        let q = randomPoint(around: player, minR: 60, maxR: 170)
        let h = world.height(x: q.x, z: q.y)
        guard h > 1, world.slope(x: q.x, z: q.y) < 0.35 else { return }
        let b = world.biome(x: q.x, z: q.y)
        let p = float3(q.x, h, q.y)
        if safeZones.contains(where: { simd_distance($0.xz, q) < 40 }) { return }
        if night > 0.55 && count(.wolf) < 4 {
            let pack = nextPack
            nextPack += 1
            for _ in 0..<(2 + rng.int(3)) {
                let o = q + float2(rng.float(-4, 4), rng.float(-4, 4))
                spawn(.wolf, at: float3(o.x, world.height(x: o.x, z: o.y), o.y), pack: pack)
            }
            onHowl?(p)
        } else if b.z > 0.55 && count(.bear) < 1 && rng.chance(0.25) {
            spawn(.bear, at: p)
        } else if count(.deer) < 6 && night < 0.6 {
            for _ in 0..<(2 + rng.int(3)) {
                let o = q + float2(rng.float(-6, 6), rng.float(-6, 6))
                spawn(.deer, at: float3(o.x, world.height(x: o.x, z: o.y), o.y))
            }
        } else if count(.rabbit) < 6 {
            spawn(.rabbit, at: p)
        }
    }

    /// - Parameters:
    ///   - fear: positions that scare wolves (fires, torches) with their radius in w.
    func update(dt: Float, player: float3, playerAlive: Bool, playerTorch: Bool, world: WorldData, night: Float,
                fear: [float4], safeZones: [float3]) {
        guard dt > 0 else { return }
        spawnTimer -= dt
        if spawnTimer <= 0 {
            spawnTimer = 2
            populate(player: player, world: world, night: night, safeZones: safeZones)
        }
        for i in list.indices {
            var c = list[i]
            c.hurt = max(0, c.hurt - dt * 3)
            if c.state == .dead {
                c.deadTime += dt
                list[i] = c
                continue
            }
            c.cooldown -= dt
            c.timer -= dt
            let toPlayer = player.xz - c.position.xz
            let dist = simd_length(toPlayer)
            var target: Float = c.yaw
            var speed: Float = 0
            switch c.kind {
            case .deer, .rabbit:
                let scare: Float = c.kind == .deer ? 18 : 9
                if dist < scare && playerAlive { c.state = .flee; c.timer = 5 }
                if c.state == .flee {
                    let away = -toPlayer / max(dist, 0.01)
                    target = atan2(-away.x, -away.y)
                    speed = c.kind == .deer ? 9.5 : 7
                    if c.timer <= 0 && dist > 35 { c.state = .idle }
                } else if c.timer <= 0 {
                    c.state = c.state == .idle ? .wander : .idle
                    c.timer = rng.float(2, 7)
                    if c.state == .wander { c.yaw += rng.float(-1.5, 1.5) }
                } else if c.state == .wander {
                    speed = c.kind == .deer ? 1.3 : 1.8
                }
            case .wolf, .bear:
                let sense: Float = c.kind == .wolf ? (night > 0.4 ? 55 : 25) : 20
                var afraid: float2?
                for f in fear where simd_distance(float2(f.x, f.z), c.position.xz) < f.w {
                    afraid = c.position.xz - float2(f.x, f.z)
                }
                if playerTorch && c.kind == .wolf && dist < 7 { afraid = -toPlayer }
                if let a = afraid, c.kind == .wolf {
                    let away = simd_normalize(a + 1e-4)
                    target = atan2(-away.x, -away.y)
                    speed = 6
                    c.state = .stalk
                } else if playerAlive && dist < sense {
                    if c.kind == .wolf && dist > 9 && c.state != .chase {
                        // Circle around before attacking.
                        c.state = .stalk
                        let dir = toPlayer / max(dist, 0.01)
                        let side = float2(-dir.y, dir.x) * c.circleSign
                        let d = simd_normalize(dir * 0.6 + side)
                        target = atan2(-d.x, -d.y)
                        speed = 5.5
                        if c.timer <= 0 { c.state = .chase; c.timer = 6 }
                    } else {
                        c.state = .chase
                        let dir = toPlayer / max(dist, 0.01)
                        target = atan2(-dir.x, -dir.y)
                        speed = c.kind == .wolf ? 8.5 : 6.5
                        if dist < (c.kind == .wolf ? 1.7 : 2.3) {
                            speed = 0
                            if c.cooldown <= 0 {
                                c.cooldown = c.kind == .wolf ? 1.3 : 2.0
                                onPlayerHit?(c.kind == .wolf ? 11 : 24, c.kind)
                            }
                        }
                        if c.timer <= 0 && c.kind == .wolf { c.state = .stalk; c.timer = rng.float(3, 6) }
                    }
                } else {
                    if c.timer <= 0 {
                        c.state = c.state == .idle ? .wander : .idle
                        c.timer = rng.float(2, 6)
                        if c.state == .wander { c.yaw += rng.float(-1.2, 1.2) }
                    }
                    if c.state == .wander { speed = 1.5 }
                    if c.state == .chase || c.state == .stalk { c.state = .idle }
                }
            }
            c.yaw += angleDelta(c.yaw, target) * damp(c.state == .wander || c.state == .idle ? 2 : 7, dt)
            c.speed += (speed - c.speed) * damp(4, dt)
            let fwd = float2(-sin(c.yaw), -cos(c.yaw))
            let next = c.position.xz + fwd * c.speed * dt
            let h = world.height(x: next.x, z: next.y)
            if h < 0.3 || world.slope(x: next.x, z: next.y) > 0.55 {
                c.yaw += .pi * 0.5 * c.circleSign
            } else {
                c.position = float3(next.x, h, next.y)
            }
            c.phase += c.speed * dt * (c.kind == .rabbit ? 7 : 2.6)
            list[i] = c
        }
        list.removeAll { c in
            let far = simd_distance(c.position.xz, player.xz) > 320
            let rotten = c.state == .dead && c.deadTime > 240
            let dawn = c.kind == .wolf && night < 0.2 && simd_distance(c.position.xz, player.xz) > 60
            return far || rotten || dawn
        }
    }

    /// Melee or arrow hit. Returns the creature kind when it dies.
    @discardableResult
    func hit(near p: float3, direction: float3?, range: Float, damage: Float) -> (CreatureKind, Bool)? {
        var best: Int?
        var bd = range
        for (i, c) in list.enumerated() where c.state != .dead {
            let center = c.position + float3(0, c.kind == .rabbit ? 0.2 : 0.9, 0)
            let d = simd_distance(center, p)
            guard d < bd else { continue }
            if let dir = direction {
                let to = simd_normalize(center - p + 1e-4)
                if simd_dot(to, dir) < 0.3 && d > 1.2 { continue }
            }
            bd = d
            best = i
        }
        guard let i = best else { return nil }
        list[i].health -= damage
        list[i].hurt = 1
        let kind = list[i].kind
        if list[i].health <= 0 {
            list[i].state = .dead
            list[i].speed = 0
            return (kind, true)
        }
        // Prey flees, predators retaliate.
        if kind.hostile { list[i].state = .chase; list[i].timer = 8 } else { list[i].state = .flee; list[i].timer = 6 }
        return (kind, false)
    }

    func nearestCarcass(to p: float3, within r: Float) -> Int? {
        var best: Int?
        var bd = r
        for (i, c) in list.enumerated() where c.state == .dead && !c.looted {
            let d = simd_distance(c.position, p)
            if d < bd { bd = d; best = i }
        }
        return best
    }

    func loot(_ i: Int) -> [(Item, Int)] {
        guard i < list.count else { return [] }
        list[i].looted = true
        list[i].deadTime = 230
        return list[i].kind.drops
    }

    func kind(at i: Int) -> CreatureKind? { i < list.count ? list[i].kind : nil }

    var hostileNearby: Bool { list.contains { $0.kind.hostile && ($0.state == .chase || $0.state == .stalk) } }

    func draw(_ batch: ObjectBatch, frustum: Frustum, camera: float3) {
        for c in list {
            guard simd_distance(c.position, camera) < 240, frustum.intersects(center: c.position + float3(0, 0.8, 0), radius: 2.5) else { continue }
            var root = float4x4(translation: c.position) * .rotationY(c.yaw)
            if c.state == .dead { root = root * float4x4(translation: float3(0, c.kind == .bear ? 0.5 : 0.25, 0)) * .rotationZ(.pi / 2) }
            let tint = float4(1 + c.hurt * 1.5, 1 - c.hurt * 0.5, 1 - c.hurt * 0.5, 0)
            let amp = min(c.speed * (c.kind == .bear ? 0.08 : 0.1), 0.8)
            switch c.kind {
            case .deer:
                batch.add(deerBody, root, tint: tint)
                legs(batch, root, deerLeg, [float3(-0.18, 0.92, -0.5), float3(0.18, 0.92, -0.5), float3(-0.18, 0.92, 0.5), float3(0.18, 0.92, 0.5)], c.phase, amp, tint)
            case .rabbit:
                let hop = c.speed > 0.5 ? abs(sin(c.phase)) * 0.25 : 0
                batch.add(rabbitBody, root * float4x4(translation: float3(0, hop, 0)), tint: tint)
            case .wolf:
                batch.add(wolfBody, root, tint: tint)
                legs(batch, root, wolfLeg, [float3(-0.14, 0.58, -0.4), float3(0.14, 0.58, -0.4), float3(-0.14, 0.58, 0.45), float3(0.14, 0.58, 0.45)], c.phase, amp, tint)
            case .bear:
                batch.add(bearBody, root, tint: tint)
                legs(batch, root, bearLeg, [float3(-0.32, 0.72, -0.55), float3(0.32, 0.72, -0.55), float3(-0.32, 0.72, 0.6), float3(0.32, 0.72, 0.6)], c.phase, amp, tint)
            }
        }
    }

    private func legs(_ batch: ObjectBatch, _ root: float4x4, _ mesh: Int, _ positions: [float3], _ phase: Float, _ amp: Float, _ tint: float4) {
        let offsets: [Float] = [0, .pi, .pi, 0]
        for (k, p) in positions.enumerated() {
            batch.add(mesh, root * float4x4(translation: p) * .rotationX(sin(phase + offsets[k]) * amp), tint: tint)
        }
    }
}
