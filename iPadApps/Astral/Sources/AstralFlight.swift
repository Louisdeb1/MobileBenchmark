import Foundation
import simd

/// Where the autopilot and the HUD point.
struct NavTarget {
    var position: double3
    var name: String
    var detail: String
    var symbol: String
    var arrive: Double
    var station: Int? = nil
    var gate: Int? = nil
}

/// Player flight: steering, cruise, autopilot, collisions, docking, gates and relics.
extension AstralGame {

    // MARK: Ship stats

    func applyStats(refill: Bool) {
        let model = currentHull
        stats = ShipStats(levels: save.levels, hull: model)
        player.maxHull = stats.maxHull
        player.maxShield = stats.maxShield
        player.damage = stats.laserDamage
        player.maxSpeed = stats.maxSpeed
        player.turnRate = stats.turnRate
        player.fireInterval = stats.fireInterval
        player.name = model.name
        player.engineMounts = model.engines
        player.gunMounts = model.guns
        player.hullRadius = model.radius
        player.flameSize = model.flameSize
        player.flameTint = currentLivery.flame
        player.gunSide = 0
        hud.shipName = model.name
        if let stock = save.missileStock, stock > missileCapacity { save.missileStock = missileCapacity }
        if refill {
            player.hull = player.maxHull
            player.shield = player.maxShield
        }
        player.hull = min(player.hull, player.maxHull)
        player.shield = min(player.shield, player.maxShield)
    }

    func isLocked(gate i: Int, sys: StarSystem) -> Bool {
        sys.def.gates.indices.contains(i) && sys.def.gates[i].target == Galaxy.heart && save.fragments.count < 5
    }

    // MARK: Navigation targets

    /// Approach point of a station's bay (above the spire for La Vigie).
    func dockTarget(_ i: Int, sys: StarSystem) -> double3 {
        if sys.def.stations[i].kind == .ancient { return sys.stationPos[i] + d3(sys.stationAxis[i]) * 1150 }
        return sys.dockPoint(i)
    }

    private func gateApproach(_ g: Int, sys: StarSystem) -> double3 {
        sys.gatePos[g] + d3(sys.gateAxis[g]) * 3000
    }

    func navTarget(sys: StarSystem) -> NavTarget? {
        switch navKind {
        case 0 where sys.def.bodies.indices.contains(navIndex):
            let b = sys.def.bodies[navIndex]
            let c = sys.bodyPos[navIndex]
            var dir = player.position - c
            if simd_length(dir) < 1 { dir = double3(1, 0, 0) }
            let stop = c + simd_normalize(dir) * (sys.ceiling(navIndex) + 6000)
            return NavTarget(position: stop, name: b.name, detail: b.kind.label, symbol: "globe.europe.africa.fill", arrive: 4000)
        case 1 where sys.def.stations.indices.contains(navIndex):
            let s = sys.def.stations[navIndex]
            return NavTarget(position: dockTarget(navIndex, sys: sys), name: s.name, detail: s.kind.label,
                             symbol: "building.2.fill", arrive: 500, station: navIndex)
        case 2 where sys.def.gates.indices.contains(navIndex):
            let g = sys.def.gates[navIndex]
            return NavTarget(position: gateApproach(navIndex, sys: sys), name: "Porte vers \(Galaxy.systems[g.target].name)",
                             detail: isLocked(gate: navIndex, sys: sys) ? "Porte scellée" : "Porte de saut",
                             symbol: "circle.circle", arrive: 600, gate: navIndex)
        case 3:
            guard let p = sys.relicPos, let r = sys.def.relic else { return nil }
            let known = save.rumors.contains(sys.index) || save.fragments.contains(sys.index)
            return NavTarget(position: p, name: known ? r.name : "Signal inconnu", detail: "Relique", symbol: "sparkle", arrive: 800)
        case 4:
            guard save.missions.indices.contains(navIndex) else { return nil }
            let m = save.missions[navIndex]
            if m.system != sys.index {
                guard let route = Galaxy.route(from: sys.index, to: m.system), let next = route.first,
                      let gi = sys.def.gates.firstIndex(where: { $0.target == next }) else { return nil }
                return NavTarget(position: gateApproach(gi, sys: sys), name: m.title,
                                 detail: "Par la porte de \(Galaxy.systems[next].name)", symbol: m.kind.symbol, arrive: 600, gate: gi)
            }
            if let st = m.station, sys.def.stations.indices.contains(st) {
                return NavTarget(position: dockTarget(st, sys: sys), name: m.title, detail: sys.def.stations[st].name,
                                 symbol: m.kind.symbol, arrive: 500, station: st)
            }
            if let p = m.locationVector {
                return NavTarget(position: p, name: m.title, detail: "Dernière position connue", symbol: m.kind.symbol, arrive: 2500)
            }
            return nil
        case 5, 6:
            return worldNavTarget(kind: navKind, index: navIndex)
        default:
            return nil
        }
    }

    func setNav(kind: Int, index: Int) {
        navKind = kind
        navIndex = index
        autopilot = false
        audio.click()
    }

    // MARK: Flight

    func updateFlight(dt: Float, frame f: InputState.Frame, r: SpaceRenderer, sys: StarSystem) {
        guard player.alive else { return }
        previousPosition = player.position
        gateCooldown = max(0, gateCooldown - dt)
        fireCooldown = max(0, fireCooldown - dt)
        missileCooldown = max(0, missileCooldown - dt)
        hurt = max(0, hurt - dt * 1.5)

        if input.consume("cruise") { toggleCruise(sys: sys) }
        if input.consume("autopilot") { toggleAutopilot(sys: sys) }

        var steer = f.move
        if settings.invertPitch { steer.y = -steer.y }
        var roll: Float = 0
        if input.isHeld("rollLeft") { roll -= 1 }
        if input.isHeld("rollRight") { roll += 1 }
        if input.isHeld("throttleUp") { throttleSet = min(1, throttleSet + dt * 0.7) }
        if input.isHeld("throttleDown") { throttleSet = max(0, throttleSet - dt * 0.7) }

        if autopilot && (simd_length(steer) > 0.35 || abs(roll) > 0) {
            autopilot = false
            showToast("Pilote automatique coupé", symbol: "hand.raised.fill")
        }
        let nav = navTarget(sys: sys)
        if autopilot {
            if let nav {
                steer = autopilotSteer(nav, sys: sys)
            } else {
                autopilot = false
            }
        }

        let boosting = input.isHeld("boost") && cruiseState == 0 && boostEnergy > 0.05
        if boosting {
            boostEnergy = max(0, boostEnergy - dt * 0.22)
        } else {
            boostEnergy = min(1, boostEnergy + dt * 0.12)
        }

        cruiseBlockReason = cruiseBlocker(sys: sys)
        switch cruiseState {
        case 1:
            cruiseCharge += dt / 2
            if let block = cruiseBlockReason {
                cruiseState = 0
                cruiseCharge = 0
                audio.deny()
                showToast("Croisière annulée", block, symbol: "exclamationmark.triangle.fill", tone: .warning)
            } else if cruiseCharge >= 1 {
                cruiseState = 2
                cruiseSpeed = max(player.speed, 600)
                shake = max(shake, 0.45)
            }
        case 2:
            updateCruise(dt: dt, nav: nav, sys: sys)
        default:
            break
        }

        let cruising = cruiseState == 2
        let throttle = autopilot ? autoThrottle : throttleSet
        FlightModel.fly(player, input: FlightInput(steer: steer, roll: roll, throttle: throttle, boost: boosting),
                        stats: stats, cruising: cruising, dt: dt)
        if cruising {
            player.velocity = player.forward * cruiseSpeed
            player.engine = 1.3
        }
        player.position += d3(player.velocity * dt)
        player.regenerate(dt: dt, rate: 6 + stats.maxShield * 0.04)

        collide(sys: sys, dt: dt)
        guard player.alive else { return }
        checkGates(sys: sys)
        if hud.overlay != .none { return }

        if input.isHeld("fire") && !cruising { fireLaser() }
        updateLock(dt: dt, active: !cruising)
        if input.consume("missile") {
            if cruising { audio.deny() } else { launchPlayerMissile() }
        }
        updateInteractions(dt: dt, sys: sys, nav: nav)

        let hullRatio = player.hull / max(player.maxHull, 1)
        if hullRatio < 0.25 && !lowHullWarned {
            lowHullWarned = true
            showToast("Coque critique", "Réparez-vous dans une station avant le prochain combat.",
                      symbol: "exclamationmark.octagon.fill", tone: .warning)
        } else if hullRatio > 0.5 {
            lowHullWarned = false
        }
    }

    // MARK: Cruise

    /// Why the cruise drive cannot engage here, if anything prevents it.
    func cruiseBlocker(sys: StarSystem) -> String? {
        for s in npcs where s.alive && s.faction.hostile(to: .player) {
            if simd_length(s.position - player.position) < 5000 { return "Signatures hostiles à moins de 5 km." }
        }
        if cruiseState != 2 {
            for p in sys.stationPos where simd_length(p - player.position) < 4000 {
                return "Trop près d'une station."
            }
        }
        let near = sys.nearestSurface(to: player.position)
        if near.distance < 6000 {
            let name = near.index >= 0 ? sys.def.bodies[near.index].name : (sys.def.star?.name ?? "l'Œil")
            return "Gravité de \(name) trop forte."
        }
        return nil
    }

    func toggleCruise(sys: StarSystem) {
        if cruiseState != 0 {
            exitCruise(reason: nil)
            return
        }
        if let block = cruiseBlocker(sys: sys) {
            audio.deny()
            showToast("Croisière impossible", block, symbol: "exclamationmark.triangle.fill", tone: .warning)
            return
        }
        cruiseState = 1
        cruiseCharge = 0
        audio.cruiseCharge()
    }

    func exitCruise(reason: String?) {
        guard cruiseState != 0 else { return }
        let wasCruising = cruiseState == 2
        cruiseState = 0
        cruiseCharge = 0
        if wasCruising {
            player.velocity = player.forward * min(cruiseSpeed, stats.maxSpeed)
            shake = max(shake, 0.5)
            audio.cruiseExit()
        }
        cruiseSpeed = 0
        if let reason { showToast(reason, symbol: "forward.end.fill") }
    }

    private func updateCruise(dt: Float, nav: NavTarget?, sys: StarSystem) {
        let surface = sys.nearestSurface(to: player.position)
        if surface.distance < 4500 {
            exitCruise(reason: "Gravité trop forte : croisière coupée")
            return
        }
        for s in npcs where s.alive && s.faction.hostile(to: .player) && simd_length(s.position - player.position) < 3000 {
            exitCruise(reason: "Interdiction : un vaisseau hostile a coupé votre croisière")
            return
        }
        var limit = max(1500, surface.distance * 0.55)
        if let nav {
            let to = nav.position - player.position
            let d = simd_length(to)
            let facing = simd_dot(f3(to / max(d, 1)), player.forward)
            if facing > 0.85 {
                limit = min(limit, max(1200, d * 0.6))
                if d < max(7000, nav.arrive * 4) {
                    exitCruise(reason: "Arrivée : \(nav.name)")
                    return
                }
            }
        }
        let top = Double(stats.cruiseMax) * Double(autopilot ? 1 : max(throttleSet, 0.08))
        let target = Float(min(top, limit))
        if target > cruiseSpeed {
            cruiseSpeed = min(target, cruiseSpeed * (1 + 1.1 * dt) + 300 * dt)
        } else {
            cruiseSpeed += (target - cruiseSpeed) * damp(2.5, dt)
        }
    }

    // MARK: Autopilot

    func toggleAutopilot(sys: StarSystem) {
        if autopilot {
            autopilot = false
            showToast("Pilote automatique coupé", symbol: "hand.raised.fill")
            return
        }
        if world.run != nil {
            audio.deny()
            showToast("Pilotage manuel", "Le pilote automatique est interdit pendant une course.", symbol: "flag.checkered", tone: .warning)
            return
        }
        guard let nav = navTarget(sys: sys) else {
            audio.deny()
            showToast("Aucune destination", "Choisissez une cible sur la carte.", symbol: "map.fill", tone: .warning)
            return
        }
        autopilot = true
        audio.confirm()
        showToast("Pilote automatique engagé", nav.name, symbol: "location.north.line.fill")
    }

    /// Steering input that flies towards the target and around planets, managing throttle and cruise.
    private func autopilotSteer(_ nav: NavTarget, sys: StarSystem) -> float2 {
        var aim = nav.position
        if let g = nav.gate, !isLocked(gate: g, sys: sys) {
            // Once lined up in front of the ring, fly through it.
            let gp = sys.gatePos[g]
            let axis = d3(sys.gateAxis[g])
            let along = simd_dot(player.position - gp, axis)
            let lateral = simd_length((player.position - gp) - axis * along)
            if along > -50 && along < 4200 && lateral < 1000 && cruiseState == 0 { aim = gp - axis * 1200 }
        }
        let toAim = aim - player.position
        let dist = simd_length(toAim)
        var dir = f3(toAim / max(dist, 1))
        var obstacles: [(double3, Double)] = sys.def.bodies.indices.map { (sys.bodyPos[$0], sys.ceiling($0) + 4000) }
        obstacles.append((.zero, sys.centralRadius * 2 + 20_000))
        for (c, safe) in obstacles {
            let hit = segmentDistance(c, player.position, aim)
            if hit.distance < safe && hit.t > 0.001 && hit.t < 0.999 {
                let closest = player.position + (aim - player.position) * hit.t
                var away = closest - c
                if simd_length(away) < 1 { away = double3(0, 1, 0) }
                let detour = c + simd_normalize(away) * safe * 1.35
                dir = simd_normalize(f3(detour - player.position))
                break
            }
        }
        let local = player.orientation.inverse.act(dir)
        var s = float2(local.x, local.y) * 3
        if local.z > 0 { s = float2(local.x >= 0 ? 1 : -1, local.y * 2) }
        s.x = clampf(s.x, -1, 1)
        s.y = clampf(s.y, -1, 1)

        let aligned = simd_dot(player.forward, dir) > 0.97
        if cruiseState == 0 && dist > 25_000 && aligned && cruiseBlockReason == nil {
            cruiseState = 1
            cruiseCharge = 0
            audio.cruiseCharge()
        }
        var throttle: Float = dist > nav.arrive * 3 ? 1 : max(0.15, Float(dist / (nav.arrive * 3)))
        if nav.station != nil && dist < 2500 { throttle = min(throttle, 0.35) }
        if nav.gate != nil && aim != nav.position { throttle = 0.8 }
        if !aligned { throttle = min(throttle, 0.5) }
        autoThrottle = throttle
        return s
    }

    // MARK: Collisions and hazards

    private func collide(sys: StarSystem, dt: Float) {
        for i in sys.def.bodies.indices {
            let b = sys.def.bodies[i]
            let floor = b.radius * (1 + Double(b.atmosphere == nil ? 0 : b.atmoThickness) * 0.35) + 300
            sphereCollide(center: sys.bodyPos[i], minDistance: floor)
        }
        let d = simd_length(player.position)
        if let s = sys.def.star {
            if d < s.radius * 1.7 {
                heatWarned -= dt
                damagePlayer(dt * Float(40 * (1.7 - d / s.radius)), cause: "Brûlé par \(s.name)")
                shake = max(shake, 0.3)
                if heatWarned <= 0 {
                    heatWarned = 6
                    showToast("Rayonnement critique", "Éloignez-vous de l'étoile.", symbol: "sun.max.trianglebadge.exclamationmark.fill", tone: .warning)
                }
            }
            sphereCollide(center: .zero, minDistance: s.radius * 1.05)
        }
        if let h = sys.def.hole, d > 1 {
            let inward = f3(-player.position / d)
            if d < h.rs * 8 {
                let pull = h.rs * 8 / d
                player.velocity += inward * Float(30 * pull * pull) * dt
                shake = max(shake, Float(0.6 * (1 - d / (h.rs * 8))))
                if cruiseState == 2 { exitCruise(reason: "Les marées de l'Œil ont coupé la croisière") }
            }
            if d < h.rs * 3 { damagePlayer(dt * 30, cause: "Déchiré par les marées de l'Œil") }
            if d < h.rs * 1.2 && player.alive {
                player.hull = 0
                player.alive = false
                playerDied(cause: "Happé par l'Œil")
                return
            }
        }
        for i in sys.def.stations.indices {
            let c = sys.stationPos[i]
            if simd_length_squared(player.position - c) > 2500 * 2500 { continue }
            let axis = d3(sys.stationAxis[i])
            if sys.def.stations[i].kind == .ancient {
                capsuleCollide(center: c, axis: axis, from: -600, to: 900, radius: 150)
                torusCollide(center: c, axis: axis, ring: 700, tube: 45)
            } else {
                let h = Double(StationGeometry.hubHalfLength)
                capsuleCollide(center: c, axis: axis, from: -h, to: h, radius: Double(StationGeometry.hubRadius))
                torusCollide(center: c, axis: axis, ring: Double(StationGeometry.ringRadius), tube: Double(StationGeometry.ringTube))
            }
        }
        for i in sys.def.gates.indices where simd_length_squared(player.position - sys.gatePos[i]) < 1500 * 1500 {
            torusCollide(center: sys.gatePos[i], axis: d3(sys.gateAxis[i]), ring: Double(GateGeometry.radius), tube: Double(GateGeometry.tube))
        }
        for s in npcs where s.alive && !s.role.hullBoxes.isEmpty {
            if simd_length_squared(player.position - s.position) > 260 * 260 { continue }
            if let contact = s.hullContact(player.position, radius: player.radius) {
                impact(normal: d3(contact.normal), depth: Double(contact.depth))
            }
        }
        for a in field.asteroids {
            let v = player.position - a.position
            let dist = simd_length(v)
            let minD = Double(a.radius) * 0.92 + Double(player.radius)
            if dist < minD { impact(normal: dist > 1e-3 ? v / dist : double3(0, 1, 0), depth: minD - dist) }
        }
    }

    private func sphereCollide(center c: double3, minDistance: Double) {
        let v = player.position - c
        let d = simd_length(v)
        if d < minDistance { impact(normal: d > 1e-3 ? v / d : double3(0, 1, 0), depth: minDistance - d) }
    }

    private func capsuleCollide(center c: double3, axis: double3, from lo: Double, to hi: Double, radius: Double) {
        let h = min(max(simd_dot(player.position - c, axis), lo), hi)
        let v = player.position - (c + axis * h)
        let d = simd_length(v)
        let minD = radius + Double(player.radius)
        if d < minD { impact(normal: d > 1e-3 ? v / d : axis, depth: minD - d) }
    }

    private func torusCollide(center c: double3, axis: double3, ring: Double, tube: Double) {
        let rel = player.position - c
        let h = simd_dot(rel, axis)
        if abs(h) > tube + 40 { return }
        let radial = rel - axis * h
        let rl = simd_length(radial)
        if rl < 1e-3 { return }
        let v = player.position - (c + radial / rl * ring)
        let d = simd_length(v)
        let minD = tube + Double(player.radius)
        if d < minD { impact(normal: d > 1e-3 ? v / d : axis, depth: minD - d) }
    }

    private func impact(normal n: double3, depth: Double) {
        player.position += n * depth
        let nf = f3(n)
        let vn = simd_dot(player.velocity, nf)
        guard vn < 0 else { return }
        player.velocity -= nf * vn * 1.5
        let hit = -vn
        if cruiseState == 2 { exitCruise(reason: nil) }
        if hit > 35 {
            damagePlayer(hit * 0.18, cause: "Écrasé contre un obstacle")
            shake = max(shake, min(1.2, hit / 120))
            audio.impact()
            particles.sparks(at: player.position - n * Double(player.radius), color: float3(1, 0.7, 0.4), count: 14, speed: 60)
        }
    }

    // MARK: Damage and death

    func damagePlayer(_ amount: Float, cause: String) {
        guard player.alive, amount > 0, !ShotMode.isActive else { return }
        let shielded = player.shield > 0
        let dead = player.takeDamage(amount)
        if shielded && player.shield > 0 {
            if amount > 1 { audio.shieldHit() }
        } else {
            if amount > 1 { audio.hullHit() }
            hurt = min(1, hurt + amount / 35)
        }
        if dead { playerDied(cause: cause) }
    }

    func playerDied(cause: String) {
        player.alive = false
        deathPoint = player.position
        particles.explosion(at: player.position, velocity: player.velocity * 0.3, scale: 2.2)
        audio.explosion(big: true)
        shake = 1.5
        cruiseState = 0
        cruiseSpeed = 0
        autopilot = false
        scanProgress = 0
        save.deaths += 1
        let lost = save.cargoCount
        let fee = save.credits / 10
        let s = save.lastStation.first ?? 0
        let st = save.lastStation.count > 1 ? save.lastStation[1] : 0
        let home = Galaxy.systems.indices.contains(s) && Galaxy.systems[s].stations.indices.contains(st)
            ? Galaxy.systems[s].stations[st].name : "la station la plus proche"
        var text = "\(cause). Un remorqueur vous ramène à \(home)."
        if lost > 0 { text += " Le fret (\(lost) unités) est perdu." }
        text += " Frais de remorquage : \(formatCredits(fee))."
        hud.deathText = text.frenchSpacing
        deadTimer = 0
        titleAngle = 0
        hud.toast = nil
        toastQueue.removeAll()
        hud.overlay = .dead
    }

    // MARK: Gates

    private func checkGates(sys: StarSystem) {
        guard gateCooldown <= 0 else { return }
        for i in sys.def.gates.indices {
            let axis = d3(sys.gateAxis[i])
            let c = sys.gatePos[i]
            let before = simd_dot(previousPosition - c, axis)
            let after = simd_dot(player.position - c, axis)
            guard (before > 0) != (after > 0) else { continue }
            let t = before / (before - after)
            let crossing = previousPosition + (player.position - previousPosition) * t
            if simd_length(crossing - c) > Double(GateGeometry.radius) * 0.92 { continue }
            if isLocked(gate: i, sys: sys) {
                player.position = previousPosition
                player.velocity = -player.velocity * 0.4
                exitCruise(reason: nil)
                autopilot = false
                shake = 0.8
                gateCooldown = 2
                audio.deny()
                showToast("La porte refuse le passage",
                          "Elle ne s'ouvre qu'aux cinq fragments réunis (\(save.fragments.count)/5).",
                          symbol: "lock.fill", tone: .warning)
                return
            }
            beginJump(gate: i, sys: sys)
            return
        }
    }

    func beginJump(gate i: Int, sys: StarSystem) {
        guard let r = renderer else { return }
        let target = sys.def.gates[i].target
        jumpTarget = target
        jumpFrom = sys.index
        jumpTimer = 0
        jumpBaked = nil
        jumpInstalledAt = nil
        cruiseState = 0
        cruiseCharge = 0
        cruiseSpeed = 0
        autopilot = false
        scanProgress = 0
        currentPrompt = nil
        hud.prompt = nil
        hud.toast = nil
        toastQueue.removeAll()
        hud.jumpTarget = Galaxy.systems[target].name
        hud.overlay = .jump
        audio.jump()
        DispatchQueue.global(qos: .userInitiated).async {
            let baked = Self.bake(system: target, renderer: r)
            DispatchQueue.main.async { self.jumpBaked = baked }
        }
    }

    func updateJump(dt: Float, r: SpaceRenderer) {
        jumpTimer += dt
        let tint = float3(0.55, 0.8, 1.0)
        if let t0 = jumpInstalledAt {
            // Out of the tunnel: the exit flash fades and the streaks thin out.
            let k = min((jumpTimer - t0) / 1.8, 1)
            let fadeOut = (1 - k) * (1 - k)
            jumpWarp = fadeOut
            r.flash = tint * (2.5 * fadeOut * (1 - k))
            player.velocity = player.forward * (2000 * (1 - k) + 250 * k)
            player.position += d3(player.velocity * dt)
            player.engine = 1.2 - k * 0.6
            if k >= 1 {
                r.flash = .zero
                jumpWarp = 0
                jumpInstalledAt = nil
                hud.overlay = .none
                if let t = jumpTarget {
                    let def = Galaxy.systems[t]
                    showToast(def.name, def.blurb, symbol: "sparkles", tone: .lore)
                    if t == Galaxy.heart && !save.ended {
                        showToast("Le signal de La Vigie", "Une balise ancienne émet depuis l'orbite de Veille. Elle vous attend.",
                                  symbol: "dot.radiowaves.left.and.right", tone: .lore)
                        if let vi = system?.def.stations.firstIndex(where: { $0.kind == .ancient }) {
                            navKind = 1
                            navIndex = vi
                        }
                    }
                }
                jumpTarget = nil
                storeSave()
            }
        } else {
            // Into the tunnel: streaks gather, the view widens and shakes.
            let k = min(jumpTimer / 1.6, 1)
            jumpWarp = 0.12 + 0.88 * k * k
            player.velocity = player.forward * (300 + 25_000 * k * k)
            player.position += d3(player.velocity * dt)
            player.engine = 1.5
            r.flash = tint * (k * k * k * 0.05)
            shake = max(shake, 0.1 + 0.25 * k)
            if jumpTimer > 1.6, let baked = jumpBaked { arriveFromJump(baked) }
        }
    }

    private func arriveFromJump(_ baked: BakedSystem) {
        install(baked)
        jumpBaked = nil
        guard let sys = system else { return }
        let back = sys.def.gates.firstIndex { $0.target == jumpFrom } ?? 0
        let axis = sys.gateAxis[back]
        player.position = sys.gatePos[back] + d3(axis) * 600
        player.orientation = simd_quatf.looking(axis)
        player.velocity = axis * 2000
        camOrientation = player.orientation
        previousPosition = player.position
        gateCooldown = 3
        jumpInstalledAt = jumpTimer
        throttleSet = 0.3
        if navKind != 4 { navKind = -1 }
        save.system = sys.index
        // Burst out of hyperspace: a white flash, a ring of light and a thump.
        renderer?.flash = float3(0.55, 0.8, 1.0) * 2.5
        jumpWarp = 1
        particles.shockRing(at: player.position + d3(axis * 450), size: 30, grow: 900, color: float3(0.55, 0.8, 1.0),
                            intensity: 2.5, life: 1.0)
        shake = 1.0
        audio.jumpExit()
    }

    // MARK: Interactions

    private func updateInteractions(dt: Float, sys: StarSystem, nav: NavTarget?) {
        var prompt: PromptInfo?
        var dockable: Int?
        for i in sys.def.stations.indices {
            let range = StationGeometry.dockRange * (sys.def.stations[i].kind == .ancient ? 1.8 : 1)
            if simd_length(player.position - dockTarget(i, sys: sys)) < range {
                dockable = i
                break
            }
        }
        if let i = dockable {
            let st = sys.def.stations[i]
            if cruiseState == 2 {
                prompt = PromptInfo(title: st.name, action: "Quittez la croisière pour vous amarrer", symbol: "forward.end.fill")
            } else if player.speed > 180 {
                prompt = PromptInfo(title: st.name, action: "Ralentissez pour vous amarrer", symbol: "tortoise.fill")
            } else {
                prompt = PromptInfo(title: st.name, action: st.kind == .ancient ? "Approcher La Vigie" : "S'amarrer",
                                    symbol: "arrow.down.to.line")
                if input.consume("interact") || (autopilot && nav?.station == i) {
                    beginDocking(i, sys: sys)
                    prompt = nil
                }
            }
        } else if let p = sys.relicPos, let relic = sys.def.relic, !save.fragments.contains(sys.index),
                  simd_length(player.position - p) < 1100, cruiseState != 2 {
            let before = Int(scanProgress * 12)
            if input.isHeld("interact") {
                scanProgress = min(1, scanProgress + dt / 4)
            } else {
                scanProgress = max(0, scanProgress - dt * 0.5)
            }
            if Int(scanProgress * 12) > before { audio.scanTick() }
            prompt = PromptInfo(title: relic.name, action: "Maintenez pour scanner", symbol: "dot.radiowaves.left.and.right",
                                progress: Double(scanProgress))
            if scanProgress >= 1 { collectFragment(sys: sys) }
        } else if let p = worldPrompt(dt: dt) {
            scanProgress = 0
            prompt = p
        } else {
            scanProgress = 0
            for (i, g) in sys.def.gates.enumerated() where simd_length(player.position - sys.gatePos[i]) < 4000 {
                let name = Galaxy.systems[g.target].name
                if isLocked(gate: i, sys: sys) {
                    prompt = PromptInfo(title: "Porte vers \(name)", action: "Scellée · \(save.fragments.count)/5 fragments", symbol: "lock.fill")
                } else {
                    prompt = PromptInfo(title: "Porte vers \(name)", action: "Traversez l'anneau pour sauter", symbol: "circle.circle")
                }
                break
            }
        }
        currentPrompt = prompt

        if autopilot, let nav, nav.station == nil, nav.gate == nil, cruiseState == 0,
           simd_length(nav.position - player.position) < nav.arrive {
            autopilot = false
            throttleSet = 0
            showToast("Arrivée", nav.name, symbol: "checkmark.circle.fill", tone: .good)
        }
    }

    private func collectFragment(sys: StarSystem) {
        guard let relic = sys.def.relic else { return }
        save.fragments.append(sys.index)
        if !save.rumors.contains(sys.index) { save.rumors.append(sys.index) }
        scanProgress = 0
        audio.relic()
        flashScreen(float3(0.3, 1.0, 0.9), 1.2)
        showToast(relic.name, relic.lore, symbol: "sparkle", tone: .lore)
        let n = save.fragments.count
        if n >= 5 {
            showToast("La porte du Cœur s'est ouverte", "Les cinq fragments résonnent ensemble. Lanterne garde le passage.",
                      symbol: "lock.open.fill", tone: .good)
        } else {
            showToast("Fragment \(n) sur 5", "Les autres attendent dans les systèmes voisins.", symbol: "sparkle", tone: .good)
        }
        if navKind == 3 {
            navKind = -1
            autopilot = false
        }
        storeSave()
    }

    /// Short coloured flash (relic scans, big hits), faded out by the frame loop.
    func flashScreen(_ color: float3, _ strength: Float) {
        guard let r = renderer else { return }
        r.flash = color * strength
    }

    // MARK: Docking

    private func beginDocking(_ i: Int, sys: StarSystem) {
        dockingStation = i
        dockTimer = 0
        dockFrom = player.position
        dockFromRotation = player.orientation
        autopilot = false
        cruiseState = 0
        throttleSet = 0
        audio.dock()
    }

    func updateDocking(dt: Float, r: SpaceRenderer, sys: StarSystem) {
        guard let i = dockingStation, sys.stationPos.indices.contains(i) else {
            dockingStation = nil
            return
        }
        dockTimer += dt
        let k = min(dockTimer / 3.2, 1)
        let e = Double(k * k * (3 - 2 * k))
        let axis = sys.stationAxis[i]
        let ancient = sys.def.stations[i].kind == .ancient
        let approach = dockTarget(i, sys: sys)
        let bay = sys.stationPos[i] + d3(axis) * (ancient ? 950 : Double(StationGeometry.hubHalfLength) + 15)
        let p = e < 0.5 ? dockFrom + (approach - dockFrom) * (e * 2) : approach + (bay - approach) * ((e - 0.5) * 2)
        let old = player.position
        player.position = p
        player.velocity = f3(p - old) / max(dt, 1e-3)
        player.orientation = simd_slerp(dockFromRotation, simd_quatf.looking(-axis), min(1, Float(e) * 1.6))
        player.engine = 0.3
        updateChaseCamera(dt: dt, look: .zero, zoom: 0, r: r)
        if k >= 1 {
            dockingStation = nil
            dock(at: i)
        }
    }
}
