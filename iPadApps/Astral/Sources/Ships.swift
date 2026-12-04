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

    init(role: ShipRole, faction: Faction, name: String, position: double3, orientation: simd_quatf) {
        self.role = role
        self.faction = faction
        self.name = name
        self.position = position
        self.orientation = orientation
    }

    var forward: float3 { orientation.forward }
    var radius: Float { role.radius }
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
        let guns = role.guns
        guard !guns.isEmpty else { return position }
        gunSide = (gunSide + 1) % guns.count
        return worldPoint(guns[gunSide])
    }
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
