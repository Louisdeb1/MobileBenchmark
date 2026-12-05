import Foundation
import simd

struct Asteroid {
    let id: UInt64
    var position: double3
    var radius: Float
    var variant: Int
    var axis: float3
    var spin: Float
    var phase: Float
    var hp: Float
    var crystal: Bool
}

/// Asteroids are generated on the fly in cells around the camera, from the belt density profiles.
final class AsteroidField {
    static let cell: Double = 3000
    static let reach = 3
    private(set) var asteroids: [Asteroid] = []
    private var belts: [BeltDef] = []
    private var seed: UInt32 = 1
    private var center = SIMD3<Int>(Int.min / 4, 0, 0)
    private var damage: [UInt64: Float] = [:]
    var mined: Set<UInt64> = []

    func configure(belts: [BeltDef], seed: UInt32) {
        self.belts = belts
        self.seed = seed
        asteroids = []
        damage = [:]
        mined = []
        center = SIMD3<Int>(Int.min / 4, 0, 0)
    }

    /// Belt density at a point (0 outside every belt).
    func density(at p: double3) -> Float {
        var best: Float = 0
        for b in belts {
            let r = (p.x * p.x + p.z * p.z).squareRoot()
            let d = (r - b.radius) / (b.width * 0.5)
            let y = p.y / b.thickness
            let v = Float(exp(-d * d * 1.5) * exp(-y * y * 2)) * b.density
            best = max(best, v)
        }
        return best
    }

    /// Name of the belt containing a point, if any.
    func beltName(at p: double3) -> String? {
        for b in belts {
            let r = (p.x * p.x + p.z * p.z).squareRoot()
            if abs(r - b.radius) < b.width * 0.6 && abs(p.y) < b.thickness * 1.5 { return b.name }
        }
        return nil
    }

    private func crystalChance(at p: double3) -> Float {
        var best: Float = 0
        for b in belts {
            let r = (p.x * p.x + p.z * p.z).squareRoot()
            if abs(r - b.radius) < b.width { best = max(best, b.crystal) }
        }
        return best
    }

    func update(camera: double3) {
        guard !belts.isEmpty else { return }
        let c = SIMD3<Int>(Int(floor(camera.x / Self.cell)), Int(floor(camera.y / Self.cell)), Int(floor(camera.z / Self.cell)))
        guard c != center else { return }
        center = c
        // Remember damage on asteroids that stay in range.
        for a in asteroids where a.hp < 1 { damage[a.id] = a.hp }
        var list: [Asteroid] = []
        let r = Self.reach
        for z in -r...r {
            for y in -r...r {
                for x in -r...r {
                    let cx = c.x + x, cy = c.y + y, cz = c.z + z
                    let origin = double3(Double(cx), Double(cy), Double(cz)) * Self.cell
                    let dens = density(at: origin + Self.cell * 0.5)
                    if dens < 0.03 { continue }
                    let key = hashCell(cx &* 31 &+ cz, cy, seed)
                    var rng = SeededRandom(seed: UInt64(key) | (UInt64(UInt32(truncatingIfNeeded: cz)) << 32))
                    let count = min(Int(dens * 2.6 + rng.float()), 5)
                    if count <= 0 { continue }
                    let crystal = crystalChance(at: origin)
                    for k in 0..<count {
                        let id = (UInt64(key) << 8) | UInt64(k) | (UInt64(UInt32(truncatingIfNeeded: cx)) << 40)
                        if mined.contains(id) { continue }
                        let pos = origin + double3(Double(rng.float()), Double(rng.float()), Double(rng.float())) * Self.cell
                        var radius = 16 + 240 * pow(rng.float(), 3.2)
                        if rng.chance(0.025) { radius = rng.float(420, 820) }
                        let axis = simd_normalize(float3(rng.float(-1, 1), rng.float(-1, 1), rng.float(-1, 1)) + float3(0.01, 0, 0))
                        let isCrystal = rng.chance(crystal) && radius < 200
                        list.append(Asteroid(id: id, position: pos, radius: radius, variant: rng.int(6), axis: axis,
                                             spin: rng.float(-0.12, 0.12), phase: rng.float(0, 6.28),
                                             hp: damage[id] ?? 1, crystal: isCrystal))
                    }
                }
            }
        }
        asteroids = list
    }

    /// Damages an asteroid (fraction of its health); returns it when destroyed.
    func hit(index: Int, damage amount: Float) -> Asteroid? {
        guard asteroids.indices.contains(index) else { return nil }
        let a = asteroids[index]
        let toughness = max(a.radius / 30, 1)
        asteroids[index].hp -= amount / (20 * toughness)
        if asteroids[index].hp <= 0 {
            mined.insert(a.id)
            asteroids.remove(at: index)
            return a
        }
        return nil
    }
}

// MARK: - Particles

struct Particle {
    var position: double3
    var velocity: float3
    var life: Float
    var maxLife: Float
    var size: Float
    var grow: Float
    var color: float3
    var intensity: Float
    var shape: SpriteShape
    var drag: Float
    /// Fixed streak vector (engine trails); zero lets streaks follow their velocity.
    var stretch = float3.zero
}

/// CPU particles (explosions, sparks, engine trails), drawn as additive sprites.
final class ParticleSystem {
    private(set) var items: [Particle] = []
    private var rng = SeededRandom(seed: 99)
    static let cap = 4000

    func clear() { items.removeAll() }

    func update(dt: Float) {
        var i = 0
        while i < items.count {
            items[i].life -= dt
            if items[i].life <= 0 {
                items.swapAt(i, items.count - 1)
                items.removeLast()
                continue
            }
            items[i].position += d3(items[i].velocity * dt)
            items[i].velocity *= max(0, 1 - items[i].drag * dt)
            items[i].size += items[i].grow * dt
            i += 1
        }
    }

    func add(_ p: Particle) {
        if items.count < Self.cap { items.append(p) }
    }

    private func randomDir() -> float3 {
        let v = float3(rng.float(-1, 1), rng.float(-1, 1), rng.float(-1, 1))
        let l = simd_length(v)
        return l > 1e-3 ? v / l : float3(0, 1, 0)
    }

    func explosion(at p: double3, velocity: float3, scale: Float, color: float3 = float3(1.0, 0.6, 0.25)) {
        // Fireball.
        for _ in 0..<Int(28 * min(scale, 3)) {
            let d = randomDir()
            add(Particle(position: p, velocity: velocity + d * rng.float(5, 40) * scale, life: rng.float(0.6, 1.4),
                         maxLife: 1.4, size: rng.float(4, 9) * scale, grow: 6 * scale, color: color,
                         intensity: rng.float(2.5, 5), shape: .dot, drag: 1.2))
        }
        // Sparks.
        for _ in 0..<Int(40 * min(scale, 3)) {
            let d = randomDir()
            let v = d * rng.float(60, 220) * scale
            add(Particle(position: p, velocity: velocity + v, life: rng.float(0.4, 1.2), maxLife: 1.2,
                         size: 0.5 * scale, grow: 0, color: float3(1.0, 0.8, 0.5), intensity: 4, shape: .streak, drag: 0.6))
        }
        // Smoke.
        for _ in 0..<Int(14 * min(scale, 3)) {
            let d = randomDir()
            add(Particle(position: p, velocity: velocity + d * rng.float(3, 15) * scale, life: rng.float(1.5, 3),
                         maxLife: 3, size: rng.float(6, 12) * scale, grow: 4 * scale, color: float3(0.3, 0.28, 0.27),
                         intensity: 0.25, shape: .dot, drag: 0.5))
        }
        // Shock ring and flash.
        add(Particle(position: p, velocity: velocity, life: 0.6, maxLife: 0.6, size: 6 * scale, grow: 120 * scale,
                     color: float3(1.0, 0.75, 0.45), intensity: 2.5, shape: .ring, drag: 0))
        add(Particle(position: p, velocity: velocity, life: 0.25, maxLife: 0.25, size: 30 * scale, grow: 40 * scale,
                     color: float3(1.0, 0.9, 0.7), intensity: 6, shape: .dot, drag: 0))
    }

    func sparks(at p: double3, color: float3, count: Int = 10, speed: Float = 80) {
        for _ in 0..<count {
            let d = randomDir()
            add(Particle(position: p, velocity: d * rng.float(speed * 0.3, speed), life: rng.float(0.2, 0.5), maxLife: 0.5,
                         size: 0.3, grow: 0, color: color, intensity: 5, shape: .streak, drag: 2))
        }
        add(Particle(position: p, velocity: .zero, life: 0.15, maxLife: 0.15, size: 3, grow: 20, color: color,
                     intensity: 4, shape: .dot, drag: 0))
    }

    func dust(at p: double3, color: float3, scale: Float) {
        for _ in 0..<16 {
            let d = randomDir()
            add(Particle(position: p + d3(d * scale * 0.5), velocity: d * rng.float(4, 20), life: rng.float(1.2, 2.6),
                         maxLife: 2.6, size: scale * rng.float(0.3, 0.6), grow: scale * 0.3, color: color,
                         intensity: 0.35, shape: .dot, drag: 0.4))
        }
    }

    /// An expanding ring of light (shock waves, jump exits).
    func shockRing(at p: double3, velocity: float3 = .zero, size: Float, grow: Float, color: float3, intensity: Float, life: Float = 0.7) {
        add(Particle(position: p, velocity: velocity, life: life, maxLife: life, size: size, grow: grow, color: color,
                     intensity: intensity, shape: .ring, drag: 0))
    }

    func trail(at p: double3, velocity: float3, color: float3, size: Float, intensity: Float) {
        add(Particle(position: p, velocity: velocity, life: 0.5, maxLife: 0.5, size: size, grow: size * 1.5,
                     color: color, intensity: intensity, shape: .dot, drag: 0))
    }

    func appendSprites(to sprites: inout [SpriteInstance], camera: double3) {
        for p in items {
            let rel = f3(p.position - camera)
            let k = p.life / p.maxLife
            let fade = p.shape == .ring ? k : k * k * (3 - 2 * k)
            var axis = float4(0, 0, 0, p.shape.rawValue)
            if p.stretch != .zero {
                axis = float4(p.stretch, p.shape.rawValue)
            } else if p.shape == .streak {
                axis = float4(p.velocity * 0.04, p.shape.rawValue)
            }
            sprites.append(SpriteInstance(posSize: float4(rel, p.size), color: float4(p.color, p.intensity * fade), axis: axis))
        }
    }
}
