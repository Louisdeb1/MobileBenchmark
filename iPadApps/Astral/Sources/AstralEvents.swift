import Foundation
import simd

enum WorldEventKind {
    case battle, distress
}

/// Something happening nearby: a patrol fighting raiders, or a freighter calling for help.
final class WorldEvent {
    let kind: WorldEventKind
    var timer: Float
    var allies: [Ship]
    var raiders: [Ship]
    var trader: Ship?
    var helped = false
    let reward: Int
    let center: double3

    init(kind: WorldEventKind, timer: Float, allies: [Ship], raiders: [Ship], trader: Ship?, reward: Int, center: double3) {
        self.kind = kind
        self.timer = timer
        self.allies = allies
        self.raiders = raiders
        self.trader = trader
        self.reward = reward
        self.center = center
    }
}

extension AstralGame {
    static let corsairNames = ["Mâchoire", "Brûlecoque", "Orfraie", "Sans-Phare", "Dents-de-Givre", "Crochet-Noir", "Ventre-Rouge"]
    static let freighterNames = ["Cormoran", "Héron gris", "Vieux Sillon", "Pélican", "Goéland", "Martin-Pêcheur", "Grand Duc"]

    /// Still flying and still part of the simulation.
    func inPlay(_ s: Ship) -> Bool { s.alive && npcs.contains { $0 === s } }

    func eventCentroid(_ e: WorldEvent) -> double3? {
        var sum = double3.zero
        var n = 0.0
        for s in e.allies + e.raiders where inPlay(s) {
            sum += s.position
            n += 1
        }
        return n > 0 ? sum / n : nil
    }

    /// A random point around the player, ahead of the nose.
    private func eventSpot(ahead: ClosedRange<Float>, side: Float, height: Float) -> double3 {
        let f = player.forward * Float.random(in: ahead)
        let r = player.orientation.right * Float.random(in: -side...side)
        let u = player.orientation.up * Float.random(in: -height...height)
        return player.position + d3(f + r + u)
    }

    private func jitterOffset(_ size: Float) -> double3 {
        d3(float3(Float.random(in: -1...1), Float.random(in: -0.4...0.4), Float.random(in: -1...1)) * size)
    }

    // MARK: Scheduling

    func updateEvents(dt: Float, sys: StarSystem) {
        if let e = world.event {
            updateEvent(e, dt: dt)
            return
        }
        world.eventTimer -= dt
        guard world.eventTimer <= 0 else { return }
        let bossNear = npcs.contains { $0.role == .dreadnought && $0.alive }
        let nearStation = sys.stationPos.contains { simd_length($0 - player.position) < 8000 }
        if cruiseState != 0 || hostileNear > 0 || bossNear || nearStation || world.run != nil || sys.def.pirates == 0 {
            world.eventTimer = 10
            return
        }
        world.eventTimer = Float.random(in: 110...190)
        if sys.def.police > 0 && Float.random(in: 0...1) < 0.45 {
            startBattle(sys: sys)
        } else {
            startDistress(sys: sys)
        }
    }

    private func toughen(_ s: Ship, sys: StarSystem, leader: Bool) {
        let tough = 1 + 0.22 * Float(max(sys.def.pirates - 1, 0))
        s.maxHull *= tough * (leader ? 1.9 : 1)
        s.hull = s.maxHull
        s.maxShield *= tough * (leader ? 1.6 : 1)
        s.shield = s.maxShield
        s.damage *= 1 + 0.12 * Float(max(sys.def.pirates - 1, 0))
        s.leader = leader
        s.state = .attack
        s.weaponTimer = Float.random(in: 6...10)
    }

    private func startBattle(sys: StarSystem) {
        let center = eventSpot(ahead: 5200...7400, side: 2200, height: 500)
        let axis = player.orientation.right
        var allies: [Ship] = []
        var raiders: [Ship] = []
        let policeCount = Int.random(in: 4...5)
        for k in 0..<policeCount {
            let s = makeNPC(role: .police, faction: .police, name: k == 0 ? "Commandant de patrouille" : "Patrouille",
                            at: center - d3(axis * 750) + jitterOffset(300), facing: axis)
            s.home = center
            s.timer = Float(k) * 0.15
            npcs.append(s)
            allies.append(s)
        }
        let captain = Self.corsairNames[Int.random(in: 0..<Self.corsairNames.count)]
        let pirateCount = Int.random(in: 5...6)
        for k in 0..<pirateCount {
            let s = makeNPC(role: .pirate, faction: .pirate, name: k == 0 ? captain : "Écorcheur",
                            at: center + d3(axis * 750) + jitterOffset(300), facing: -axis)
            toughen(s, sys: sys, leader: k == 0)
            s.bounty = k == 0 ? 900 : 350
            s.missileRack = k == 0 ? 3 : 0
            s.timer = Float(k) * 0.12
            npcs.append(s)
            raiders.append(s)
        }
        world.event = WorldEvent(kind: .battle, timer: 240, allies: allies, raiders: raiders, trader: nil, reward: 600, center: center)
        audio.missileWarning()
        showToast("Bataille droit devant",
                  "La patrouille \(frenchOf(sys.def.name)) affronte la bande \(frenchOf(captain)). Prime de guerre : \(formatCredits(350)) par pirate abattu, \(formatCredits(900)) pour le chef.",
                  symbol: "burst.fill", tone: .warning)
    }

    private func startDistress(sys: StarSystem) {
        let at = eventSpot(ahead: 3200...4600, side: 1800, height: 400)
        let right = player.orientation.right * (Bool.random() ? 1 : -1)
        let heading = simd_normalize(right + player.forward * 0.3 + player.orientation.up * Float.random(in: -0.2...0.2))
        let name = Self.freighterNames[Int.random(in: 0..<Self.freighterNames.count)]
        let trader = makeNPC(role: .trader, faction: .civilian, name: name, at: at, facing: heading)
        trader.maxHull = 520
        trader.hull = 520
        trader.maxShield = 140
        trader.shield = 140
        trader.goal = at + d3(heading * 30_000)
        npcs.append(trader)
        let captain = Self.corsairNames[Int.random(in: 0..<Self.corsairNames.count)]
        let count = Int.random(in: 2...3) + (sys.def.pirates >= 3 ? 1 : 0)
        let behind = at - d3(heading * 1500)
        var raiders: [Ship] = []
        for k in 0..<count {
            let s = makeNPC(role: .pirate, faction: .pirate, name: k == 0 ? captain : "Écorcheur", at: behind + jitterOffset(250), facing: heading)
            toughen(s, sys: sys, leader: k == 0)
            s.missileRack = k == 0 ? 2 : 0
            s.timer = Float(k) * 0.1
            npcs.append(s)
            raiders.append(s)
        }
        let reward = Int.random(in: 15...25) * 100
        world.event = WorldEvent(kind: .distress, timer: 150, allies: [], raiders: raiders, trader: trader, reward: reward, center: at)
        audio.missileWarning()
        showToast("Appel de détresse",
                  "« Ici le \(name), des pirates nous canardent ! » Le cargo est à \(formatDistance(simd_length(at - player.position))), droit devant.",
                  symbol: "sos", tone: .warning)
    }

    // MARK: Resolution

    private func updateEvent(_ e: WorldEvent, dt: Float) {
        e.timer -= dt
        let raidersLeft = e.raiders.contains { inPlay($0) }
        let far = simd_length((eventCentroid(e) ?? e.center) - player.position) > 35_000
        switch e.kind {
        case .battle:
            let alliesLeft = e.allies.contains { inPlay($0) }
            if !raidersLeft {
                if e.helped {
                    payEventReward(e.reward)
                    callout("VICTOIRE", "Prime de bataille : +\(formatCredits(e.reward))", tone: .gold, duration: 2.6)
                    showToast("La patrouille vous salue", "Les pirates sont en déroute. Votre nom circulera dans les bars de la station.",
                              symbol: "checkmark.shield.fill", tone: .good)
                } else {
                    showToast("Bataille terminée", "La patrouille a repoussé les pirates sans vous.", symbol: "shield.fill")
                }
                world.event = nil
            } else if !alliesLeft {
                showToast("La patrouille est tombée", "Les pirates survivants cherchent une nouvelle cible…",
                          symbol: "exclamationmark.triangle.fill", tone: .warning)
                world.event = nil
            } else if e.timer <= 0 || far {
                world.event = nil
            }
        case .distress:
            guard let t = e.trader else {
                world.event = nil
                return
            }
            if t.hull <= 0 {
                showToast("Le \(t.name) a explosé", "Trop tard. Ses canots de sauvetage dérivent vers la station la plus proche.",
                          symbol: "flame.fill", tone: .warning)
                world.event = nil
            } else if !inPlay(t) {
                showToast("Le \(t.name) a pris le large", "Il a semé ses poursuivants sans vous.", symbol: "shippingbox.fill")
                world.event = nil
            } else if !raidersLeft {
                if e.helped {
                    payEventReward(e.reward)
                    callout("CARGO SAUVÉ", "+\(formatCredits(e.reward))", tone: .gold, duration: 2.6)
                    showToast("Le \(t.name) vous remercie", "« On vous doit une fière chandelle. » Son capitaine vous vire \(formatCredits(e.reward)).",
                              symbol: "heart.fill", tone: .good)
                } else {
                    showToast("Le \(t.name) s'en sort", "Ses agresseurs ont décroché.", symbol: "shippingbox.fill")
                }
                world.event = nil
            } else if e.timer <= 0 || far {
                world.event = nil
            }
        }
    }

    private func payEventReward(_ amount: Int) {
        save.credits += amount
        save.earned += amount
        audio.cash()
        storeSave()
    }

    /// Called when an NPC dies: war bounties, and whether the player took part in the event.
    func eventKill(_ s: Ship, byPlayer: Bool) {
        guard byPlayer, s.faction == .pirate else { return }
        if let e = world.event, e.raiders.contains(where: { $0 === s }) { e.helped = true }
        guard s.bounty > 0 else { return }
        save.credits += s.bounty
        save.earned += s.bounty
        // A kill streak has already put its own banner up.
        if streak < 2 { callout("PRIME DE GUERRE", "+\(formatCredits(s.bounty))", tone: .gold) }
    }

    // MARK: Pirate missiles

    /// Raider leaders carry a few missiles; they fire when the player is in front of them at medium range.
    func considerPirateMissile(_ s: Ship, target t: Int, distance d: Double, direction dir: float3, dt: Float) {
        s.weaponTimer -= dt
        guard t == -1, s.missileRack > 0, s.weaponTimer <= 0, d > 500, d < 2600, simd_dot(s.forward, dir) > 0.6 else { return }
        s.missileRack -= 1
        s.weaponTimer = Float.random(in: 9...14)
        let v = s.velocity + s.forward * 70 - s.orientation.up * 12
        missiles.append(Missile(position: s.worldPoint(float3(0, -1.4, -5)), velocity: v, target: nil, targetsPlayer: true,
                                faction: .pirate, damage: 18, life: 8, topSpeed: 560, turnRate: 1.6))
        let heard = Float(simd_length(s.position - (renderer?.camera.position ?? player.position)))
        audio.missileLaunch(volume: max(0.3, 1 - heard / 6000))
        if !world.missileHintShown {
            world.missileHintShown = true
            showToast("Missile en approche", "Virez serré : il va plus vite que vous mais tourne plus large.",
                      symbol: "exclamationmark.triangle.fill", tone: .warning)
        }
    }
}
