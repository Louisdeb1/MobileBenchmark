import Foundation
import simd

/// Weapons, NPC behaviour, mining, floating cargo and encounters.
extension AstralGame {

    static let traderNames = ["Lourde-Mésange", "Bonne-Espérance", "Fret 12", "Marie-Galante", "Vieux-Boulier", "Belle-de-Vey",
                              "Saint-Corentin", "Grand-Hareng", "Abeille", "Patiente"]

    // MARK: Player weapons

    func fireLaser() {
        guard fireCooldown <= 0 else { return }
        fireCooldown = player.fireInterval
        let muzzle = player.nextMuzzle()
        var dir = player.forward
        if settings.aimAssist, let assisted = assistedAim(from: muzzle) { dir = assisted }
        bolts.append(Bolt(position: muzzle, velocity: player.velocity + dir * 1900, life: 1.4, damage: stats.laserDamage,
                          faction: .player, color: float3(0.35, 0.85, 1.0)))
        particles.trail(at: muzzle, velocity: player.velocity, color: float3(0.4, 0.9, 1.0), size: 1.4, intensity: 3)
        audio.laser(enemy: false, volume: 0.75)
    }

    /// Leads the nearest hostile inside a narrow cone in front of the nose.
    private func assistedAim(from muzzle: double3) -> float3? {
        var best: (score: Float, dir: float3)?
        let fwd = player.forward
        for s in npcs where s.alive && s.faction.hostile(to: .player) && !s.invulnerable {
            let rel = f3(s.position - muzzle)
            let d = simd_length(rel)
            if d > 2600 || d < 1 { continue }
            let lead = rel + (s.velocity - player.velocity) * (d / 1900)
            let dir = simd_normalize(lead)
            let score = simd_dot(dir, fwd)
            if score < 0.985 { continue }
            if let b = best, b.score >= score { continue }
            best = (score, dir)
        }
        return best?.dir
    }

    // MARK: NPCs

    func makeNPC(role: ShipRole, faction: Faction, name: String, at p: double3, facing dir: float3) -> Ship {
        let s = Ship(role: role, faction: faction, name: name, position: p, orientation: simd_quatf.looking(dir))
        switch role {
        case .pirate:
            s.maxHull = 70; s.maxShield = 40; s.maxSpeed = 235; s.turnRate = 1.15; s.damage = 6; s.fireInterval = 0.42
        case .police:
            s.maxHull = 110; s.maxShield = 80; s.maxSpeed = 250; s.turnRate = 1.2; s.damage = 8; s.fireInterval = 0.38
        case .trader:
            s.maxHull = 260; s.maxShield = 60; s.maxSpeed = 140; s.turnRate = 0.4; s.damage = 0; s.fireInterval = 10
        case .dreadnought:
            s.maxHull = 2600; s.maxShield = 700; s.maxSpeed = 55; s.turnRate = 0.1; s.damage = 0; s.fireInterval = 10
        case .turret:
            s.maxHull = 150; s.maxShield = 70; s.maxSpeed = 0; s.turnRate = 1.5; s.damage = 9; s.fireInterval = 0.5
        case .player:
            break
        }
        s.hull = s.maxHull
        s.shield = s.maxShield
        s.velocity = dir * s.maxSpeed * 0.5
        s.home = p
        s.goal = p
        return s
    }

    private func targetState(_ t: Int, playerActive: Bool) -> (position: double3, velocity: float3)? {
        if t == -1 { return playerActive && player.alive ? (player.position, player.velocity) : nil }
        guard npcs.indices.contains(t), npcs[t].alive else { return nil }
        return (npcs[t].position, npcs[t].velocity)
    }

    func fly(_ s: Ship, toward dir: float3, throttle: Float, dt: Float) {
        s.steer(toward: dir, dt: dt, rate: s.turnRate)
        var dv = s.forward * (s.maxSpeed * throttle) - s.velocity
        let accel: Float = s.role == .dreadnought ? 14 : 90
        let maxDv = accel * dt
        let l = simd_length(dv)
        if l > maxDv { dv *= maxDv / l }
        s.velocity += dv
        s.engine += (throttle - s.engine) * damp(4, dt)
    }

    func npcFire(_ s: Ship, at targetPos: double3, targetVelocity: float3) {
        guard s.fireCooldown <= 0, !s.guns.isEmpty else { return }
        let muzzle = s.nextMuzzle()
        let rel = f3(targetPos - muzzle)
        let d = simd_length(rel)
        let speed: Float = 1500
        let spread: Float = s.faction == .pirate ? 0.03 : 0.015
        let jitter = float3(Float.random(in: -spread...spread), Float.random(in: -spread...spread), Float.random(in: -spread...spread))
        let dir = simd_normalize(simd_normalize(rel + (targetVelocity - s.velocity) * (d / speed)) + jitter)
        s.fireCooldown = s.fireInterval * Float.random(in: 0.8...1.3)
        let color = s.faction == .pirate ? float3(1.0, 0.35, 0.2) : float3(0.45, 1.0, 0.55)
        bolts.append(Bolt(position: muzzle, velocity: s.velocity + dir * speed, life: 1.6, damage: s.damage, faction: s.faction, color: color))
        let heard = Float(simd_length(muzzle - (renderer?.camera.position ?? player.position)))
        if heard < 3500 { audio.laser(enemy: true, volume: max(0.15, 1 - heard / 3500)) }
    }

    func updateNPCs(dt: Float, sys: StarSystem) {
        hostileNear = 0
        let playerActive = player.alive && docked == nil && dockingStation == nil && hud.overlay == .none
        for s in npcs where s.alive {
            s.fireCooldown = max(0, s.fireCooldown - dt)
            s.regenerate(dt: dt, rate: 5)
            s.timer -= dt
            if s.role == .turret {
                if let m = s.mount, m.alive {
                    thinkTurret(s, mount: m, dt: dt, playerActive: playerActive)
                } else {
                    // Its ship is gone: the turret goes up with it.
                    s.alive = false
                    particles.explosion(at: s.position, velocity: s.velocity, scale: 1.2)
                }
                continue
            }
            switch s.faction {
            case .pirate:
                if s.role == .dreadnought {
                    thinkBoss(s, dt: dt, playerActive: playerActive)
                } else {
                    thinkPirate(s, dt: dt, playerActive: playerActive)
                }
            case .police: thinkPolice(s, dt: dt)
            default: thinkTrader(s, dt: dt)
            }
            s.position += d3(s.velocity * dt)
            // Stay out of planets.
            for i in sys.def.bodies.indices {
                let v = s.position - sys.bodyPos[i]
                let d = simd_length(v)
                let floor = sys.ceiling(i)
                if d < floor && d > 1 { s.position = sys.bodyPos[i] + v / d * floor }
            }
        }
        let before = npcs.count
        npcs.removeAll { s in
            if !s.alive { return true }
            let far = simd_length(s.position - player.position)
            return s.missionID == nil ? far > 90_000 : far > 400_000
        }
        if npcs.count != before {
            for s in npcs where s.target != nil && s.target != -1 { s.target = nil }
        }
    }

    private func thinkPirate(_ s: Ship, dt: Float, playerActive: Bool) {
        if s.timer <= 0 {
            s.timer = 0.6
            s.target = nil
            var best = 7000.0
            if playerActive {
                let d = simd_length(player.position - s.position)
                if d < best { best = d; s.target = -1 }
            }
            for (j, o) in npcs.enumerated() where o.alive && o !== s && (o.faction == .police || o.faction == .civilian) {
                let d = simd_length(o.position - s.position)
                if d < best * 0.7 { best = d; s.target = j }
            }
        }
        guard let t = s.target, let tgt = targetState(t, playerActive: playerActive) else {
            wander(s, dt: dt, radius: 2500)
            return
        }
        if t == -1 { hostileNear += 1 }
        let rel = tgt.position - s.position
        let d = simd_length(rel)
        let dir = f3(rel / max(d, 1))
        considerPirateMissile(s, target: t, distance: d, direction: dir, dt: dt)
        if s.state == .evade {
            fly(s, toward: f3(s.goal - s.position), throttle: 1, dt: dt)
            if simd_length(s.goal - s.position) < 250 || d > 1700 { s.state = .attack }
            return
        }
        s.state = .attack
        let aim = simd_normalize(f3(rel) + (tgt.velocity - s.velocity) * Float(d / 1500))
        let throttle: Float = d > 1200 ? 1 : (d > 400 ? 0.7 : 0.45)
        fly(s, toward: aim, throttle: throttle, dt: dt)
        if simd_dot(s.forward, aim) > 0.97 && d < 1900 { npcFire(s, at: tgt.position, targetVelocity: tgt.velocity) }
        let fleeing = s.hull < s.maxHull * 0.35 && Float.random(in: 0...1) < dt * 0.5
        if d < 220 || fleeing {
            s.state = .evade
            let side = simd_normalize(simd_cross(dir, simd_normalize(float3(Float.random(in: -1...1), 1, Float.random(in: -1...1)))))
            s.goal = s.position + d3(side * 900 + dir * 500)
        }
    }

    private func thinkPolice(_ s: Ship, dt: Float) {
        if s.timer <= 0 {
            s.timer = 0.8
            s.target = nil
            var best = 8000.0
            for (j, o) in npcs.enumerated() where o.alive && o.faction == .pirate {
                let d = simd_length(o.position - s.position)
                if d < best { best = d; s.target = j }
            }
        }
        guard let t = s.target, t >= 0, let tgt = targetState(t, playerActive: false) else {
            wander(s, dt: dt, radius: 3000)
            return
        }
        let rel = tgt.position - s.position
        let d = simd_length(rel)
        let aim = simd_normalize(f3(rel) + (tgt.velocity - s.velocity) * Float(d / 1500))
        fly(s, toward: aim, throttle: d > 600 ? 1 : 0.55, dt: dt)
        if simd_dot(s.forward, aim) > 0.97 && d < 1900 { npcFire(s, at: tgt.position, targetVelocity: tgt.velocity) }
    }

    private func thinkTrader(_ s: Ship, dt: Float) {
        let to = s.goal - s.position
        let d = simd_length(to)
        if d < 350 {
            // Reached its bay or left the area: it simply disappears.
            s.alive = false
            return
        }
        let threatened = s.sinceHit < 6
        fly(s, toward: f3(to / d), throttle: threatened ? 1 : 0.8, dt: dt)
    }

    private func wander(_ s: Ship, dt: Float, radius: Double) {
        if simd_length(s.goal - s.position) < 300 || simd_length(s.goal - s.home) > radius * 1.5 {
            let r = float3(Float.random(in: -1...1), Float.random(in: -0.3...0.3), Float.random(in: -1...1))
            s.goal = s.home + d3(r) * radius
        }
        fly(s, toward: f3(s.goal - s.position), throttle: 0.45, dt: dt)
    }

    // MARK: Bolts

    func updateBolts(dt: Float, sys: StarSystem) {
        let playerTargetable = player.alive && docked == nil && dockingStation == nil
        var i = 0
        while i < bolts.count {
            var b = bolts[i]
            let from = b.position
            b.position += d3(b.velocity * dt)
            b.life -= dt
            var hit = false
            if playerTargetable && b.faction.hostile(to: .player) {
                if segmentDistance(player.position, from, b.position).distance < Double(player.radius) {
                    let shielded = player.shield > 0
                    particles.sparks(at: b.position, color: shielded ? float3(0.4, 0.7, 1.0) : float3(1.0, 0.6, 0.3), count: 10, speed: 70)
                    damagePlayer(b.damage, cause: "Abattu par des pirates")
                    shake = max(shake, 0.25)
                    hit = true
                }
            }
            if !hit {
                // The first hull along the bolt's path takes the hit (a turret before the dreadnought behind it).
                var struck: Ship?
                var first = Double.greatestFiniteMagnitude
                for s in npcs where s.alive && b.faction.hostile(to: s.faction) {
                    if let t = s.hitEntry(from: from, to: b.position), t < first {
                        first = t
                        struck = s
                    }
                }
                if let s = struck {
                    hitNPC(s, damage: b.damage, by: b.faction, at: from + (b.position - from) * first)
                    hit = true
                }
            }
            if !hit && b.faction == .player {
                // Pirate missiles can be shot down.
                for k in missiles.indices where missiles[k].targetsPlayer && missiles[k].life > 0 {
                    if segmentDistance(missiles[k].position, from, b.position).distance < 6 {
                        missiles[k].life = 0
                        particles.sparks(at: missiles[k].position, color: float3(1.0, 0.8, 0.5), count: 12, speed: 90)
                        callout("MISSILE ABATTU", tone: .cool)
                        hit = true
                        break
                    }
                }
            }
            if !hit && b.faction == .player {
                for (k, a) in field.asteroids.enumerated() {
                    let reach = Double(a.radius) * 0.9
                    if simd_length_squared(a.position - from) > (reach + 80) * (reach + 80) { continue }
                    if segmentDistance(a.position, from, b.position).distance < reach {
                        mineAsteroid(k, from: from, damage: b.damage)
                        hit = true
                        break
                    }
                }
            }
            if hit || b.life <= 0 {
                bolts.swapAt(i, bolts.count - 1)
                bolts.removeLast()
            } else {
                bolts[i] = b
                i += 1
            }
        }
    }

    func hitNPC(_ s: Ship, damage: Float, by faction: Faction, at p: double3) {
        if s.invulnerable {
            // The dreadnought's turret-fed shield shrugs everything off.
            s.hitFlash = 1
            s.sinceHit = 0
            particles.sparks(at: p, color: float3(0.45, 0.75, 1.0), count: 6, speed: 60)
            if faction == .player {
                audio.shieldDeflect()
                if !bossHintShown {
                    bossHintShown = true
                    showToast("Bouclier impénétrable", "Détruisez d'abord ses quatre tourelles : elles alimentent le bouclier.",
                              symbol: "shield.lefthalf.filled", tone: .warning)
                }
            }
            return
        }
        let shielded = s.shield > 0
        particles.sparks(at: p, color: shielded ? float3(0.4, 0.7, 1.0) : float3(1.0, 0.6, 0.3), count: 8, speed: 70)
        if faction == .player {
            audio.impact()
            hitMarker = 1
            if s.faction == .pirate { s.target = -1 }
        }
        if s.takeDamage(damage) { destroyNPC(s, byPlayer: faction == .player) }
    }

    func destroyNPC(_ s: Ship, byPlayer: Bool) {
        let heard = Float(simd_length(s.position - (renderer?.camera.position ?? player.position)))
        switch s.role {
        case .dreadnought:
            startWreck(s)
            save.leviathanDefeated = true
        case .turret:
            particles.explosion(at: s.position, velocity: s.velocity, scale: 1.6)
            particles.shockRing(at: s.position, size: 4, grow: 140, color: float3(1.0, 0.7, 0.4), intensity: 2)
            spawnDebris(at: s.position, velocity: s.velocity, count: 4, scale: 1.2)
            audio.explosion(big: false, volume: max(0.2, 1 - heard / 6000))
        default:
            let big = s.role == .trader || s.leader
            particles.explosion(at: s.position, velocity: s.velocity * 0.4, scale: big ? 2.4 : 1.4)
            spawnDebris(at: s.position, velocity: s.velocity * 0.4, count: big ? 8 : 5, scale: big ? 1.5 : 1)
            audio.explosion(big: big, volume: max(0.2, 1 - heard / 6000))
        }
        if heard < 900 { shake = max(shake, 0.5 * (1 - heard / 900)) }
        if byPlayer && s.faction.hostile(to: .player) { registerKill(s) }
        guard s.faction == .pirate else { return }
        if byPlayer && s.role != .turret { save.kills += 1 }
        eventKill(s, byPlayer: byPlayer)
        if s.role != .turret {
            let capital = s.role == .dreadnought
            for _ in 0..<(capital ? 6 : 1) {
                let good = Good.allCases[Int.random(in: 0..<Good.allCases.count)]
                let spread = capital ? float3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)) * 25 : float3.zero
                loot.append(Loot(position: s.position + d3(spread), velocity: s.velocity * 0.2 + spread * 0.3, good: good,
                                 amount: Int.random(in: 1...3), credits: Int.random(in: 120...420) * (capital ? 3 : 1),
                                 life: 90, spin: 1.2, canister: true))
            }
        }
        if s.leader, let id = s.missionID, let mi = save.missions.firstIndex(where: { $0.id == id }) {
            let m = save.missions[mi]
            removeMission(at: mi)
            save.credits += m.reward
            save.earned += m.reward
            audio.cash()
            showToast("Prime encaissée : \(formatCredits(m.reward))", "\(m.targetName) ne pillera plus personne.",
                      symbol: "scope", tone: .good)
            storeSave()
        }
    }

    func removeMission(at i: Int) {
        guard save.missions.indices.contains(i) else { return }
        save.missions.remove(at: i)
        if navKind == 4 {
            if navIndex == i {
                navKind = -1
                autopilot = false
            } else if navIndex > i {
                navIndex -= 1
            }
        }
    }

    // MARK: Mining

    private func mineAsteroid(_ k: Int, from: double3, damage: Float) {
        let a = field.asteroids[k]
        var n = from - a.position
        n = simd_length(n) > 1e-3 ? simd_normalize(n) : double3(0, 1, 0)
        let surface = a.position + n * Double(a.radius) * 0.9
        particles.sparks(at: surface, color: a.crystal ? float3(0.5, 0.9, 1.0) : float3(1.0, 0.75, 0.45), count: 6, speed: 50)
        guard let rock = field.hit(index: k, damage: damage) else {
            audio.mining()
            return
        }
        particles.dust(at: rock.position, color: float3(0.5, 0.45, 0.4), scale: rock.radius * 0.6)
        particles.sparks(at: rock.position, color: float3(1.0, 0.8, 0.5), count: 24, speed: 120)
        let heard = Float(simd_length(rock.position - player.position))
        audio.explosion(big: rock.radius > 150, volume: max(0.3, 0.8 - heard / 8000))
        let pieces = min(6, 1 + Int(rock.radius / 45))
        for _ in 0..<pieces {
            let dir = simd_normalize(float3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)) + float3(0.01, 0, 0))
            let crystal = rock.crystal && Bool.random()
            loot.append(Loot(position: rock.position + d3(dir * rock.radius * 0.4), velocity: dir * Float.random(in: 6...20),
                             good: crystal ? .crystals : .ore, amount: crystal ? 1 : Int.random(in: 1...2), credits: 0,
                             life: 120, spin: Float.random(in: 0.5...2), canister: false))
        }
    }

    // MARK: Floating cargo

    func updateLoot(dt: Float) {
        cargoFullTimer = max(0, cargoFullTimer - dt)
        let canCollect = player.alive && docked == nil && dockingStation == nil && hud.overlay == .none
        var i = 0
        while i < loot.count {
            var l = loot[i]
            l.life -= dt
            l.velocity *= 1 - min(1, 0.3 * dt)
            if canCollect {
                let rel = player.position - l.position
                let d = simd_length(rel)
                let room = save.cargoCount < stats.cargo || l.credits > 0
                if d < 320 && room { l.velocity += f3(rel / max(d, 1)) * 160 * dt }
                if d < 40 + Double(player.radius) && collect(l) {
                    loot.swapAt(i, loot.count - 1)
                    loot.removeLast()
                    continue
                }
            }
            l.position += d3(l.velocity * dt)
            if l.life <= 0 {
                loot.swapAt(i, loot.count - 1)
                loot.removeLast()
                continue
            }
            loot[i] = l
            i += 1
        }
    }

    private func collect(_ l: Loot) -> Bool {
        let space = stats.cargo - save.cargoCount
        if space <= 0 && l.credits == 0 {
            if cargoFullTimer <= 0 {
                cargoFullTimer = 10
                showToast("Soute pleine", "Vendez du fret en station ou agrandissez la soute.", symbol: "shippingbox.fill", tone: .warning)
            }
            return false
        }
        let take = min(l.amount, max(space, 0))
        save.cargo[l.good.rawValue] += take
        save.credits += l.credits
        save.earned += l.credits
        audio.pickup()
        if l.canister {
            var detail: [String] = []
            if take > 0 { detail.append("\(take) × \(l.good.name.lowercased())") }
            // Pirate wrecks sometimes carry a spare missile.
            if missileCount < missileCapacity && Int.random(in: 0..<100) < 35 {
                save.missileStock = missileCount + 1
                detail.append("+1 missile")
            }
            showToast("Conteneur récupéré : \(formatCredits(l.credits))", detail.isEmpty ? nil : detail.joined(separator: " · "),
                      symbol: "shippingbox.fill", tone: .good)
        }
        return true
    }

    // MARK: Encounters

    func updateSpawns(dt: Float, sys: StarSystem) {
        for (mi, m) in save.missions.enumerated() where m.kind == .bounty && m.system == sys.index && !m.spawned {
            guard let p = m.locationVector, simd_length(p - player.position) < 30_000 else { continue }
            save.missions[mi].spawned = true
            if m.targetName == Contracts.leviathanName {
                let facing = simd_normalize(f3(player.position - p) + float3(0.001, 0, 0))
                spawnLeviathan(at: p, facing: facing, missionID: m.id, sys: sys)
                showToast("Le Léviathan en approche", "Quatre tourelles alimentent son bouclier : abattez-les d'abord.",
                          symbol: "exclamationmark.shield.fill", tone: .warning)
            } else {
                spawnPirateGroup(at: p, wing: m.quantity, leaderName: m.targetName, missionID: m.id, sys: sys)
                showToast("Cible repérée : \(m.targetName)", "Abattez le chef pour toucher la prime.", symbol: "scope", tone: .warning)
            }
        }

        trafficTimer -= dt
        if trafficTimer <= 0 {
            trafficTimer = 6
            spawnTraffic(sys: sys)
        }

        guard sys.def.pirates > 0, cruiseState != 1 else { return }
        let nearStation = sys.stationPos.contains { simd_length($0 - player.position) < 40_000 }
        let inBelt = field.density(at: player.position) > 0.04
        if nearStation || !(inBelt || sys.index == Galaxy.lanterne) { return }
        ambushTimer -= dt * (cruiseState == 2 ? 1.5 : 1)
        guard ambushTimer <= 0 else { return }
        ambushTimer = Float.random(in: 80...150) / Float(min(sys.def.pirates, 2))
        if hostileNear > 0 { return }
        let count = min(4, 1 + Int.random(in: 0...sys.def.pirates))
        if cruiseState == 2 { exitCruise(reason: "Interdiction : votre croisière a été coupée") }
        let back = -player.forward
        let side = player.orientation.right * Float.random(in: -1200...1200)
        let up = player.orientation.up * Float.random(in: -400...400)
        spawnPirateGroup(at: player.position + d3(back * 2600 + side + up), wing: count, leaderName: nil, missionID: nil, sys: sys)
        let plural = count > 1 ? "s" : ""
        showToast("Pirates en approche", "\(count) signature\(plural) hostile\(plural) dans vos six heures.",
                  symbol: "exclamationmark.triangle.fill", tone: .warning)
    }

    func spawnPirateGroup(at p: double3, wing: Int, leaderName: String?, missionID: UUID?, sys: StarSystem) {
        let toPlayer = simd_normalize(f3(player.position - p) + float3(0.001, 0, 0))
        let tough = 1 + 0.22 * Float(max(sys.def.pirates - 1, 0))
        let total = wing + (leaderName == nil ? 0 : 1)
        for k in 0..<total {
            let isLeader = leaderName != nil && k == 0
            let offset = float3(Float.random(in: -1...1), Float.random(in: -0.4...0.4), Float.random(in: -1...1)) * 350
            let name = isLeader ? (leaderName ?? "Chef pirate") : "Écorcheur"
            let s = makeNPC(role: .pirate, faction: .pirate, name: name, at: p + d3(offset), facing: toPlayer)
            s.maxHull *= tough * (isLeader ? 1.9 : 1)
            s.hull = s.maxHull
            s.maxShield *= tough * (isLeader ? 1.6 : 1)
            s.shield = s.maxShield
            s.damage *= 1 + 0.12 * Float(max(sys.def.pirates - 1, 0))
            s.leader = isLeader
            s.missionID = missionID
            s.state = .attack
            // Leaders carry missiles; in the rougher systems some wingmen do too.
            s.missileRack = isLeader ? 3 : (sys.def.pirates >= 2 && Float.random(in: 0...1) < 0.35 ? 1 : 0)
            s.weaponTimer = Float.random(in: 5...9)
            s.timer = Float(k) * 0.1
            npcs.append(s)
        }
    }

    private func spawnTraffic(sys: StarSystem) {
        var nearest: (index: Int, distance: Double)?
        for (i, p) in sys.stationPos.enumerated() {
            let d = simd_length(p - player.position)
            if d < 30_000 && d < (nearest?.distance ?? .infinity) { nearest = (i, d) }
        }
        guard let near = nearest else { return }
        let st = sys.def.stations[near.index]
        if st.kind == .ancient { return }
        let c = sys.stationPos[near.index]
        let axis = sys.stationAxis[near.index]
        let policeWanted = st.kind == .pirate ? 0 : min(sys.def.police, 3)
        let police = npcs.filter { $0.faction == .police }.count
        if police < policeWanted {
            let dir = simd_normalize(float3(Float.random(in: -1...1), Float.random(in: -0.3...0.3), Float.random(in: -1...1)) + float3(0.01, 0, 0))
            let s = makeNPC(role: .police, faction: .police, name: "Patrouille", at: c + d3(dir) * 2600,
                            facing: simd_normalize(simd_cross(dir, float3(0, 1, 0)) + float3(0, 0.001, 0)))
            s.home = c
            npcs.append(s)
        }
        let traders = npcs.filter { $0.role == .trader }.count
        if traders < 2 && Bool.random() {
            let leaving = Bool.random()
            let dock = dockTarget(near.index, sys: sys)
            let spread = float3(Float.random(in: -0.6...0.6), Float.random(in: -0.6...0.6), Float.random(in: -0.6...0.6))
            let far = c + d3(simd_normalize(axis + spread)) * 25_000
            let start = leaving ? dock : far
            let goal = leaving ? far : dock
            let name = Self.traderNames[Int.random(in: 0..<Self.traderNames.count)]
            let s = makeNPC(role: .trader, faction: .civilian, name: name, at: start, facing: simd_normalize(f3(goal - start)))
            s.goal = goal
            npcs.append(s)
        }
    }
}
