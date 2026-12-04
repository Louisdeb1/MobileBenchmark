import simd

/// Small ambient life around the player: songbirds, seagulls, butterflies and jumping fish.
/// Larger animals live in FaunaSystem.
final class Wildlife {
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

    private(set) var birds: [Bird] = []
    private(set) var butterflies: [Butterfly] = []
    private(set) var fish: [Fish] = []
    private var rng = SeededRandom(seed: 2024)
    private var spawnTimer: Float = 0
    private var fishTimer: Float = 2

    private let birdBody: Int, birdWing: Int, gullBody: Int, gullWing: Int
    private let butterflyWing: Int, fishMesh: Int
    var splash: ((float3) -> Void)?
    var deerStartled: ((float3) -> Void)?

    init(gpu: GPU, batch: ObjectBatch) {
        func make(_ name: String, _ build: (inout MeshBuilder) -> Void) -> Int {
            var b = MeshBuilder()
            build(&b)
            return batch.register(GPUMesh(gpu: gpu, builder: b, label: name))
        }
        birdBody = make("Bird") { ArchipelAssets.bird(&$0, color: rgb(0x4A3A30)) }
        birdWing = make("Bird wing") { ArchipelAssets.wing(&$0, color: rgb(0x5A4A3A)) }
        gullBody = make("Gull") { ArchipelAssets.bird(&$0, color: rgb(0xF2F2EE)) }
        gullWing = make("Gull wing") { ArchipelAssets.wing(&$0, color: rgb(0xDADDE0)) }
        butterflyWing = make("Butterfly") { ArchipelAssets.butterflyWing(&$0) }
        fishMesh = make("Fish") { ArchipelAssets.fish(&$0) }
    }

    func reset() {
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

    /// Kinds of small animals currently visible near a point (bestiary ids).
    func sightings(near p: float3) -> [String] {
        var ids: [String] = []
        if birds.contains(where: { !$0.gull && simd_distance($0.center, p) < $0.radius + 45 }) { ids.append("songbird") }
        if birds.contains(where: { $0.gull && simd_distance($0.center, p) < $0.radius + 45 }) { ids.append("gull") }
        if butterflies.contains(where: { simd_distance($0.position, p) < 12 }) { ids.append("butterfly") }
        if fish.contains(where: { simd_distance($0.start, p) < 40 }) { ids.append("salmon") }
        return ids
    }
}
