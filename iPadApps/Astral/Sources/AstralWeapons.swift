import Foundation
import simd

/// Turns a unit vector towards another by at most `maxAngle` radians.
func turnVector(_ v: float3, toward w: float3, maxAngle: Float) -> float3 {
    let angle = acos(clampf(simd_dot(v, w), -1, 1))
    if angle <= maxAngle { return w }
    var axis = simd_cross(v, w)
    let l = simd_length(axis)
    if l < 1e-5 {
        axis = abs(v.y) < 0.9 ? simd_normalize(simd_cross(v, float3(0, 1, 0))) : float3(1, 0, 0)
    } else {
        axis /= l
    }
    return simd_normalize(simd_quatf(angle: maxAngle, axis: axis).act(v))
}

private func randomUnit() -> float3 {
    let v = float3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1))
    let l = simd_length(v)
    return l > 1e-3 ? v / l : float3(0, 1, 0)
}

/// Missiles and their lock-on, hull debris, engine trails and the combat feedback (hit marks, streaks).
extension AstralGame {

    /// Missile tubes of the current hull.
    var missileCapacity: Int { stats.missiles }

    /// Missiles left in the rack (a new save starts full).
    var missileCount: Int { min(save.missileStock ?? missileCapacity, missileCapacity) }

    func clearWeapons() {
        missiles.removeAll()
        debris.removeAll()
        wrecks.removeAll()
        lockShip = nil
        lockProgress = 0
        missileWarningActive = false
        streak = 0
        streakTimer = 0
        slowMo = 0
        world.interrupt()
    }

    // MARK: Lock-on

    /// Keeping a hostile in front of the nose for about a second locks a missile on it.
    func updateLock(dt: Float, active: Bool) {
        guard active, missileCount > 0 else {
            lockShip = nil
            lockProgress = 0
            return
        }
        let fwd = player.forward
        var best: Ship?
        var bestScore: Float = -1
        for s in npcs where s.alive && s.faction.hostile(to: .player) && !s.invulnerable {
            let rel = f3(s.position - player.position)
            let d = simd_length(rel)
            if d > 4500 || d < 25 { continue }
            let current = s === lockShip
            let facing = simd_dot(rel / d, fwd)
            // A lock holds in a slightly wider cone than it takes to acquire one.
            if facing < (current ? 0.9 : 0.94) { continue }
            let score = facing - d / 30_000 + (current ? 0.05 : 0)
            if score > bestScore {
                bestScore = score
                best = s
            }
        }
        guard let target = best else {
            lockShip = nil
            lockProgress = 0
            return
        }
        if target !== lockShip {
            lockShip = target
            lockProgress = 0
        }
        let before = lockProgress
        lockProgress = min(1, lockProgress + dt / 1.1)
        if before < 1 && lockProgress >= 1 {
            audio.lockOn()
        } else if lockProgress < 1 && Int(before * 5) != Int(lockProgress * 5) {
            audio.lockTick()
        }
    }

    // MARK: Missiles

    /// Drops a missile from under a wing: it chases the locked ship, or flies straight without a lock.
    func launchPlayerMissile() {
        guard missileCooldown <= 0 else { return }
        guard missileCount > 0 else {
            audio.deny()
            showToast("Soute à missiles vide", "Les stations rechargent vos missiles gratuitement.", symbol: "paperplane", tone: .warning)
            return
        }
        missileCooldown = 0.55
        save.missileStock = missileCount - 1
        missileSide = -missileSide
        let locked: Ship? = lockProgress >= 1 ? lockShip : nil
        let rot = player.orientation
        let origin = player.worldPoint(float3(2.6 * missileSide, -1.1, -1))
        let v = player.velocity + rot.forward * 70 - rot.up * 22 + rot.right * (10 * missileSide)
        missiles.append(Missile(position: origin, velocity: v, target: locked, targetsPlayer: false, faction: .player,
                                damage: 95, life: 7, topSpeed: 1050, turnRate: 3.4))
        particles.sparks(at: origin, color: float3(1.0, 0.8, 0.5), count: 6, speed: 30)
        audio.missileLaunch()
    }

    func updateMissiles(dt: Float, sys: StarSystem) {
        let playerTargetable = player.alive && docked == nil && dockingStation == nil
        var warning = false
        var i = 0
        while i < missiles.count {
            var m = missiles[i]
            if m.life <= 0 {
                fizzle(m)
                missiles.swapAt(i, missiles.count - 1)
                missiles.removeLast()
                continue
            }
            m.age += dt
            m.life -= dt
            let from = m.position

            // Guidance: lead the target and turn at a limited rate.
            var aim: (position: double3, velocity: float3)?
            if m.targetsPlayer {
                if playerTargetable { aim = (player.position, player.velocity) }
            } else if let t = m.target {
                if t.alive {
                    aim = (t.position, t.velocity)
                } else {
                    m.target = nil
                }
            }
            let speed = simd_length(m.velocity)
            var dir = speed > 1 ? m.velocity / speed : float3(0, 0, -1)
            if m.age > 0.28, let a = aim {
                let rel = f3(a.position - m.position)
                let d = max(simd_length(rel), 1)
                let closing = max(200, simd_dot(m.velocity - a.velocity, rel / d))
                let lead = rel + a.velocity * min(d / closing, 2.5)
                dir = turnVector(dir, toward: simd_normalize(lead), maxAngle: m.turnRate * dt)
            }
            let accel: Float = m.age < 0.25 ? 120 : 700
            m.velocity = dir * min(m.topSpeed, speed + accel * dt)
            m.position += d3(m.velocity * dt)

            // Smoke and the rocket flame.
            m.smokeTimer -= dt
            if m.smokeTimer <= 0 {
                m.smokeTimer = 0.025
                let back = m.position - d3(dir * 2.6)
                let hostile = m.targetsPlayer
                particles.add(Particle(position: back, velocity: -dir * 18 + randomUnit() * 4, life: 1.5, maxLife: 1.5,
                                       size: 0.9, grow: 3.4, color: hostile ? float3(0.55, 0.33, 0.3) : float3(0.45, 0.47, 0.52),
                                       intensity: 0.34, shape: .dot, drag: 0.8))
                particles.add(Particle(position: back, velocity: -dir * 40, life: 0.12, maxLife: 0.12, size: 1.5, grow: 2,
                                       color: hostile ? float3(1.0, 0.35, 0.2) : float3(1.0, 0.75, 0.4), intensity: 4,
                                       shape: .dot, drag: 0))
            }

            // Fuses: the player for pirate missiles; the nearest hull crossed for the player's.
            var boom: double3?
            var victim: Ship?
            if m.targetsPlayer {
                if playerTargetable && segmentDistance(player.position, from, m.position).distance < Double(player.radius) + 7 {
                    boom = m.position
                }
                if playerTargetable && simd_length(m.position - player.position) < 3500 { warning = true }
            } else {
                var best = Double.greatestFiniteMagnitude
                for s in npcs where s.alive && m.faction.hostile(to: s.faction) {
                    let pad: Double = s === m.target ? 9 : 2
                    if let t = s.hitEntry(from: from, to: m.position, pad: pad), t < best {
                        best = t
                        victim = s
                    }
                }
                if victim != nil { boom = from + (m.position - from) * best }
            }
            if boom == nil {
                if sys.nearestSurface(to: m.position).distance < 0 {
                    boom = m.position
                } else {
                    for a in field.asteroids {
                        let r = Double(a.radius) * 0.9
                        if simd_length_squared(a.position - m.position) < r * r {
                            boom = m.position
                            break
                        }
                    }
                }
            }
            if let p = boom {
                missiles.swapAt(i, missiles.count - 1)
                missiles.removeLast()
                detonate(m, at: p, direct: victim)
                continue
            }
            missiles[i] = m
            i += 1
        }
        missileWarningActive = warning
        if warning {
            missileBeep -= dt
            if missileBeep <= 0 {
                missileBeep = 0.42
                audio.missileWarning()
            }
        } else {
            missileBeep = 0
        }
    }

    private func detonate(_ m: Missile, at p: double3, direct: Ship?) {
        particles.explosion(at: p, velocity: m.velocity * 0.05, scale: 0.85, color: float3(1.0, 0.62, 0.3))
        particles.shockRing(at: p, size: 4, grow: 160, color: float3(1.0, 0.8, 0.55), intensity: 2.2, life: 0.5)
        let heard = Float(simd_length(p - (renderer?.camera.position ?? player.position)))
        audio.explosion(big: false, volume: max(0.15, 0.9 - heard / 5000))
        if heard < 500 { shake = max(shake, 0.6 * (1 - heard / 500)) }
        if m.targetsPlayer {
            let d = simd_length(player.position - p)
            if d < 70 {
                damagePlayer(m.damage * Float(max(0.3, 1 - d / 70)), cause: "Pulvérisé par un missile pirate")
                shake = max(shake, 0.9)
            }
            return
        }
        for s in npcs where s.alive && m.faction.hostile(to: s.faction) {
            let d = s === direct ? 0 : s.surfaceDistance(to: p)
            if d > 55 { continue }
            hitNPC(s, damage: m.damage * Float(max(0.3, 1 - max(d, 0) / 55)), by: m.faction, at: p)
        }
    }

    /// A missile that ran out of fuel or was shot down: a small harmless burst.
    private func fizzle(_ m: Missile) {
        particles.explosion(at: m.position, velocity: m.velocity * 0.1, scale: 0.4, color: float3(1.0, 0.7, 0.4))
    }

    // MARK: Debris

    func spawnDebris(at p: double3, velocity: float3, count: Int, scale: Float) {
        for _ in 0..<count {
            let dir = randomUnit()
            let speed = Float.random(in: 15...70) * (0.7 + scale * 0.3)
            debris.append(Debris(position: p + d3(dir * scale * 2), velocity: velocity + dir * speed, axis: randomUnit(),
                                 spin: Float.random(in: 1...4.5), angle: Float.random(in: 0...6.28),
                                 scale: scale * Float.random(in: 0.6...1.5), life: Float.random(in: 3...6.5),
                                 variant: Int.random(in: 0..<4), burning: Float.random(in: 0...1) < 0.65))
        }
        if debris.count > 90 { debris.removeFirst(debris.count - 90) }
    }

    func updateDebris(dt: Float) {
        var i = 0
        while i < debris.count {
            var d = debris[i]
            d.life -= dt
            if d.life <= 0 {
                debris.swapAt(i, debris.count - 1)
                debris.removeLast()
                continue
            }
            d.position += d3(d.velocity * dt)
            d.velocity *= 1 - min(1, 0.12 * dt)
            d.angle += d.spin * dt
            if d.burning && d.life > 0.8 {
                d.smokeTimer -= dt
                if d.smokeTimer <= 0 {
                    d.smokeTimer = 0.045
                    let fire = Bool.random()
                    particles.add(Particle(position: d.position, velocity: d.velocity * 0.15, life: fire ? 0.35 : 1.2,
                                           maxLife: fire ? 0.35 : 1.2, size: (fire ? 0.9 : 1.3) * d.scale,
                                           grow: (fire ? 1.5 : 3) * d.scale,
                                           color: fire ? float3(1.0, 0.55, 0.22) : float3(0.32, 0.29, 0.28),
                                           intensity: fire ? 3 : 0.3, shape: .dot, drag: 0.6))
                }
            }
            debris[i] = d
            i += 1
        }
    }

    // MARK: Engine trails

    /// Thin light trails behind every engine, drawn as streaks that bridge the gap since the last frame.
    func emitEngineTrails(dt: Float) {
        trailTimer += dt
        guard trailTimer >= 1.0 / 60 else { return }
        let step = min(trailTimer, 0.1)
        trailTimer = 0
        let cam = renderer?.camera.position ?? player.position
        func emit(_ s: Ship, intensity: Float, life: Float) {
            let power = s.engine
            guard power > 0.3 else { return }
            var stretch = -s.velocity * step * 1.3
            let len = simd_length(stretch)
            if len < 0.5 { return }
            if len > 45 { stretch *= 45 / len }
            let fs = s.flameScale
            for e in s.engines {
                particles.add(Particle(position: s.worldPoint(e), velocity: .zero, life: life, maxLife: life, size: 0.32 * fs,
                                       grow: 0.8 * fs, color: s.flameColor, intensity: intensity * min(power, 1.5),
                                       shape: .streak, drag: 0, stretch: stretch))
            }
        }
        let flying = hud.overlay == .none && docked == nil && dockingStation == nil
        if flying && player.alive && cruiseState != 2 {
            // About 14 m long behind the player, so it never sweeps through the chase camera.
            emit(player, intensity: 1.0, life: min(0.4, 14 / max(player.speed, 1)))
        }
        for s in npcs where s.alive && s.role != .turret {
            if simd_length_squared(s.position - cam) < 7000 * 7000 { emit(s, intensity: 1.1, life: 0.4) }
        }
    }

    // MARK: Feedback

    /// A big word in the middle of the screen.
    func callout(_ title: String, _ detail: String? = nil, tone: AstralCallout.Tone = .neutral, duration: Float = 1.7) {
        calloutSerial += 1
        hud.callout = AstralCallout(id: calloutSerial, title: title, detail: detail?.frenchSpacing, tone: tone)
        calloutTimer = duration
    }

    /// Kill confirmation, and a bonus for chained kills.
    func registerKill(_ s: Ship) {
        killMarker = 1
        streak = streakTimer > 0 ? streak + 1 : 1
        streakTimer = 7
        if streak >= 2 {
            let bonus = 150 * (streak - 1)
            save.credits += bonus
            save.earned += bonus
            let names = [2: "DOUBLÉ", 3: "TRIPLÉ", 4: "QUADRUPLÉ"]
            callout(names[streak] ?? "SÉRIE DE \(streak)", "Prime de série : +\(formatCredits(bonus))", tone: .gold)
            audio.streak(streak)
        } else if s.role == .turret {
            callout("TOURELLE DÉTRUITE")
        } else if s.role != .dreadnought {
            callout("ABATTU", s.leader ? s.name : nil)
        }
    }

    func tickCombatFeedback(dt: Float) {
        hitMarker = max(0, hitMarker - dt * 4)
        killMarker = max(0, killMarker - dt * 1.6)
        if streakTimer > 0 {
            streakTimer -= dt
            if streakTimer <= 0 { streak = 0 }
        }
        if calloutTimer > 0 {
            calloutTimer -= dt
            if calloutTimer <= 0 { hud.callout = nil }
        }
    }
}
