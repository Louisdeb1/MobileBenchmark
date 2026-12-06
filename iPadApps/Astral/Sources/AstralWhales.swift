import Foundation
import simd

// MARK: Body plan

/// A space whale in mesh units: nose at z = -1, tail at z = +1, scaled by the whale's half length in metres.
/// Three segments (head, body, tail) bend at two joints; the pectoral fins flap on their own.
enum WhaleShape {
    /// Body radius along the length.
    static let profile: [float2] = [
        float2(-1.00, 0.035), float2(-0.94, 0.10), float2(-0.84, 0.16), float2(-0.68, 0.205), float2(-0.50, 0.228),
        float2(-0.32, 0.232), float2(-0.16, 0.226), float2(-0.02, 0.215), float2(0.12, 0.19), float2(0.26, 0.155),
        float2(0.40, 0.115), float2(0.54, 0.082), float2(0.68, 0.058), float2(0.80, 0.042), float2(0.90, 0.032),
        float2(0.97, 0.02),
    ]

    /// Joints between head and body, and body and tail.
    static let jointA: Float = -0.12
    static let jointB: Float = 0.44
    /// The right pectoral fin hinges here.
    static let finRoot = float3(0.2, -0.1, -0.45)

    static let backColor = rgb(0x26344F)
    static let flankColor = rgb(0x4C6788)
    static let bellyColor = rgb(0xC9D4DF)
    static let mouthColor = rgb(0x0E1424)

    static func radius(_ z: Float) -> Float {
        guard let first = profile.first, let last = profile.last else { return 0 }
        if z <= first.x { return first.y }
        if z >= last.x { return last.y }
        for k in 1..<profile.count where z <= profile[k].x {
            let a = profile[k - 1], b = profile[k]
            return mixf(a.y, b.y, (z - a.x) / max(b.x - a.x, 1e-5))
        }
        return last.y
    }

    /// A point on the skin; `theta` goes round the body (0 = right flank, π/2 = back). The belly is a little flatter.
    static func surface(_ z: Float, _ theta: Float, lift: Float = 1) -> float3 {
        let r = radius(z) * lift
        let s = sin(theta)
        let sy: Float = s >= 0 ? 1 : 0.82
        return float3(r * 1.08 * cos(theta), r * sy * s, z)
    }

    static func skinColor(_ theta: Float, _ z: Float, _ j: Int) -> float4 {
        let s = sin(theta)
        var c = mixColor(bellyColor, flankColor, smoothstepf(-0.8, -0.15, s))
        c = mixColor(c, backColor, smoothstepf(0.05, 0.65, s))
        if s < -0.45 && z > -0.9 && z < 0.12 && j % 2 == 0 { c = scaleColor(c, 0.74) }   // throat pleats
        if z < -0.48 && abs(s + 0.383) < 0.05 { c = mouthColor }                         // mouth line
        return c
    }

    /// Smooth skin through rings at the given z, closed at both ends. Rings past `inner` (where the next
    /// segment's skin takes over) are pulled in a little so the joints show no seam.
    static func skin(_ b: inout MeshBuilder, rings zs: [Float], inner: Float = 9) {
        guard zs.count > 1 else { return }
        let n = 16
        var starts: [UInt32] = []
        for (k, z) in zs.enumerated() {
            let z0 = zs[max(k - 1, 0)], z1 = zs[min(k + 1, zs.count - 1)]
            let slope = (radius(z1) - radius(z0)) / max(z1 - z0, 1e-4)
            starts.append(UInt32(b.vertices.count))
            for j in 0..<n {
                let theta = Float(j) / Float(n) * 2 * .pi
                let s = sin(theta)
                let sy: Float = s >= 0 ? 1 : 0.82
                let normal = simd_normalize(float3(cos(theta) / 1.08, s / sy, -slope))
                _ = b.addVertex(surface(z, theta, lift: z > inner ? 0.97 : 1), normal, skinColor(theta, z, j))
            }
        }
        for k in 0..<(zs.count - 1) {
            for j in 0..<n {
                let a = starts[k] + UInt32(j), c = starts[k] + UInt32((j + 1) % n)
                let d = starts[k + 1] + UInt32((j + 1) % n), e = starts[k + 1] + UInt32(j)
                b.indices += [a, c, d, a, d, e]
            }
        }
        let ends: [(z: Float, dir: Float)] = [(zs[0], -1), (zs[zs.count - 1], 1)]
        for end in ends {
            let tip = float3(0, 0, end.z + end.dir * radius(end.z) * 0.5)
            let inside = float3(0, 0, end.z - end.dir * 0.05)
            for j in 0..<n {
                let t0 = Float(j) / Float(n) * 2 * .pi, t1 = Float(j + 1) / Float(n) * 2 * .pi
                b.addTriangle(tip, surface(end.z, t0), surface(end.z, t1), color: skinColor(t0, end.z, j), inside: inside)
            }
        }
    }

    static func head(_ b: inout MeshBuilder) {
        skin(&b, rings: [-1.0, -0.97, -0.94, -0.89, -0.84, -0.76, -0.68, -0.59, -0.5, -0.41, -0.32, -0.24, -0.16, -0.08], inner: -0.165)
    }

    static func body(_ b: inout MeshBuilder) {
        skin(&b, rings: [-0.16, -0.09, -0.02, 0.05, 0.12, 0.19, 0.26, 0.33, 0.40, 0.48], inner: 0.395)
        // A small dorsal fin.
        let top = radius(0.2)
        let a = float3(0, top * 0.9, 0.08), tip = float3(0, top * 1.5, 0.27), c = float3(0, radius(0.33) * 0.9, 0.33)
        let o = float3(0.008, 0, 0)
        b.addTriangle(a + o, tip + o, c + o, color: backColor, inside: float3(-1, top, 0.2))
        b.addTriangle(a - o, tip - o, c - o, color: backColor, inside: float3(1, top, 0.2))
    }

    static func tail(_ b: inout MeshBuilder) {
        skin(&b, rings: [0.40, 0.47, 0.54, 0.61, 0.68, 0.74, 0.80, 0.85, 0.90, 0.94, 0.97])
        // Flukes: a broad crescent, dark above and pale below.
        let under = scaleColor(bellyColor, 0.8)
        let h = float3(0, 0.012, 0)
        for s: Float in [-1, 1] {
            let poly = [float3(0.015 * s, 0, 0.83), float3(0.26 * s, 0.01, 0.9), float3(0.44 * s, 0.03, 1.07),
                        float3(0.13 * s, 0.005, 1.02), float3(0.015 * s, 0, 1.0)]
            for k in 1..<(poly.count - 1) {
                b.addTriangle(poly[0] + h, poly[k] + h, poly[k + 1] + h, color: backColor, inside: poly[0] - h * 4)
                b.addTriangle(poly[0] - h, poly[k] - h, poly[k + 1] - h, color: under, inside: poly[0] + h * 4)
            }
        }
    }

    /// The right pectoral fin: long and swept back like a humpback's. The left one is drawn mirrored.
    static func fin(_ b: inout MeshBuilder) {
        let pts: [float3] = [float3(0.17, -0.09, -0.53), float3(0.45, -0.17, -0.40), float3(0.80, -0.27, -0.16), float3(0.84, -0.28, -0.10),
                             float3(0.70, -0.24, -0.13), float3(0.42, -0.16, -0.30), float3(0.17, -0.11, -0.37)]
        let h = float3(0, 0.01, 0)
        let c = pts[0]
        for k in 1..<(pts.count - 1) {
            b.addTriangle(c + h, pts[k] + h, pts[k + 1] + h, color: flankColor, inside: c - h * 4)
            b.addTriangle(c - h, pts[k] - h, pts[k + 1] - h, color: bellyColor, inside: c + h * 4)
        }
    }

    /// Glowing spots, drawn as sprites that follow the bending segments.
    struct Spot {
        var position: float3
        var segment: Int
        var wave: Float
        var size: Float
        var eye: Bool
    }

    static let spots: [Spot] = {
        var r: [Spot] = []
        var rng = SeededRandom(seed: 5150)
        // Glowing freckles over the back and upper flanks, a few in small clusters, thinning towards the tail.
        while r.count < 72 {
            let z = -0.84 + 1.74 * pow(rng.float(), 1.3)
            let theta = rng.float(-0.5, Float.pi + 0.5)
            let size = 0.011 + 0.03 * pow(rng.float(), 2.4)
            let cluster = rng.chance(0.25) ? 3 : 1
            for k in 0..<cluster {
                let zz = z + (k == 0 ? 0 : rng.float(-0.025, 0.025))
                let tt = theta + (k == 0 ? 0 : rng.float(-0.12, 0.12))
                let seg = zz < WhaleShape.jointA ? 0 : (zz < WhaleShape.jointB ? 1 : 2)
                r.append(Spot(position: WhaleShape.surface(zz, tt, lift: 1.04), segment: seg, wave: zz * 6 + rng.float(0, 1.2),
                              size: k == 0 ? size : size * 0.6, eye: false))
            }
        }
        for side: Float in [-1, 1] {
            let t: Float = side > 0 ? 0.12 : Float.pi - 0.12
            r.append(Spot(position: WhaleShape.surface(-0.72, t, lift: 1.04), segment: 0, wave: 0, size: 0.05, eye: true))
            // Fin tips.
            r.append(Spot(position: float3(0.8 * side, -0.27, -0.13), segment: 3, wave: 2, size: 0.04, eye: false))
        }
        return r
    }()
}

// MARK: Herds

/// One whale of a herd: it follows the herd's slow loop, a little behind or beside the lead.
struct Whale {
    var lag: Double
    var radial: Float
    var height: Float
    var size: Float
    var phase: Float
    var beat: Float
    var bob: Float
    var song: Float = 0
    var position = double3.zero
    var orientation = simd_quatf.identityRotation
}

/// A herd grazing above a gas giant's day side.
final class WhaleHerd {
    let system: Int
    let body: Int
    let name: String
    let planet: String
    let lore: String
    let center: double3
    let loop: simd_quatf
    let loopRadius: Double
    let angularSpeed: Double
    var angle: Double
    var whales: [Whale]
    let plankton: [float4]
    var announced = false

    /// Save key: one herd per gas giant.
    var key: Int { system * 100 + body }

    init(system: Int, body: Int, planet: String, center: double3) {
        self.system = system
        self.body = body
        self.planet = planet
        self.center = center
        name = "Baleines " + frenchOf(planet)
        lore = WhaleHerd.loreLines[system % WhaleHerd.loreLines.count]
        var rng = SeededRandom(seed: UInt64(system * 97 + body * 13 + 1))
        let tiltAxis = simd_normalize(float3(rng.float(-1, 1), 0, rng.float(-1, 1)) + float3(0.01, 0, 0))
        loop = simd_quatf(angle: rng.float(-0.3, 0.3), axis: tiltAxis)
        loopRadius = Double(rng.float(1300, 1700))
        angularSpeed = 22 / loopRadius
        angle = Double(rng.float(0, 6.28))
        // A loose pod: the lead, four adults round it and a calf tucked in beside its mother (the second whale).
        let layout: [(lag: Double, radial: Float, height: Float, size: Float)] = [
            (0, 0, 0, 62), (0.055, -95, 38, 55), (0.085, 110, -32, 58), (0.14, -25, -88, 50), (0.17, 145, 66, 47), (0.068, -50, 4, 26),
        ]
        var list: [Whale] = []
        for (k, l) in layout.enumerated() {
            let calf = k == layout.count - 1
            let mother: Whale? = list.count > 1 ? list[1] : nil
            list.append(Whale(lag: l.lag + Double(rng.float(-0.005, 0.005)), radial: l.radial + rng.float(-15, 15),
                              height: l.height + rng.float(-12, 12), size: l.size,
                              phase: calf ? (mother?.phase ?? 0) + 0.9 : rng.float(0, 6.28), beat: calf ? 1.1 : rng.float(0.5, 0.7),
                              bob: calf ? (mother?.bob ?? 0) : rng.float(0, 6.28)))
        }
        whales = list
        var motes: [float4] = []
        for _ in 0..<260 {
            var p = float3(rng.float(-1, 1), rng.float(-1, 1), rng.float(-1, 1))
            if simd_length(p) > 1 { p = simd_normalize(p) * rng.float(0, 1) }
            motes.append(float4(p.x * 2600, p.y * 900, p.z * 2600, rng.float(0, 6.28)))
        }
        plankton = motes
    }

    static let loreLines = [
        "Elles broutent le plancton lumineux qui monte des hautes couches d'Ombel. Les foreurs de la Forge leur laissent le passage.",
        "Les pêcheurs de glace les appellent « les vieilles » et coupent leurs moteurs quand elles passent.",
        "Leur peau encaisse la chaleur de Calcine. Personne ne sait comment, et elles ne se laissent pas approcher assez pour le savoir.",
        "L'Institut Boréa les étudie depuis vingt ans. Il n'a jamais vu naître un petit.",
        "Même au Refuge, on ne tire pas sur elles : ça porte malheur, disent les pirates.",
    ]

    /// One herd per gas giant, on the day side and well above the rings (whose plane is tilted like the planet).
    static func herds(for sys: StarSystem) -> [WhaleHerd] {
        var out: [WhaleHerd] = []
        for (i, b) in sys.def.bodies.enumerated() where b.kind == .gas && b.parent == nil {
            let p = sys.bodyPos[i]
            let tilt = simd_quatf(angle: b.tilt, axis: simd_normalize(float3(1, 0, 0.3)))
            let n = d3(tilt.act(float3(0, 1, 0)))
            var toStar = -p
            toStar -= n * simd_dot(toStar, n)
            let len = simd_length(toStar)
            toStar = len > 1 ? toStar / len : double3(1, 0, 0)
            let side = simd_normalize(simd_cross(n, toStar))
            let flat = toStar * cos(0.55) + side * sin(0.55)
            let dir = flat * cos(0.42) + n * sin(0.42)
            out.append(WhaleHerd(system: sys.index, body: i, planet: b.name, center: p + dir * b.radius * 2.05))
        }
        return out
    }

    /// Number of herds in the whole galaxy.
    static let total: Int = Galaxy.systems.reduce(0) { n, s in n + s.bodies.filter { $0.kind == .gas && $0.parent == nil }.count }
}

// MARK: Behaviour

extension AstralGame {
    func songRecorded(_ h: WhaleHerd) -> Bool { (save.songs ?? []).contains(h.key) }

    func updateWhales(dt: Float) {
        for herd in world.herds {
            herd.angle += herd.angularSpeed * Double(dt)
            let up = herd.loop.act(float3(0, 1, 0))
            for i in herd.whales.indices {
                var w = herd.whales[i]
                let a = herd.angle - w.lag
                let r = Float(herd.loopRadius) + w.radial
                let ca = Float(cos(a)), sa = Float(sin(a))
                let bobY = sin(time * 0.21 + w.bob) * 18
                let bobV = cos(time * 0.21 + w.bob) * 18 * 0.21
                w.position = herd.center + d3(herd.loop.act(float3(ca * r, w.height + bobY, sa * r)))
                let speed = r * Float(herd.angularSpeed)
                let tangent = herd.loop.act(float3(-sa * speed, bobV, ca * speed))
                let inward = herd.loop.act(float3(-ca, 0, -sa))
                w.orientation = simd_quatf.looking(tangent, up: simd_normalize(up + inward * 0.18))
                w.phase += dt * w.beat
                w.song = max(0, w.song - dt * 0.35)
                herd.whales[i] = w
            }
        }
    }

    /// First sighting, the songs heard nearby and brushing against a whale.
    func updateWhaleEncounters(dt: Float) {
        world.brushTimer = max(0, world.brushTimer - dt)
        var nearest = Double.greatestFiniteMagnitude
        var nearestHerd: WhaleHerd?
        for herd in world.herds {
            let d = simd_length(herd.center - player.position)
            if d < nearest {
                nearest = d
                nearestHerd = herd
            }
            if !herd.announced && d < 30_000 {
                herd.announced = true
                if songRecorded(herd) {
                    showToast(herd.name, "Le troupeau que vous avez enregistré nage toujours ici.", symbol: "water.waves", tone: .lore)
                } else {
                    showToast("Un chant inconnu", "Des signaux biologiques résonnent au-dessus de \(herd.planet). Approchez pour les enregistrer.",
                              symbol: "waveform", tone: .lore)
                }
            }
            // Whales are soft but huge: they push the ship aside.
            if d < 4000 {
                for w in herd.whales {
                    let axis = d3(w.orientation.forward)
                    let rel = player.position - w.position
                    let along = min(max(simd_dot(rel, axis), -Double(w.size) * 0.85), Double(w.size) * 0.8)
                    let v = rel - axis * along
                    let dist = simd_length(v)
                    let minD = Double(w.size) * 0.23 + Double(player.radius)
                    guard dist < minD, dist > 1e-3 else { continue }
                    let n = v / dist
                    player.position += n * (minD - dist)
                    let nf = f3(n)
                    let vn = simd_dot(player.velocity, nf)
                    if vn < 0 { player.velocity -= nf * vn * 1.2 }
                    if world.brushTimer <= 0 {
                        world.brushTimer = 25
                        shake = max(shake, 0.35)
                        showToast("Doucement", "Vous venez de frôler une baleine. Elle ne vous en veut pas.", symbol: "water.waves")
                    }
                }
            }
        }
        // Their calls carry for 25 km.
        guard let herd = nearestHerd, nearest < 25_000 else { return }
        world.songTimer -= dt
        if world.songTimer <= 0 {
            let k = 1 - Float(nearest / 25_000)
            world.songTimer = world.recordProgress > 0 ? Float.random(in: 2.2...3.5) : Float.random(in: 5...10)
            audio.whaleSong(volume: 0.12 + 0.88 * k * k)
            if !herd.whales.isEmpty { herd.whales[Int.random(in: 0..<herd.whales.count)].song = 1 }
        }
    }

    /// Recording prompt when the ship hangs near a herd it has not recorded yet.
    func whaleRecordingPrompt(dt: Float) -> PromptInfo? {
        guard cruiseState != 2 else {
            world.recordProgress = 0
            return nil
        }
        for herd in world.herds where !songRecorded(herd) {
            var close = simd_length(herd.center - player.position) < 2200
            if !close { close = herd.whales.contains { simd_length($0.position - player.position) < 1200 } }
            guard close else { continue }
            let before = Int(world.recordProgress * 12)
            if input.isHeld("interact") {
                world.recordProgress = min(1, world.recordProgress + dt / 6)
            } else {
                world.recordProgress = max(0, world.recordProgress - dt * 0.4)
            }
            if Int(world.recordProgress * 12) > before { audio.scanTick() }
            if world.recordProgress >= 1 {
                recordSong(herd)
                return nil
            }
            return PromptInfo(title: herd.name, action: "Maintenez pour enregistrer leur chant", symbol: "waveform",
                              progress: Double(world.recordProgress))
        }
        world.recordProgress = 0
        return nil
    }

    private func recordSong(_ herd: WhaleHerd) {
        world.recordProgress = 0
        var songs = save.songs ?? []
        guard !songs.contains(herd.key) else { return }
        songs.append(herd.key)
        save.songs = songs
        let reward = 2500 + 400 * herd.system
        save.credits += reward
        save.earned += reward
        audio.cash()
        audio.whaleSong(volume: 1)
        for i in herd.whales.indices { herd.whales[i].song = 1 }
        flashScreen(float3(0.3, 0.9, 1.0), 0.7)
        callout("CHANT ENREGISTRÉ", "\(songs.count) sur \(WhaleHerd.total)", tone: .cool, duration: 2.4)
        showToast(herd.name, herd.lore, symbol: "water.waves", tone: .lore)
        showToast("L'Institut Boréa paie \(formatCredits(reward))", "L'enregistrement part pour Givre par le prochain cargo.",
                  symbol: "waveform", tone: .good)
        if songs.count >= WhaleHerd.total {
            save.credits += 8000
            save.earned += 8000
            showToast("Les cinq chants", "L'Institut en tire une symphonie et vous en verse les droits : +\(formatCredits(8000)).",
                      symbol: "music.note", tone: .good)
        }
        storeSave()
    }

    // MARK: Drawing

    func drawWhales(r: SpaceRenderer, cam: double3) {
        for herd in world.herds {
            let hc = f3(herd.center - cam)
            let hd = simd_length(hc)
            if hd > 600_000 { continue }
            if hd > 40_000 {
                // From afar the herd is a faint luminous patch.
                r.sprites.append(SpriteInstance(posSize: float4(hc, hd * 0.012), color: float4(0.25, 0.85, 0.75, 0.22),
                                                axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
                continue
            }
            drawPlankton(herd, hc: hc, distance: hd, r: r)
            for w in herd.whales { drawWhale(w, r: r, cam: cam) }
        }
    }

    private func drawPlankton(_ herd: WhaleHerd, hc: float3, distance: Float, r: SpaceRenderer) {
        let fade = saturate((40_000 - distance) / 12_000)
        guard fade > 0.01 else { return }
        for p in herd.plankton {
            let drift = float3(sin(time * 0.07 + p.w) * 40, sin(time * 0.05 + p.w * 1.7) * 25, cos(time * 0.06 + p.w * 0.6) * 40)
            let twinkle = 0.55 + 0.45 * sin(time * 1.1 + p.w * 3)
            let size = 4 + 8 * (0.5 + 0.5 * sin(p.w * 7.3))
            r.sprites.append(SpriteInstance(posSize: float4(hc + p.xyz + drift, size), color: float4(0.3, 1.0, 0.75, 0.6 * twinkle * fade),
                                            axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
        }
    }

    private static func hinge(_ z: Float, _ angle: Float) -> float4x4 {
        float4x4(translation: float3(0, 0, z)) * float4x4.rotationX(angle) * float4x4(translation: float3(0, 0, -z))
    }

    private func drawWhale(_ w: Whale, r: SpaceRenderer, cam: double3) {
        let b = r.batch
        let rel = f3(w.position - cam)
        let dist = simd_length(rel)
        let base = modelMatrix(rel, w.orientation, w.size)
        let headM = base * Self.hinge(WhaleShape.jointA, -0.035 * sin(w.phase))
        let bodyM = base * Self.hinge(WhaleShape.jointA, 0.07 * sin(w.phase - 0.7))
        let tailM = bodyM * Self.hinge(WhaleShape.jointB, 0.24 * sin(w.phase - 1.6))
        b.add(meshes.whaleHead, headM, mode: 3)
        b.add(meshes.whaleBody, bodyM, mode: 3)
        b.add(meshes.whaleTail, tailM, mode: 3)
        let flap = 0.2 * sin(w.phase * 0.5 + 0.9) - 0.05
        let root = WhaleShape.finRoot
        let finHinge = float4x4(translation: root) * float4x4.rotationZ(flap) * float4x4(translation: -root)
        let finRight = headM * finHinge
        b.add(meshes.whaleFin, finRight, mode: 3)
        b.add(meshes.whaleFin, headM * float4x4(scale: float3(-1, 1, 1)) * finHinge, mode: 3)
        if dist < 16_000 {
            let glow = 1 + w.song * 2.5
            for spot in WhaleShape.spots {
                let m: float4x4
                switch spot.segment {
                case 0: m = headM
                case 1: m = bodyM
                case 2: m = tailM
                default: m = spot.position.x > 0 ? finRight : headM * float4x4(scale: float3(-1, 1, 1)) * finHinge
                }
                let local = spot.segment == 3 ? float3(abs(spot.position.x), spot.position.y, spot.position.z) : spot.position
                let p = (m * float4(local, 1)).xyz
                let wave: Float = spot.eye ? 1 : 0.45 + 0.55 * max(0, sin(time * 1.6 - spot.wave))
                let color = spot.eye ? float3(0.8, 0.95, 1.0) : float3(0.35, 0.9, 1.0)
                r.sprites.append(SpriteInstance(posSize: float4(p, spot.size * w.size),
                                                color: float4(color, (spot.eye ? 2.5 : 1.6) * wave * glow),
                                                axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
            }
        }
        if dist > 2500 {
            // A soft halo so the herd reads from a distance.
            r.sprites.append(SpriteInstance(posSize: float4(rel, w.size * 1.1), color: float4(0.3, 0.75, 1.0, 0.18 + w.song * 0.3),
                                            axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
        }
    }
}
