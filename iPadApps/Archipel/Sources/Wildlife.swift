import simd

/// Animals living around the player: deer herds, songbirds, seagulls, butterflies and jumping fish.
final class Wildlife {
    struct Deer {
        var position: float3
        var yaw: Float
        var speed: Float = 0
        var fleeing = false
        var timer: Float = 0
        var phase: Float = 0
        var grazing = true
        var herd: Int
    }

    struct Bird {
        var center: float3
        var radius: Float
        var angle: Float
        var angularSpeed: Float
        var height: Float
        var flap: Float
        var gull: Bool
    }

    struct Butterfly {
        var position: float3
        var target: float3
        var phase: Float
        var tint: float4
    }

    struct Fish {
        var start: float3
        var dir: float2
        var t: Float
    }

    private(set) var deer: [Deer] = []
    private(set) var birds: [Bird] = []
    private(set) var butterflies: [Butterfly] = []
    private(set) var fish: [Fish] = []
    private var rng = SeededRandom(seed: 2024)
    private var spawnTimer: Float = 0
    private var fishTimer: Float = 2
    private var nextHerd = 0

    private let deerBody: Int, deerLeg: Int, birdBody: Int, birdWing: Int, gullBody: Int, gullWing: Int
    private let butterflyWing: Int, fishMesh: Int
    var splash: ((float3) -> Void)?
    var deerStartled: ((float3) -> Void)?

    init(gpu: GPU, batch: ObjectBatch) {
        func make(_ name: String, _ build: (inout MeshBuilder) -> Void) -> Int {
            var b = MeshBuilder()
            build(&b)
            return batch.register(GPUMesh(gpu: gpu, builder: b, label: name))
        }
        deerBody = make("Deer") { ArchipelAssets.deerBody(&$0) }
        deerLeg = make("Deer leg") { ArchipelAssets.deerLeg(&$0) }
        birdBody = make("Bird") { ArchipelAssets.bird(&$0, color: rgb(0x4A3A30)) }
        birdWing = make("Bird wing") { ArchipelAssets.wing(&$0, color: rgb(0x5A4A3A)) }
        gullBody = make("Gull") { ArchipelAssets.bird(&$0, color: rgb(0xF2F2EE)) }
        gullWing = make("Gull wing") { ArchipelAssets.wing(&$0, color: rgb(0xDADDE0)) }
        butterflyWing = make("Butterfly") { ArchipelAssets.butterflyWing(&$0) }
        fishMesh = make("Fish") { ArchipelAssets.fish(&$0) }
    }

    func reset() {
        deer.removeAll()
        birds.removeAll()
        butterflies.removeAll()
        fish.removeAll()
    }

    private func randomPoint(around p: float3, minR: Float, maxR: Float) -> float2 {
        let a = rng.float(0, 2 * .pi)
        let r = rng.float(minR, maxR)
        return p.xz + float2(cos(a), sin(a)) * r
    }

    func update(dt: Float, player: float3, world: WorldData, time: Float, night: Float, rain: Float) {
        spawnTimer -= dt
        if spawnTimer <= 0 {
            spawnTimer = 1.5
            populate(player: player, world: world, night: night, rain: rain)
        }
        // Deer.
        for i in deer.indices {
            var d = deer[i]
            let toPlayer = player.xz - d.position.xz
            let dist = simd_length(toPlayer)
            if dist < 16 && !d.fleeing {
                d.fleeing = true
                d.timer = 6
                deerStartled?(d.position)
            }
            d.timer -= dt
            var targetSpeed: Float = 0
            if d.fleeing {
                let away = -toPlayer / max(dist, 0.01)
                let target = atan2(-away.x, -away.y)
                d.yaw += angleDelta(d.yaw, target) * damp(4, dt)
                targetSpeed = 9
                if d.timer <= 0 && dist > 40 { d.fleeing = false; d.timer = 3 }
            } else if d.timer <= 0 {
                d.grazing.toggle()
                d.timer = d.grazing ? rng.float(3, 8) : rng.float(2, 5)
                if !d.grazing { d.yaw += rng.float(-1.2, 1.2) }
            } else if !d.grazing {
                targetSpeed = 1.3
            }
            d.speed += (targetSpeed - d.speed) * damp(3, dt)
            let fwd = float2(-sin(d.yaw), -cos(d.yaw))
            var next = d.position.xz + fwd * d.speed * dt
            let h = world.height(x: next.x, z: next.y)
            if h < 0.5 || world.slope(x: next.x, z: next.y) > 0.5 {
                d.yaw += .pi * 0.6
                next = d.position.xz
            }
            d.position = float3(next.x, world.height(x: next.x, z: next.y), next.y)
            d.phase += d.speed * dt * 2.4
            deer[i] = d
        }
        deer.removeAll { simd_distance($0.position.xz, player.xz) > 380 }

        for i in birds.indices {
            birds[i].angle += birds[i].angularSpeed * dt
            birds[i].flap += dt * (birds[i].gull ? 5 : 14)
            // Drift the flock slowly.
            birds[i].center.x += sin(time * 0.05 + Float(i)) * dt * 1.5
        }
        birds.removeAll { simd_distance($0.center.xz, player.xz) > 600 }

        for i in butterflies.indices {
            var b = butterflies[i]
            let d = b.target - b.position
            if simd_length(d) < 0.4 {
                let q = randomPoint(around: b.position, minR: 1, maxR: 5)
                b.target = float3(q.x, world.height(x: q.x, z: q.y) + rng.float(0.4, 1.8), q.y)
            }
            b.position += simd_normalize(d + 1e-4) * 1.4 * dt + float3(0, sin(b.phase * 0.7) * 0.6 * dt, 0)
            b.phase += dt * 18
            butterflies[i] = b
        }
        butterflies.removeAll { simd_distance($0.position.xz, player.xz) > 60 || night > 0.5 || rain > 0.2 }

        // Jumping fish near the shore.
        fishTimer -= dt
        if fishTimer <= 0 {
            fishTimer = rng.float(2.5, 7)
            let q = randomPoint(around: player, minR: 10, maxR: 45)
            if world.height(x: q.x, z: q.y) < -1.5 {
                let a = rng.float(0, 6.28)
                fish.append(Fish(start: float3(q.x, 0, q.y), dir: float2(cos(a), sin(a)), t: 0))
                splash?(float3(q.x, 0, q.y))
            }
        }
        for i in fish.indices { fish[i].t += dt }
        fish.removeAll { f in
            if f.t > 1.0 {
                splash?(f.start + float3(f.dir.x * 2.4, 0, f.dir.y * 2.4))
                return true
            }
            return false
        }
    }

    private func populate(player: float3, world: WorldData, night: Float, rain: Float) {
        // Deer herds in meadows and forest edges.
        let herds = Set(deer.map(\.herd)).count
        if herds < 3 {
            let q = randomPoint(around: player, minR: 70, maxR: 220)
            let h = world.height(x: q.x, z: q.y)
            if h > 3 && h < 320 && world.slope(x: q.x, z: q.y) < 0.25 {
                let herd = nextHerd
                nextHerd += 1
                for _ in 0..<(2 + rng.int(4)) {
                    let p = q + float2(rng.float(-6, 6), rng.float(-6, 6))
                    deer.append(Deer(position: float3(p.x, world.height(x: p.x, z: p.y), p.y), yaw: rng.float(0, 6.28),
                                     timer: rng.float(1, 6), herd: herd))
                }
            }
        }
        // Songbird flocks over land, gulls over the coast.
        let flocks = birds.count
        if flocks < 36 {
            let q = randomPoint(around: player, minR: 40, maxR: 260)
            let h = world.height(x: q.x, z: q.y)
            let gull = h < 2
            let count = gull ? 3 : 6
            let base = max(h, 0) + (gull ? rng.float(12, 30) : rng.float(25, 55))
            let r = rng.float(15, 40)
            let speed = rng.float(0.25, 0.45) * (rng.chance(0.5) ? 1 : -1)
            for k in 0..<count {
                birds.append(Bird(center: float3(q.x, base, q.y), radius: r + rng.float(-4, 4), angle: Float(k) * 0.18 + rng.float(0, 0.1),
                                  angularSpeed: speed, height: base + rng.float(-3, 3), flap: rng.float(0, 6), gull: gull))
            }
        }
        // Butterflies on sunny days.
        if night < 0.3 && rain < 0.1 && butterflies.count < 10 {
            let q = randomPoint(around: player, minR: 4, maxR: 30)
            let h = world.height(x: q.x, z: q.y)
            if h > 2 && h < 300 {
                let p = float3(q.x, h + 1, q.y)
                let tints = [float4(1, 1, 1, 0), float4(0.4, 0.7, 1.4, 0), float4(1.3, 1.2, 0.5, 0)]
                butterflies.append(Butterfly(position: p, target: p, phase: rng.float(0, 6), tint: rng.pick(tints)))
            }
        }
    }

    func draw(_ batch: ObjectBatch, frustum: Frustum, camera: float3) {
        for d in deer {
            guard frustum.intersects(center: d.position + float3(0, 1, 0), radius: 2), simd_distance(d.position, camera) < 260 else { continue }
            let root = float4x4(translation: d.position) * .rotationY(d.yaw)
            let headDown: Float = d.grazing && !d.fleeing && d.speed < 0.3 ? 0.5 : 0
            batch.add(deerBody, root * float4x4(translation: float3(0, 0, 0)) * .rotationX(-headDown * 0.15))
            let legs: [(float3, Float)] = [(float3(-0.18, 0.92, -0.5), 0), (float3(0.18, 0.92, -0.5), .pi),
                                           (float3(-0.18, 0.92, 0.5), .pi), (float3(0.18, 0.92, 0.5), 0)]
            let amp: Float = min(d.speed * 0.12, 0.7)
            for (p, off) in legs {
                batch.add(deerLeg, root * float4x4(translation: p) * .rotationX(sin(d.phase + off) * amp))
            }
        }
        for b in birds {
            let p = b.center + float3(cos(b.angle) * b.radius, b.height - b.center.y + sin(b.angle * 2.3) * 2, sin(b.angle) * b.radius)
            guard simd_distance(p, camera) < 400, frustum.intersects(center: p, radius: 1) else { continue }
            let vel = float2(-sin(b.angle), cos(b.angle)) * (b.angularSpeed > 0 ? 1 : -1)
            let yaw = atan2(-vel.x, -vel.y)
            let bank: Float = b.angularSpeed > 0 ? 0.35 : -0.35
            let scale: Float = b.gull ? 2.2 : 1.0
            let root = float4x4(translation: p) * .rotationY(yaw) * .rotationZ(bank) * float4x4(uniformScale: scale)
            batch.add(b.gull ? gullBody : birdBody, root, castsShadow: false)
            let glide = b.gull && sin(b.flap * 0.3) > 0.2
            let f = glide ? 0.1 : sin(b.flap) * 0.9
            batch.add(b.gull ? gullWing : birdWing, root * .rotationZ(f), castsShadow: false)
            batch.add(b.gull ? gullWing : birdWing, root * .rotationY(.pi) * .rotationZ(f) , castsShadow: false)
        }
        for b in butterflies {
            guard frustum.intersects(center: b.position, radius: 0.3) else { continue }
            let f = sin(b.phase) * 1.1
            let dir = b.target - b.position
            let yaw = atan2(-dir.x, -dir.z)
            let root = float4x4(translation: b.position) * .rotationY(yaw)
            batch.add(butterflyWing, root * .rotationZ(f), tint: b.tint, castsShadow: false)
            batch.add(butterflyWing, root * float4x4(scale: float3(-1, 1, 1)) * .rotationZ(f), tint: b.tint, castsShadow: false)
        }
        for f in fish {
            let t = f.t
            let p = f.start + float3(f.dir.x * 2.4 * t, 2.2 * t * (1 - t) * 2, f.dir.y * 2.4 * t)
            let yaw = atan2(-f.dir.x, -f.dir.y)
            let pitch = (0.5 - t) * 2.2
            batch.add(fishMesh, float4x4(translation: p) * .rotationY(yaw) * .rotationX(pitch), castsShadow: false)
        }
    }
}

/// Villagers walking around their village.
final class Villagers {
    struct NPC {
        var village: Int
        var position: float3
        var yaw: Float
        var target: float3
        var wait: Float
        var phase: Float = 0
        var rig: Int
        var line: Int
        var elder: Bool
        var talking: Float = 0
        var speed: Float = 0
    }

    private(set) var npcs: [NPC] = []
    private let rigs: [CharacterRig]
    private var rng = SeededRandom(seed: 77)

    init(gpu: GPU, batch: ObjectBatch, villages: [Village], world: WorldData) {
        let looks: [CharacterLook] = [
            CharacterLook(skin: rgb(0xE0AC84), shirt: rgb(0xB8443A), pants: rgb(0x3B3A44), boots: rgb(0x4A3426), hair: rgb(0x2A1A10), accent: rgb(0xD9A441), hat: true),
            CharacterLook(skin: rgb(0xC08A62), shirt: rgb(0x3E7A5A), pants: rgb(0x5A4A3A), boots: rgb(0x3A2A1E), hair: rgb(0x1A1210), accent: rgb(0xE0D0A0)),
            CharacterLook(skin: rgb(0x8A5A3C), shirt: rgb(0xE0C04A), pants: rgb(0x2E3A5A), boots: rgb(0x2A2020), hair: rgb(0x101010), accent: rgb(0x3E8ED0), hat: true),
            CharacterLook(skin: rgb(0xF0C8A8), shirt: rgb(0x7A5AA8), pants: rgb(0x4A4A4A), boots: rgb(0x4A3426), hair: rgb(0xC8A060), accent: rgb(0xE84A5A)),
            CharacterLook(skin: rgb(0xD8A07A), shirt: rgb(0xEDE4D0), pants: rgb(0x6A4A30), boots: rgb(0x3A2A1E), hair: rgb(0xD8D8D8), accent: rgb(0x8A3E2A), cape: true),
        ]
        rigs = looks.map { CharacterRig(gpu: gpu, batch: batch, look: $0) }
        for v in villages {
            for k in 0..<5 {
                let a = rng.float(0, 6.28)
                let p = v.center.xz + float2(cos(a), sin(a)) * rng.float(4, 18)
                let pos = float3(p.x, world.height(x: p.x, z: p.y), p.y)
                npcs.append(NPC(village: v.id, position: pos, yaw: rng.float(0, 6.28), target: pos, wait: rng.float(0, 4),
                                rig: k == 0 ? 4 : rng.int(4), line: rng.int(Lore.villagerLines.count), elder: k == 0))
            }
        }
    }

    func update(dt: Float, player: float3, villages: [Village], world: WorldData, props: PropSystem) {
        for i in npcs.indices {
            var n = npcs[i]
            guard simd_distance(n.position.xz, player.xz) < 450 else { continue }
            let center = villages[n.village].center
            let toPlayer = player.xz - n.position.xz
            if n.talking > 0 {
                n.talking -= dt
                let target = atan2(-toPlayer.x, -toPlayer.y)
                n.yaw += angleDelta(n.yaw, target) * damp(6, dt)
                n.speed = 0
            } else if n.wait > 0 {
                n.wait -= dt
                n.speed += (0 - n.speed) * damp(6, dt)
                if n.wait <= 0 {
                    let a = rng.float(0, 6.28)
                    let q = center.xz + float2(cos(a), sin(a)) * rng.float(3, n.elder ? 8 : 32)
                    n.target = float3(q.x, world.height(x: q.x, z: q.y), q.y)
                }
            } else {
                let d = n.target.xz - n.position.xz
                let len = simd_length(d)
                if len < 0.8 {
                    n.wait = rng.float(2, 9)
                } else {
                    let dir = d / len
                    let target = atan2(-dir.x, -dir.y)
                    n.yaw += angleDelta(n.yaw, target) * damp(5, dt)
                    n.speed += (1.4 - n.speed) * damp(3, dt)
                    let fwd = float2(-sin(n.yaw), -cos(n.yaw))
                    var p = n.position + float3(fwd.x, 0, fwd.y) * n.speed * dt
                    let resolved = props.resolveCollisions(position: p, radius: 0.35, height: 1.8)
                    if simd_distance(resolved.xz, p.xz) > 0.01 { n.wait = 0.5 }
                    p = resolved
                    p.y = world.height(x: p.x, z: p.z)
                    if p.y < 0.4 { n.wait = 1 } else { n.position = p }
                }
            }
            n.phase += n.speed * dt / 0.95 * .pi
            npcs[i] = n
        }
    }

    func nearest(to p: float3, within r: Float) -> Int? {
        var best: Int?
        var bd = r
        for (i, n) in npcs.enumerated() {
            let d = simd_distance(n.position, p)
            if d < bd { bd = d; best = i }
        }
        return best
    }

    func talk(_ i: Int) -> NPC {
        npcs[i].talking = 5
        npcs[i].line = (npcs[i].line + 1) % Lore.villagerLines.count
        return npcs[i]
    }

    func draw(_ batch: ObjectBatch, frustum: Frustum, camera: float3, time: Float) {
        for n in npcs {
            guard simd_distance(n.position, camera) < 220, frustum.intersects(center: n.position + float3(0, 1, 0), radius: 1.2) else { continue }
            let pose: CharacterPose = n.speed > 0.3 ? .walk : .idle
            rigs[n.rig].draw(batch, position: n.position, yaw: n.yaw, pose: pose, phase: n.phase, time: time + Float(n.rig))
        }
    }
}
