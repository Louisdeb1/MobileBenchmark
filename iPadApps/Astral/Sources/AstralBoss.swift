import Foundation
import simd

/// Le Léviathan: a pirate dreadnought whose four turrets feed an impenetrable shield.
/// Destroy the turrets, then the hull; it dies in a chain of explosions.
extension AstralGame {

    /// The dreadnought, its turrets and two escorts.
    func spawnLeviathan(at p: double3, facing: float3, missionID: UUID?, sys: StarSystem) {
        let boss = makeNPC(role: .dreadnought, faction: .pirate, name: Contracts.leviathanName, at: p, facing: facing)
        boss.leader = true
        boss.missionID = missionID
        boss.state = .attack
        boss.invulnerable = true
        boss.weaponTimer = 5
        boss.escortTimer = 35
        npcs.append(boss)
        for (k, socket) in LeviathanGeometry.turrets.enumerated() {
            let t = makeNPC(role: .turret, faction: .pirate, name: "Tourelle", at: boss.worldPoint(socket), facing: facing)
            t.mount = boss
            t.mountOffset = socket
            t.missionID = missionID
            t.state = .attack
            t.fireCooldown = 0.6 + Float(k) * 0.35
            npcs.append(t)
        }
        spawnPirateGroup(at: boss.worldPoint(float3(0, -30, -170)), wing: 2, leaderName: nil, missionID: nil, sys: sys)
        bossHintShown = false
        audio.bossHorn()
    }

    func thinkBoss(_ s: Ship, dt: Float, playerActive: Bool) {
        let shielded = npcs.contains { $0.alive && $0.mount === s }
        if s.invulnerable && !shielded {
            showToast("Le bouclier du Léviathan s'effondre", "Sa coque est à nu : tout ce que vous avez !",
                      symbol: "shield.slash.fill", tone: .good)
            callout("BOUCLIER EFFONDRÉ", "Visez la coque", tone: .cool, duration: 2.4)
            audio.shieldDown()
            flashScreen(float3(0.3, 0.6, 1.0), 0.6)
            s.weaponTimer = min(s.weaponTimer, 3)
        }
        s.invulnerable = shielded
        let rel = player.position - s.position
        let d = simd_length(rel)
        let engaged = playerActive && d < 9000
        if engaged { hostileNear += 1 }

        var dir: float3
        if !engaged {
            if simd_length(s.goal - s.position) < 400 || simd_length(s.goal - s.home) > 4000 {
                let r = float3(Float.random(in: -1...1), Float.random(in: -0.2...0.2), Float.random(in: -1...1))
                s.goal = s.home + d3(r) * 2500
            }
            dir = f3(s.goal - s.position)
        } else if d > 2400 {
            dir = f3(rel / d)
        } else {
            // Broadside on, circling, so that every turret can bear.
            let toward = f3(rel / d)
            var side = simd_cross(toward, float3(0, 1, 0))
            if simd_length(side) < 0.1 { side = float3(1, 0, 0) }
            dir = simd_normalize(simd_normalize(side) + toward * 0.25)
        }
        fly(s, toward: dir, throttle: engaged ? 0.9 : 0.35, dt: dt)
        guard engaged else { return }

        s.weaponTimer -= dt
        if s.weaponTimer <= 0 && d < 5500 {
            s.weaponTimer = shielded ? 7.5 : 4.5
            launchBossMissiles(s)
        }
        s.escortTimer -= dt
        if s.escortTimer <= 0 {
            s.escortTimer = 40
            let fighters = npcs.filter { $0.alive && $0.role == .pirate }.count
            if fighters < 4, let sys = system {
                spawnPirateGroup(at: s.worldPoint(float3(0, -30, -150)), wing: 2, leaderName: nil, missionID: nil, sys: sys)
                showToast("Le Léviathan lâche ses chasseurs", "Deux Écorcheurs jaillissent de sa soute.", symbol: "airplane", tone: .warning)
            }
        }
    }

    /// A turret rides its socket, swings towards the player and fires twin bolts.
    func thinkTurret(_ s: Ship, mount m: Ship, dt: Float, playerActive: Bool) {
        s.position = m.worldPoint(s.mountOffset)
        s.velocity = m.velocity
        guard playerActive && player.alive else { return }
        let rel = player.position - s.position
        let d = simd_length(rel)
        guard d < 3400, d > 1 else { return }
        // It cannot fire through its own hull: the player must be above the socket's horizon.
        let socketUp = m.orientation.act(simd_normalize(s.mountOffset * float3(1, 1, 0.15) + float3(0, 0.5, 0)))
        if simd_dot(f3(rel / d), socketUp) < -0.25 { return }
        let aim = simd_normalize(f3(rel) + (player.velocity - s.velocity) * Float(d / 1500))
        s.steer(toward: aim, dt: dt, rate: s.turnRate)
        if simd_dot(s.forward, aim) > 0.95 && d < 3000 { npcFire(s, at: player.position, targetVelocity: player.velocity) }
    }

    func launchBossMissiles(_ s: Ship) {
        for (k, tube) in LeviathanGeometry.tubes.enumerated() {
            let side: Float = k == 0 ? -1 : 1
            let v = s.velocity + s.forward * 90 + s.orientation.right * (35 * side) - s.orientation.up * 15
            missiles.append(Missile(position: s.worldPoint(tube), velocity: v, target: nil, targetsPlayer: true, faction: .pirate,
                                    damage: 30, life: 9, topSpeed: 640, turnRate: 1.45))
        }
        let heard = Float(simd_length(s.position - (renderer?.camera.position ?? player.position)))
        audio.missileLaunch(volume: max(0.3, 1 - heard / 6000))
    }

    // MARK: Death

    /// The hull is broken: explosions run along it for a few seconds before the final blast.
    func startWreck(_ s: Ship) {
        let axis = simd_normalize(float3(Float.random(in: -1...1), Float.random(in: -0.4...0.4), Float.random(in: -1...1)) + float3(0.001, 0, 0))
        wrecks.append(Wreck(position: s.position, velocity: s.velocity * 0.5, orientation: s.orientation, spinAxis: axis,
                            role: s.role, duration: 2.8))
        particles.explosion(at: s.position, velocity: s.velocity * 0.3, scale: 2.5)
        audio.explosion(big: true)
        shake = max(shake, 0.7)
    }

    func updateWrecks(dt: Float) {
        guard !wrecks.isEmpty else { return }
        let cam = renderer?.camera.position ?? player.position
        var i = 0
        while i < wrecks.count {
            var w = wrecks[i]
            w.timer += dt
            w.position += d3(w.velocity * dt)
            w.orientation = simd_normalize(simd_quatf(angle: 0.06 * dt, axis: w.spinAxis) * w.orientation)
            let boxes = w.role.hullBoxes
            w.nextBlast -= dt
            if w.nextBlast <= 0 && !boxes.isEmpty {
                w.nextBlast = Float.random(in: 0.12...0.3)
                let box = boxes[Int.random(in: 0..<boxes.count)]
                let local = box.center + box.half * float3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1))
                let p = w.position + d3(w.orientation.act(local))
                particles.explosion(at: p, velocity: w.velocity, scale: Float.random(in: 1.0...2.2))
                if Bool.random() { spawnDebris(at: p, velocity: w.velocity, count: 2, scale: 1.4) }
                let heard = Float(simd_length(p - cam))
                audio.explosion(big: Bool.random(), volume: max(0.25, 1 - heard / 7000))
                shake = max(shake, 0.35 * saturate(1 - heard / 6000))
            }
            if w.timer >= w.duration {
                wrecks.swapAt(i, wrecks.count - 1)
                wrecks.removeLast()
                finalBlast(w, camera: cam)
                continue
            }
            wrecks[i] = w
            i += 1
        }
    }

    private func finalBlast(_ w: Wreck, camera cam: double3) {
        let fwd = w.orientation.forward
        particles.explosion(at: w.position, velocity: w.velocity, scale: 7, color: float3(1.0, 0.7, 0.35))
        for z: Float in [-70, 70] {
            particles.explosion(at: w.position + d3(fwd * z), velocity: w.velocity, scale: 4)
        }
        particles.shockRing(at: w.position, velocity: w.velocity, size: 30, grow: 1400, color: float3(1.0, 0.85, 0.6), intensity: 3, life: 1.4)
        particles.shockRing(at: w.position, velocity: w.velocity, size: 20, grow: 700, color: float3(0.6, 0.8, 1.0), intensity: 2, life: 1.8)
        spawnDebris(at: w.position, velocity: w.velocity, count: 22, scale: 3.2)
        audio.explosion(big: true)
        audio.bossDeath()
        let heard = Float(simd_length(w.position - cam))
        let near = saturate(1 - heard / 9000)
        flashScreen(float3(1.0, 0.92, 0.8), 0.4 + 1.2 * near)
        shake = max(shake, 1.6 * near)
        slowMo = 1.3
        callout("LE LÉVIATHAN EST TOMBÉ", "La Lanterne respire enfin", tone: .gold, duration: 3.5)
    }

    /// Health bar data while the dreadnought is near.
    func bossInfo() -> BossInfo? {
        guard let boss = npcs.first(where: { $0.alive && $0.role == .dreadnought }),
              simd_length(boss.position - player.position) < 14_000 else { return nil }
        let turrets = npcs.filter { $0.alive && $0.mount === boss }.count
        return BossInfo(name: boss.name,
                        hull: (Double(boss.hull / max(boss.maxHull, 1)) * 100).rounded() / 100,
                        shield: (Double(boss.shield / max(boss.maxShield, 1)) * 100).rounded() / 100,
                        shielded: boss.invulnerable, turrets: turrets, turretsMax: LeviathanGeometry.turrets.count)
    }
}
