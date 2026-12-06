import Foundation
import SwiftUI
import simd

/// The living side of a system: whale herds above the gas giants, ring races beside the stations,
/// and the battles and distress calls that break out while you fly.
final class AstralWorld {
    var herds: [WhaleHerd] = []
    var songTimer: Float = 4
    var recordProgress: Float = 0
    var brushTimer: Float = 0

    var courses: [RaceCourse] = []
    var run: RaceRun?

    var event: WorldEvent?
    var eventTimer: Float = 90
    var missileHintShown = false

    /// Drops what cannot survive a respawn or a new game.
    func interrupt() {
        run = nil
        event = nil
        recordProgress = 0
    }
}

/// « de Corail », « d'Aube » : the French preposition, elided before a vowel.
func frenchOf(_ name: String) -> String {
    guard let c = name.first else { return "de " + name }
    return "AEIOUYÉÈÊÂÎÔŒaeiouyéèêâîôœ".contains(c) ? "d'" + name : "de " + name
}

/// A marker the world asks the HUD to draw.
struct WorldMarker {
    var id: String
    var kind: HUDMarker.Kind
    var position: double3
    var label: String
    var offscreen: Bool
}

/// A radar contact of the world.
struct WorldBlip {
    var id: Int
    var kind: RadarDot.Kind
    var position: double3
    var clamp: Bool
}

extension AstralGame {

    // MARK: Lifecycle

    func setUpWorld(sys: StarSystem) {
        world.herds = WhaleHerd.herds(for: sys)
        world.courses = RaceCourse.courses(for: sys)
        world.interrupt()
        world.eventTimer = Float.random(in: 70...130)
        world.songTimer = 4
    }

    func updateWorld(dt: Float, sys: StarSystem) {
        updateWhales(dt: dt)
        let flying = hud.overlay == .none && !ShotMode.isActive && docked == nil && dockingStation == nil && player.alive
        guard flying else { return }
        updateWhaleEncounters(dt: dt)
        updateRace(dt: dt)
        updateEvents(dt: dt, sys: sys)
    }

    func drawWorld(r: SpaceRenderer, cam: double3) {
        drawWhales(r: r, cam: cam)
        drawRaces(r: r, cam: cam)
    }

    /// Prompts of the world, checked after docking and relic scans.
    func worldPrompt(dt: Float) -> PromptInfo? {
        if let p = whaleRecordingPrompt(dt: dt) { return p }
        return racePrompt()
    }

    // MARK: Navigation

    /// Navigation kinds 5 (a whale herd) and 6 (a race course).
    func worldNavTarget(kind: Int, index: Int) -> NavTarget? {
        if kind == 5, world.herds.indices.contains(index) {
            let h = world.herds[index]
            let known = h.announced || songRecorded(h)
            return NavTarget(position: h.center, name: known ? h.name : "Signal biologique", detail: "Au-dessus de \(h.planet)",
                             symbol: "water.waves", arrive: 1800)
        }
        if kind == 6, world.courses.indices.contains(index) {
            let c = world.courses[index]
            if let run = world.run, run.course == index, c.gates.indices.contains(run.next) {
                let g = c.gates[run.next]
                return NavTarget(position: g.position, name: run.next == 0 ? "Arche d'arrivée" : "Porte \(run.next)",
                                 detail: c.name, symbol: "flag.checkered", arrive: 0)
            }
            guard let g = c.gates.first else { return nil }
            return NavTarget(position: g.position - d3(g.axis) * 700, name: c.name, detail: "Course d'anneaux",
                             symbol: "flag.checkered", arrive: 400)
        }
        return nil
    }

    // MARK: Map, markers and radar

    func worldMapItems() -> [MapItem] {
        var items: [MapItem] = []
        let whaleColor = Color(red: 0.4, green: 0.95, blue: 0.85)
        for (k, h) in world.herds.enumerated() {
            let known = h.announced || songRecorded(h)
            let detail = songRecorded(h) ? "Chant enregistré" : (known ? "Troupeau de baleines stellaires" : "Signal biologique inconnu")
            items.append(MapItem(id: "w\(k)", kind: .whales, name: known ? h.name : "Signal biologique", detail: detail,
                                 x: h.center.x, z: h.center.z, radius: 0, color: whaleColor, navKind: 5, navIndex: k,
                                 locked: false, nudgeY: -24))
        }
        for (k, c) in world.courses.enumerated() {
            guard let g = c.gates.first else { continue }
            var detail = "Contre-la-montre · 12 portes · \(formatDistance(c.length))"
            if let best = raceBest(c) {
                let medal = c.medal(best)
                detail = "Record \(raceClock(best))" + (medal == .unranked ? "" : " · \(medal.label)")
            }
            items.append(MapItem(id: "r\(k)", kind: .race, name: c.name, detail: detail, x: g.position.x, z: g.position.z,
                                 radius: 0, color: Color(red: 1, green: 0.78, blue: 0.3), navKind: 6, navIndex: k,
                                 locked: false, nudgeX: 18, nudgeY: -18))
        }
        return items
    }

    func worldMarkers() -> [WorldMarker] {
        var out: [WorldMarker] = []
        for (k, h) in world.herds.enumerated() where !(navKind == 5 && navIndex == k) {
            let d = simd_length(h.center - player.position)
            guard d > 2500, d < 60_000 else { continue }
            let known = h.announced || songRecorded(h)
            out.append(WorldMarker(id: "w\(k)", kind: .whales, position: h.center, label: known ? h.name : "Signal biologique",
                                   offscreen: false))
        }
        if let run = world.run, world.courses.indices.contains(run.course), !(navKind == 6 && navIndex == run.course) {
            let c = world.courses[run.course]
            if c.gates.indices.contains(run.next) {
                out.append(WorldMarker(id: "ring", kind: .ring, position: c.gates[run.next].position,
                                       label: run.next == 0 ? "Arrivée" : "Porte \(run.next)", offscreen: true))
            }
        } else if world.run == nil {
            for (k, c) in world.courses.enumerated() where !(navKind == 6 && navIndex == k) {
                guard let g = c.gates.first else { continue }
                let d = simd_length(g.position - player.position)
                if d > 600 && d < 15_000 {
                    out.append(WorldMarker(id: "r\(k)", kind: .ring, position: g.position, label: c.name, offscreen: false))
                }
            }
        }
        if let e = world.event {
            switch e.kind {
            case .distress:
                if let t = e.trader, inPlay(t) {
                    out.append(WorldMarker(id: "sos", kind: .distress, position: t.position, label: t.name, offscreen: true))
                }
            case .battle:
                if let c = eventCentroid(e), simd_length(c - player.position) > 1500 {
                    out.append(WorldMarker(id: "battle", kind: .battle, position: c, label: "Bataille", offscreen: true))
                }
            }
        }
        return out
    }

    func worldBlips() -> [WorldBlip] {
        var out: [WorldBlip] = []
        var k = 0
        for h in world.herds where simd_length(h.center - player.position) < 9000 {
            for w in h.whales {
                out.append(WorldBlip(id: 90_000 + k, kind: .creature, position: w.position, clamp: false))
                k += 1
            }
        }
        if let run = world.run, world.courses.indices.contains(run.course) {
            let c = world.courses[run.course]
            if c.gates.indices.contains(run.next) {
                out.append(WorldBlip(id: 89_000, kind: .ring, position: c.gates[run.next].position, clamp: true))
            }
        }
        return out
    }
}

// MARK: Screenshot scenes

extension AstralGame {
    /// Shot 6: the Ombel herd in front of its planet. Shot 7: a ring race seen from the chase camera, HUD shown.
    func setUpWorldShot(_ index: Int, r: SpaceRenderer, sys: StarSystem) {
        lookIdle = -1000
        if index == 6 {
            if let h = world.herds.first {
                // Start the loop where the lead whale swims across the line of sight to the planet.
                let toPlanet = simd_normalize(f3(sys.bodyPos[h.body] - h.center))
                let q = h.loop.inverse.act(toPlanet)
                h.angle = Double(atan2(q.z, q.x)) + 0.12
                for k in h.whales.indices { h.whales[k].song = k % 2 == 0 ? 0.9 : 0.35 }
            }
            updateWhales(dt: 0)
            placeWhaleCamera(r: r, sys: sys)
            return
        }
        save.ship = HullModel.mistral.rawValue
        save.paint = 1
        applyStats(refill: true)
        // A course in sunlight (Port-Aube's lies in Néria's shadow), then a ring with the sun behind the ship
        // and the station's planet ahead, so the chase camera sees a lit hull against a lit world.
        func sunlit(_ c: RaceCourse) -> Float {
            guard let parent = sys.def.stations[c.station].parent else { return 0.6 }
            let out = simd_normalize(f3(sys.stationPos[c.station] - sys.bodyPos[parent]))
            return simd_dot(out, simd_normalize(f3(-sys.bodyPos[parent])))
        }
        guard let ci = world.courses.indices.max(by: { sunlit(world.courses[$0]) < sunlit(world.courses[$1]) }) else { return }
        let c = world.courses[ci]
        guard c.gates.count > 4 else { return }
        let parent = sys.def.stations[c.station].parent
        func framing(_ k: Int) -> Float {
            let g = c.gates[k]
            let toStar = simd_normalize(f3(-g.position))
            let toPlanet = parent.map { simd_normalize(f3(sys.bodyPos[$0] - g.position)) } ?? .zero
            return simd_dot(g.axis, toPlanet) + 0.7 * simd_dot(-g.axis, toStar)
        }
        let k = (2..<(c.gates.count - 1)).max(by: { framing($0) < framing($1) }) ?? 3
        world.run = RaceRun(course: ci, next: k, passed: k - 1, time: c.length * Double(k - 1) / 12 / 265)
        navKind = 6
        navIndex = ci
        let g = c.gates[k]
        var right = simd_cross(g.axis, float3(0, 1, 0))
        if simd_length(right) < 0.1 { right = float3(1, 0, 0) }
        right = simd_normalize(right)
        player.position = g.position - d3(g.axis * 430) + d3(right * 6)
        player.orientation = simd_quatf.looking(f3(g.position - player.position))
        player.velocity = player.forward * 265
        player.engine = 1.0
        previousPosition = player.position
        camOrientation = player.orientation
        camZoom = 1.15
        camLook = float2(0.14, -0.04)
        updateChaseCamera(dt: 1, look: .zero, zoom: 0, r: r)
    }

    func updateWorldShot(dt: Float, r: SpaceRenderer) {
        if ShotMode.index == 6, let sys = system {
            placeWhaleCamera(r: r, sys: sys)
        } else {
            updateChaseCamera(dt: dt, look: .zero, zoom: 0, r: r)
        }
    }

    /// A three-quarter view of the pod from a little above the lead whale (low enough for the flukes to read
    /// edge-on), on the far side from the planet so that the gas giant fills the background.
    private func placeWhaleCamera(r: SpaceRenderer, sys: StarSystem) {
        guard let h = world.herds.first, let lead = h.whales.first else { return }
        let q = lead.orientation
        let f = q.forward, u = q.up
        let toPlanet = simd_normalize(f3(sys.bodyPos[h.body] - lead.position))
        var side = toPlanet - f * simd_dot(toPlanet, f) - u * simd_dot(toPlanet, u)
        if simd_length(side) < 0.05 { side = q.right }
        side = simd_normalize(side)
        // Swing the camera towards the whale's front as far as the planet stays behind it.
        var bestScore = -Float.greatestFiniteMagnitude
        var bestDir = -side
        for ai in 0...10 {
            let a = Float(ai) * 0.07
            for ei in 0...4 {
                let e = 0.06 + Float(ei) * 0.05
                let dir = -side * (cos(e) * cos(a)) + f * (cos(e) * sin(a)) + u * sin(e)
                let gamma = acos(min(1, max(-1, simd_dot(-dir, toPlanet))))
                let score = a - max(0, gamma - 0.42) * 8 - abs(e - 0.17) * 0.5
                if score > bestScore {
                    bestScore = score
                    bestDir = dir
                }
            }
        }
        let size = lead.size
        let cam = lead.position + d3(bestDir * (size * 5.3))
        // Aim a little behind and below the lead so the rest of the pod comes into frame.
        let target = lead.position - d3(f * (size * 1.4) + u * (size * 0.6))
        r.camera.position = cam
        r.camera.orientation = simd_quatf.looking(f3(target - cam), up: u)
        r.camera.fovY = 0.92
        r.cameraVelocity = .zero
    }

    /// Shots 8 and 9: docked at Port-Aube, hangar tab open, with a second hull and a few liveries owned.
    func setUpHangarShot() {
        save.credits = 41_500
        save.fleet = [HullModel.mistral.rawValue]
        save.ship = HullModel.mistral.rawValue
        save.paints = [3, 7]
        save.paint = 3
        save.leviathanDefeated = true
        applyStats(refill: true)
        dock(at: 0)
    }
}
