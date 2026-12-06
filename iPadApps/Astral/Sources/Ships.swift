import Foundation
import simd

enum Faction {
    case player, pirate, police, civilian

    func hostile(to other: Faction) -> Bool {
        switch (self, other) {
        case (.pirate, .player), (.player, .pirate), (.pirate, .police), (.police, .pirate), (.pirate, .civilian):
            return true
        default:
            return false
        }
    }
}

enum AIState {
    case idle, travel, patrol, attack, evade, leave
}

/// Any ship in flight: the player's or an NPC.
final class Ship {
    let role: ShipRole
    var faction: Faction
    var name: String
    var position: double3
    var velocity = float3.zero
    var orientation: simd_quatf
    var angular = float3.zero
    var throttle: Float = 0
    var maxHull: Float = 100
    var hull: Float = 100
    var maxShield: Float = 60
    var shield: Float = 60
    var maxSpeed: Float = 220
    var turnRate: Float = 1.1
    var damage: Float = 8
    var fireInterval: Float = 0.45
    var fireCooldown: Float = 0
    var sinceHit: Float = 10
    var alive = true
    var engine: Float = 0
    var hitFlash: Float = 0
    var gunSide = 0

    // AI
    var state: AIState = .idle
    var target: Int? = nil          // index into the NPC list, -1 = the player
    var goal = double3.zero
    var home = double3.zero
    var timer: Float = 0
    var missionID: UUID? = nil
    var bounty = 0
    var leader = false

    // Capital ships and their turrets.
    var invulnerable = false
    weak var mount: Ship?           // the hull a turret is bolted to
    var mountOffset = float3.zero   // turret position in the mount's ship space
    var weaponTimer: Float = 3
    var missileRack = 0             // missiles a pirate still carries
    var escortTimer: Float = 30

    // The player's hull layout (nil: the role's own).
    var engineMounts: [float3]?
    var gunMounts: [float3]?
    var hullRadius: Float?
    var flameTint: float3?
    var flameSize: Float?

    init(role: ShipRole, faction: Faction, name: String, position: double3, orientation: simd_quatf) {
        self.role = role
        self.faction = faction
        self.name = name
        self.position = position
        self.orientation = orientation
    }

    var forward: float3 { orientation.forward }
    var radius: Float { hullRadius ?? role.radius }
    var engines: [float3] { engineMounts ?? role.engines }
    var guns: [float3] { gunMounts ?? role.guns }
    var flameColor: float3 { flameTint ?? role.flameColor }
    var flameScale: Float { flameSize ?? role.flameScale }
    var speed: Float { simd_length(velocity) }

    /// Applies damage to the shield, then the hull. Returns true when the ship is destroyed.
    @discardableResult
    func takeDamage(_ amount: Float) -> Bool {
        guard alive else { return false }
        sinceHit = 0
        hitFlash = 1
        if shield > 0 {
            let absorbed = min(shield, amount)
            shield -= absorbed
            hull -= (amount - absorbed)
        } else {
            hull -= amount
        }
        if hull <= 0 {
            hull = 0
            alive = false
            return true
        }
        return false
    }

    /// Recharges the shield a few seconds after the last hit.
    func regenerate(dt: Float, rate: Float = 8) {
        sinceHit += dt
        hitFlash = max(0, hitFlash - dt * 3)
        if sinceHit > 3 { shield = min(maxShield, shield + rate * dt) }
    }

    /// Turns the nose towards a world direction at a limited rate, keeping the ship roughly upright.
    func steer(toward desired: float3, dt: Float, rate: Float) {
        let len = simd_length(desired)
        guard len > 1e-5 else { return }
        let d = desired / len
        let f = forward
        let angle = acos(clampf(simd_dot(f, d), -1, 1))
        if angle > 1e-4 {
            var axis = simd_cross(f, d)
            if simd_length(axis) < 1e-5 { axis = orientation.up }
            let step = min(angle, rate * dt)
            orientation = simd_normalize(simd_quatf(angle: step, axis: simd_normalize(axis)) * orientation)
        }
        let roll = orientation.right.y
        if abs(roll) > 0.002 {
            orientation = simd_normalize(orientation * simd_quatf(angle: roll * min(1, dt * 1.5), axis: float3(0, 0, -1)))
        }
    }

    /// World position of a point given in ship space.
    func worldPoint(_ local: float3) -> double3 { position + d3(orientation.act(local)) }

    /// Next gun muzzle (alternating sides).
    func nextMuzzle() -> double3 {
        let guns = self.guns
        guard !guns.isEmpty else { return position }
        gunSide = (gunSide + 1) % guns.count
        return worldPoint(guns[gunSide])
    }

    // MARK: Hit tests

    /// Where along the segment a→b (0…1) a shot first touches the hull, if it does.
    /// Small ships are spheres; capital ships use their armour boxes.
    func hitEntry(from a: double3, to b: double3, pad: Double = 0) -> Double? {
        let boxes = role.hullBoxes
        if boxes.isEmpty {
            let sd = segmentDistance(position, a, b)
            return sd.distance < Double(radius) + pad ? sd.t : nil
        }
        let inv = orientation.inverse
        let la = inv.act(f3(a - position))
        let lb = inv.act(f3(b - position))
        let d = lb - la
        let grow = Float(pad)
        var best: Float?
        for box in boxes {
            let o = la - box.center
            let h = box.half + float3(repeating: grow)
            var t0: Float = 0
            var t1: Float = 1
            var hit = true
            for k in 0..<3 {
                if abs(d[k]) < 1e-6 {
                    if abs(o[k]) > h[k] { hit = false; break }
                } else {
                    var ta = (-h[k] - o[k]) / d[k]
                    var tb = (h[k] - o[k]) / d[k]
                    if ta > tb { swap(&ta, &tb) }
                    t0 = max(t0, ta)
                    t1 = min(t1, tb)
                    if t0 > t1 { hit = false; break }
                }
            }
            if hit, best.map({ t0 < $0 }) ?? true { best = t0 }
        }
        return best.map { Double($0) }
    }

    /// Distance from a point to the hull surface (negative inside).
    func surfaceDistance(to p: double3) -> Double {
        let boxes = role.hullBoxes
        if boxes.isEmpty { return simd_length(p - position) - Double(radius) }
        let local = orientation.inverse.act(f3(p - position))
        var best = Float.greatestFiniteMagnitude
        for box in boxes {
            let q = simd_abs(local - box.center) - box.half
            let outside = simd_length(simd_max(q, float3.zero))
            let inside = min(max(q.x, max(q.y, q.z)), 0)
            best = min(best, outside + inside)
        }
        return Double(best)
    }

    /// Push-out of a sphere (centre p, radius r) from the hull boxes, in world space.
    func hullContact(_ p: double3, radius r: Float) -> (normal: float3, depth: Float)? {
        let boxes = role.hullBoxes
        guard !boxes.isEmpty else { return nil }
        let local = orientation.inverse.act(f3(p - position))
        var best: (normal: float3, depth: Float)?
        for box in boxes {
            let rel = local - box.center
            let clamped = simd_min(simd_max(rel, -box.half), box.half)
            let diff = rel - clamped
            let dist = simd_length(diff)
            var n: float3
            var depth: Float
            if dist > 1e-4 {
                if dist >= r { continue }
                n = diff / dist
                depth = r - dist
            } else {
                // Centre inside the box: leave through the nearest face.
                let q = box.half - simd_abs(rel)
                if q.x < q.y && q.x < q.z {
                    n = float3(rel.x >= 0 ? 1 : -1, 0, 0)
                    depth = q.x + r
                } else if q.y < q.z {
                    n = float3(0, rel.y >= 0 ? 1 : -1, 0)
                    depth = q.y + r
                } else {
                    n = float3(0, 0, rel.z >= 0 ? 1 : -1)
                    depth = q.z + r
                }
            }
            if let cur = best, cur.depth >= depth { continue }
            best = (n, depth)
        }
        guard let b = best else { return nil }
        return (orientation.act(b.normal), b.depth)
    }
}

/// An armour box of a capital ship, in ship space (metres).
struct HullBox {
    var center: float3
    var half: float3
}

/// Inputs of the player's flight for one frame.
struct FlightInput {
    var steer = float2.zero        // x: right, y: nose up
    var roll: Float = 0
    var throttle: Float = 0
    var boost = false
}

enum FlightModel {
    /// Player flight: rate-controlled rotation with auto-levelling, and a flight assist that keeps
    /// the velocity aligned with the nose (except in cruise, handled by the caller).
    static func fly(_ ship: Ship, input: FlightInput, stats: ShipStats, cruising: Bool, dt: Float) {
        let turn = stats.turnRate * (cruising ? 0.55 : 1)
        let f = ship.forward
        let right = ship.orientation.right
        let up = ship.orientation.up
        let yawCmd = -input.steer.x * turn * 0.85
        let pitchCmd = input.steer.y * turn
        // Bank into turns and level the wings when flying flat.
        let level = (1 - abs(f.y)) * (1 - abs(f.y))
        let desiredRightY = clampf(yawCmd * 0.35, -0.5, 0.5)
        var rollCmd = input.roll * turn * 1.4 + (right.y - desiredRightY) * 2.2 * level
        if up.y < -0.2 && abs(input.roll) < 0.1 { rollCmd += 0.9 * level }
        let target = float3(pitchCmd, yawCmd, clampf(rollCmd, -2.5, 2.5))
        ship.angular += (target - ship.angular) * damp(6, dt)
        let a = ship.angular * dt
        var q = ship.orientation
        q = q * simd_quatf(angle: a.x, axis: float3(1, 0, 0))
        q = q * simd_quatf(angle: a.y, axis: float3(0, 1, 0))
        q = q * simd_quatf(angle: a.z, axis: float3(0, 0, -1))
        ship.orientation = simd_normalize(q)
        if !cruising {
            let top = stats.maxSpeed * (input.boost ? 1.9 : 1)
            let goal = ship.forward * (input.throttle * top)
            var dv = goal - ship.velocity
            let maxDv = stats.accel * dt * (input.boost ? 1.7 : 1)
            let l = simd_length(dv)
            if l > maxDv { dv *= maxDv / l }
            ship.velocity += dv
        }
        ship.engine += ((input.boost ? 1.5 : input.throttle) - ship.engine) * damp(5, dt)
    }
}

/// A laser bolt.
struct Bolt {
    var position: double3
    var velocity: float3
    var life: Float
    var damage: Float
    var faction: Faction
    var color: float3
}

/// A guided missile. Player missiles chase a locked ship (or fly straight); pirate ones chase the player.
struct Missile {
    var position: double3
    var velocity: float3
    var target: Ship?
    var targetsPlayer: Bool
    var faction: Faction
    var damage: Float
    var life: Float
    var topSpeed: Float
    var turnRate: Float
    var age: Float = 0
    var smokeTimer: Float = 0
}

/// A tumbling hull fragment thrown out by an explosion.
struct Debris {
    var position: double3
    var velocity: float3
    var axis: float3
    var spin: Float
    var angle: Float
    var scale: Float
    var life: Float
    var variant: Int
    var burning: Bool
    var smokeTimer: Float = 0
}

/// A dying capital ship: chained explosions along the hull, then the final blast.
struct Wreck {
    var position: double3
    var velocity: float3
    var orientation: simd_quatf
    var spinAxis: float3
    var role: ShipRole
    var timer: Float = 0
    var duration: Float
    var nextBlast: Float = 0
}

/// Floating cargo: ore from asteroids, canisters from wrecks.
struct Loot {
    var position: double3
    var velocity: float3
    var good: Good
    var amount: Int
    var credits: Int
    var life: Float
    var spin: Float
    var canister: Bool
}
