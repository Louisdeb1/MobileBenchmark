import Foundation
import simd

/// One ring of a course: its centre and the direction it must be crossed in.
struct RaceGate {
    var position: double3
    var axis: float3
}

enum RaceMedal: Int, Comparable {
    case unranked = 0, bronze, silver, gold

    static func < (a: RaceMedal, b: RaceMedal) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .unranked: return "Sans médaille"
        case .bronze: return "Bronze"
        case .silver: return "Argent"
        case .gold: return "Or"
        }
    }

    var callout: String {
        switch self {
        case .unranked: return "ARRIVÉE"
        case .bronze: return "MÉDAILLE DE BRONZE"
        case .silver: return "MÉDAILLE D'ARGENT"
        case .gold: return "MÉDAILLE D'OR"
        }
    }

    /// Prize money earned once the medal is reached (each better medal pays the difference).
    var prize: Int {
        switch self {
        case .unranked: return 0
        case .bronze: return 900
        case .silver: return 1800
        case .gold: return 3000
        }
    }
}

/// A time trial beside a station: twelve rings on a rolling loop. The first ring is both start and finish.
/// Medal paces: bronze 180 m/s on average, silver 235 (the starting Alcyon, boosting well), gold 300 (an engine upgrade or the Mistral).
struct RaceCourse {
    static let gateRadius: Float = 55

    let key: String
    let station: Int
    let name: String
    let gates: [RaceGate]
    let length: Double
    let gold: Double
    let silver: Double
    let bronze: Double

    func medal(_ time: Double) -> RaceMedal {
        if time <= gold { return .gold }
        if time <= silver { return .silver }
        if time <= bronze { return .bronze }
        return .unranked
    }

    func threshold(_ m: RaceMedal) -> Double {
        switch m {
        case .gold: return gold
        case .silver: return silver
        default: return bronze
        }
    }

    static func name(for station: String) -> String {
        switch station {
        case "Port-Aube": return "Boucle de Port-Aube"
        case "Forge d'Ombel": return "Circuit des Forgerons"
        case "Carrière de Vey": return "Slalom de Vey"
        case "Havre d'Ilo": return "Boucle des Moissons"
        case "Station Dune": return "Circuit des Dunes"
        case "Comptoir Varech": return "Boucle du Comptoir"
        case "Fonderie Brasier": return "Circuit de la Coulée"
        case "Puits de Scorie": return "Slalom du Puits"
        case "Halte Calcine": return "Boucle de la Halte"
        case "Institut Boréa": return "Circuit de l'Institut"
        case "Relais Opale": return "Slalom d'Opale"
        case "Bastion Azur": return "Parcours du Bastion"
        case "Avant-poste Mirage": return "Boucle du Mirage"
        default: return "Circuit de \(station)"
        }
    }

    /// One course per station that welcomes pilots, a few kilometres off its bay.
    static func courses(for sys: StarSystem) -> [RaceCourse] {
        var out: [RaceCourse] = []
        for (i, st) in sys.def.stations.enumerated() where st.kind != .pirate && st.kind != .ancient {
            var rng = SeededRandom(seed: UInt64(sys.index * 1009 + i * 71 + 5))
            let dock = sys.dockPoint(i)
            let out1 = d3(sys.stationAxis[i])
            var side = simd_cross(out1, double3(0, 1, 0))
            if simd_length(side) < 0.1 { side = double3(1, 0, 0) }
            side = simd_normalize(side) * (rng.chance(0.5) ? 1 : -1)
            let center = dock + out1 * 4200 + side * 2600
            // A roughly level loop, tilted a little; the first ring faces the station.
            let n = simd_normalize(double3(Double(rng.float(-0.25, 0.25)), 1, Double(rng.float(-0.25, 0.25))))
            let toward = center - dock
            let v = simd_normalize(toward - n * simd_dot(toward, n))
            let u = simd_cross(n, v)
            let a = Double(rng.float(2600, 3400))
            let b = Double(rng.float(1800, 2400))
            let p1 = Double(rng.float(0, 6.28))
            let p2 = Double(rng.float(0, 6.28))
            func point(_ t: Double) -> double3 {
                let flat = u * (a * cos(t)) + v * (b * sin(t))
                return center + flat + n * (450 * sin(2 * t + p1) + 220 * sin(3 * t + p2))
            }
            func tangent(_ t: Double) -> double3 {
                let flat = u * (-a * sin(t)) + v * (b * cos(t))
                return flat + n * (900 * cos(2 * t + p1) + 660 * cos(3 * t + p2))
            }
            let count = 12
            let start = 1.5 * Double.pi
            var gates: [RaceGate] = []
            for k in 0..<count {
                let t = start + Double(k) / Double(count) * 2 * .pi
                gates.append(RaceGate(position: point(t), axis: simd_normalize(f3(tangent(t)))))
            }
            var length = 0.0
            var last = point(start)
            for k in 1...240 {
                let p = point(start + Double(k) / 240 * 2 * .pi)
                length += simd_length(p - last)
                last = p
            }
            out.append(RaceCourse(key: "\(sys.index)-\(i)", station: i, name: RaceCourse.name(for: st.name), gates: gates, length: length,
                                  gold: length / 300, silver: length / 235, bronze: length / 180))
        }
        return out
    }
}

/// The race being run.
struct RaceRun {
    var course: Int
    var next = 1
    var passed = 0
    var time: Double = 0
}

/// Race clock in French: « 1:04,2 ».
func raceClock(_ t: Double) -> String {
    let tenths = max(0, Int((t * 10).rounded(.down)))
    return String(format: "%d:%02d,%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
}

extension AstralGame {
    func raceBest(_ c: RaceCourse) -> Double? { save.raceBest?[c.key] }

    // MARK: Running

    func updateRace(dt: Float) {
        guard var run = world.run else {
            startRaceIfCrossing()
            return
        }
        guard world.courses.indices.contains(run.course) else {
            world.run = nil
            return
        }
        let c = world.courses[run.course]
        run.time += Double(dt)
        if cruiseState != 0 {
            abortRace("Course annulée", "La croisière est interdite sur le circuit.")
            return
        }
        if run.time > c.bronze * 2 {
            abortRace("Hors délai", "Le chrono de \(c.name) a été remis à zéro. Retentez votre chance à l'arche de départ.")
            return
        }
        let g = c.gates[run.next]
        if simd_length(player.position - g.position) > 12_000 {
            abortRace("Course abandonnée", "Vous avez quitté \(c.name).")
            return
        }
        if crossed(g) {
            if run.next == 0 {
                finishRace(c, run)
                return
            }
            run.passed += 1
            run.next = (run.next + 1) % c.gates.count
            audio.raceGate(run.passed)
            particles.shockRing(at: g.position, size: RaceCourse.gateRadius, grow: 160, color: float3(1.0, 0.75, 0.3), intensity: 1.8)
        }
        world.run = run
    }

    /// Whether the ship went through a ring this frame, in the right direction.
    private func crossed(_ g: RaceGate) -> Bool {
        let axis = d3(g.axis)
        let d0 = simd_dot(previousPosition - g.position, axis)
        let d1 = simd_dot(player.position - g.position, axis)
        guard d0 < 0, d1 >= 0 else { return false }
        let t = d0 / (d0 - d1)
        let p = previousPosition + (player.position - previousPosition) * t
        return simd_length(p - g.position) < Double(RaceCourse.gateRadius + 6)
    }

    private func startRaceIfCrossing() {
        guard cruiseState == 0 else { return }
        for (k, c) in world.courses.enumerated() {
            guard let g = c.gates.first, simd_length(player.position - g.position) < 3000, crossed(g) else { continue }
            world.run = RaceRun(course: k)
            autopilot = false
            navKind = 6
            navIndex = k
            audio.raceStart()
            callout("PARTEZ !".frenchSpacing, c.name, tone: .cool, duration: 1.4)
            particles.shockRing(at: g.position, size: RaceCourse.gateRadius, grow: 220, color: float3(0.5, 1.0, 0.6), intensity: 2)
            return
        }
    }

    private func finishRace(_ c: RaceCourse, _ run: RaceRun) {
        world.run = nil
        let t = run.time
        let medal = c.medal(t)
        var bests = save.raceBest ?? [:]
        let previous = bests[c.key]
        let before: RaceMedal = previous.map { c.medal($0) } ?? .unranked
        let record = previous.map { t < $0 } ?? true
        if record {
            bests[c.key] = t
            save.raceBest = bests
        }
        let reward = medal > before ? medal.prize - before.prize : 150
        save.credits += reward
        save.earned += reward
        let clock = raceClock(t)
        let tone: AstralCallout.Tone = medal == .gold ? .gold : (medal == .unranked ? .neutral : .cool)
        callout(medal.callout, record ? "\(clock) · nouveau record" : clock, tone: tone, duration: 3)
        audio.raceFinish(medal.rawValue)
        particles.shockRing(at: c.gates[0].position, size: RaceCourse.gateRadius, grow: 260, color: float3(1.0, 0.85, 0.4), intensity: 2.5)
        flashScreen(float3(1.0, 0.85, 0.45), medal == .gold ? 0.6 : 0.3)
        var detail: String
        if medal > before {
            detail = "Médaille \(medal == .gold ? "d'or" : (medal == .silver ? "d'argent" : "de bronze")) : la station vous verse \(formatCredits(reward))."
        } else {
            detail = "Prime de participation : \(formatCredits(reward))."
        }
        if medal < .gold {
            let next = RaceMedal(rawValue: medal.rawValue + 1) ?? .gold
            detail += " \(next.label) sous \(raceClock(c.threshold(next)))."
        }
        showToast("\(c.name) : \(clock)", detail, symbol: "flag.checkered", tone: .good)
        storeSave()
    }

    private func abortRace(_ title: String, _ detail: String) {
        world.run = nil
        audio.deny()
        showToast(title, detail, symbol: "flag.slash.fill", tone: .warning)
    }

    func racePrompt() -> PromptInfo? {
        guard world.run == nil else { return nil }
        for c in world.courses {
            guard let g = c.gates.first, simd_length(player.position - g.position) < 2500 else { continue }
            if cruiseState == 2 {
                return PromptInfo(title: c.name, action: "Quittez la croisière pour courir", symbol: "flag.checkered")
            }
            let best = raceBest(c).map { " · record \(raceClock($0))" } ?? ""
            return PromptInfo(title: c.name, action: "Traversez l'arche verte pour lancer le chrono\(best)", symbol: "flag.checkered")
        }
        return nil
    }

    func raceInfo() -> RaceInfo? {
        guard let run = world.run, world.courses.indices.contains(run.course) else { return nil }
        let c = world.courses[run.course]
        let t = run.time
        var target = "Hors médaille"
        var tier = 0
        if t < c.gold {
            target = "Or sous \(raceClock(c.gold))"
            tier = 3
        } else if t < c.silver {
            target = "Argent sous \(raceClock(c.silver))"
            tier = 2
        } else if t < c.bronze {
            target = "Bronze sous \(raceClock(c.bronze))"
            tier = 1
        }
        let n = run.next == 0 ? c.gates.count : run.next
        return RaceInfo(name: c.name, clock: raceClock(t), gate: run.next == 0 ? "Arche d'arrivée" : "Porte \(n) sur \(c.gates.count)",
                        target: target, tier: tier, best: raceBest(c).map { "Record \(raceClock($0))" },
                        progress: Double(run.passed) / Double(c.gates.count))
    }

    // MARK: Drawing

    func drawRaces(r: SpaceRenderer, cam: double3) {
        let b = r.batch
        let radius = RaceCourse.gateRadius
        for (k, c) in world.courses.enumerated() {
            guard let first = c.gates.first, simd_length(first.position - cam) < 45_000 else { continue }
            let active: RaceRun? = world.run?.course == k ? world.run : nil
            for (i, g) in c.gates.enumerated() {
                let rel = f3(g.position - cam)
                let rot = simd_quatf(from: float3(0, 0, 1), to: g.axis)
                var color = float3(0.3, 0.65, 1.0)
                var alpha: Float = 0.25
                var lit = false
                if let run = active {
                    if i == run.next {
                        color = float3(1.0, 0.72, 0.25) * 2.2
                        alpha = 0.8 + 0.2 * sin(time * 7)
                        lit = true
                    } else if i == (run.next + 1) % c.gates.count {
                        color = float3(1.0, 0.72, 0.3)
                        alpha = 0.45
                    } else {
                        alpha = 0.1
                    }
                } else if i == 0 {
                    color = float3(0.45, 1.0, 0.55) * 1.8
                    alpha = 0.75 + 0.25 * sin(time * 2.5)
                    lit = true
                }
                let model = modelMatrix(rel, rot, radius)
                b.addGlow(meshes.raceRing, model, color: float4(color, 0), alpha: alpha)
                guard lit else { continue }
                // A faint swirl inside the ring to fly through, and beacons chasing round it.
                b.addGlow(meshes.gateField, modelMatrix(rel, rot, radius * 0.97), color: float4(color * 0.2, 0), alpha: 0.16, mode: 3)
                for j in 0..<8 {
                    let a = Float(j) / 8 * 2 * .pi
                    let p = rel + rot.act(float3(cos(a), sin(a), 0) * (radius + 3))
                    let chase = max(0, sin(time * 6 - Float(j) * 0.8))
                    r.sprites.append(SpriteInstance(posSize: float4(p, 4), color: float4(color, 0.6 + 2.4 * chase),
                                                    axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
                }
            }
        }
    }
}

extension RaceCourse {
    /// A lit torus in the XY plane (axis +Z), radius 1, for the race rings.
    static func ringMesh(_ b: inout MeshBuilder) {
        let n = 56, m = 8
        let tube: Float = 0.05
        var starts: [UInt32] = []
        for i in 0...n {
            let a = Float(i) / Float(n) * 2 * .pi
            let c = float3(cos(a), sin(a), 0)
            starts.append(UInt32(b.vertices.count))
            for j in 0..<m {
                let t = Float(j) / Float(m) * 2 * .pi
                let normal = c * cos(t) + float3(0, 0, 1) * sin(t)
                _ = b.addVertex(c + normal * tube, normal, float4(1, 1, 1, 0))
            }
        }
        for i in 0..<n {
            for j in 0..<m {
                let i0 = starts[i] + UInt32(j), i1 = starts[i] + UInt32((j + 1) % m)
                let i2 = starts[i + 1] + UInt32((j + 1) % m), i3 = starts[i + 1] + UInt32(j)
                b.indices += [i0, i1, i2, i0, i2, i3]
            }
        }
    }
}
