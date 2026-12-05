import Metal
import simd

/// Mesh indices registered in the renderer's batch.
struct AstralMeshes {
    var player = 0, playerGlass = 0
    var pirate = 0, police = 0, trader = 0
    var flame = 0, glowBall = 0
    var station = 0, stationRing = 0, stationLights = 0
    var vigie = 0
    var gate = 0, gateField = 0
    var relic = 0, relicGlow = 0
    var asteroids: [Int] = []
    var ore = 0, crystal = 0, canister = 0
    var leviathan = 0, turret = 0, missile = 0, bubble = 0
    var debris: [Int] = []
}

/// Ship roles; each has its own hull mesh and engine layout (ship space: nose towards -Z, up +Y, metres).
enum ShipRole: Int {
    case player, pirate, police, trader, dreadnought, turret

    var engines: [float3] {
        switch self {
        case .player: return [float3(-2.4, 0.2, 8.6), float3(2.4, 0.2, 8.6)]
        case .pirate: return [float3(0, 0.4, 7.8), float3(-3.6, -0.4, 6.4), float3(3.6, -0.4, 6.4)]
        case .police: return [float3(-2.8, 0, 8.4), float3(2.8, 0, 8.4)]
        case .trader: return [float3(-3.5, 0, 22), float3(3.5, 0, 22), float3(0, 3.5, 22)]
        case .dreadnought: return [float3(-12, 6, 101), float3(12, 6, 101), float3(-12, -6, 101), float3(12, -6, 101)]
        case .turret: return []
        }
    }

    var guns: [float3] {
        switch self {
        case .player: return [float3(-4.6, -0.4, -4), float3(4.6, -0.4, -4)]
        case .pirate: return [float3(-2.2, -0.6, -8), float3(2.2, -0.6, -8)]
        case .police: return [float3(-3.4, -0.8, -6), float3(3.4, -0.8, -6)]
        case .trader: return []
        case .dreadnought: return []
        case .turret: return [float3(-1.1, 0.4, -7.5), float3(1.1, 0.4, -7.5)]
        }
    }

    var radius: Float {
        switch self {
        case .player: return 11
        case .pirate: return 10
        case .police: return 11
        case .trader: return 26
        case .dreadnought: return 110
        case .turret: return 6.5
        }
    }

    var flameColor: float3 {
        switch self {
        case .player: return float3(0.45, 0.75, 1.0)
        case .pirate: return float3(1.0, 0.45, 0.25)
        case .police: return float3(0.55, 0.7, 1.0)
        case .trader: return float3(1.0, 0.8, 0.5)
        case .dreadnought: return float3(1.0, 0.38, 0.18)
        case .turret: return float3(1.0, 0.38, 0.18)
        }
    }

    /// Size of the engine flames compared with a fighter's.
    var flameScale: Float {
        switch self {
        case .dreadnought: return 5.5
        case .trader: return 1.6
        default: return 1
        }
    }

    /// Armour boxes used for hits and collisions (empty: the ship is a sphere of `radius`).
    var hullBoxes: [HullBox] {
        switch self {
        case .dreadnought: return LeviathanGeometry.boxes
        default: return []
        }
    }
}

/// Le Léviathan, the pirate dreadnought: about 215 m from ram to nozzles.
enum LeviathanGeometry {
    static let boxes: [HullBox] = [
        HullBox(center: float3(0, 0, -5), half: float3(17, 11, 72)),        // spine
        HullBox(center: float3(0, -2, -92), half: float3(11, 8, 17)),       // ram
        HullBox(center: float3(0, 0, 84), half: float3(22, 14, 16)),        // engine block
        HullBox(center: float3(-22, -2, -12), half: float3(6, 8, 44)),      // sponsons
        HullBox(center: float3(22, -2, -12), half: float3(6, 8, 44)),
        HullBox(center: float3(0, 15, 12), half: float3(10, 5, 34)),        // superstructure
        HullBox(center: float3(0, 26, 36), half: float3(6, 7, 9)),          // bridge
    ]

    /// Turret sockets, in ship space.
    static let turrets: [float3] = [
        float3(0, 15.5, -56), float3(-22, 10.5, -34), float3(22, 10.5, -34), float3(0, 18.5, 80),
    ]

    /// Missile tubes under the ram.
    static let tubes: [float3] = [float3(-7, -8, -96), float3(7, -8, -96)]
}

enum AstralMeshFactory {
    static func make(gpu: GPU, batch: SpaceBatch) -> AstralMeshes {
        var m = AstralMeshes()
        func reg(_ label: String, _ build: (inout MeshBuilder) -> Void) -> Int {
            var b = MeshBuilder()
            build(&b)
            return batch.register(GPUMesh(gpu: gpu, builder: b, label: label))
        }
        m.player = reg("Alcyon", playerHull)
        m.playerGlass = reg("Verrière", playerGlass)
        m.pirate = reg("Écorcheur", pirateHull)
        m.police = reg("Vigile", policeHull)
        m.trader = reg("Cargo", traderHull)
        m.flame = reg("Flamme") { b in
            b.addCylinder(base: .zero, height: 1, r0: 1, r1: 0, segments: 12, color: float4(1, 1, 1, 0), caps: false, flat: false)
        }
        m.glowBall = reg("Lueur") { b in
            b.addIcosphere(center: .zero, radius: float3(1, 1, 1), subdivisions: 1, color: float4(1, 1, 1, 0))
        }
        m.station = reg("Station", stationHub)
        m.stationRing = reg("Anneau", stationRing)
        m.stationLights = reg("Balises", stationLights)
        m.vigie = reg("La Vigie", vigie)
        m.gate = reg("Porte", gate)
        m.gateField = reg("Champ") { b in
            let n = 64
            for i in 0..<n {
                let a0 = Float(i) / Float(n) * 2 * .pi, a1 = Float(i + 1) / Float(n) * 2 * .pi
                b.addTriangle(.zero, float3(cos(a0), sin(a0), 0), float3(cos(a1), sin(a1), 0), color: float4(1, 1, 1, 0))
            }
        }
        m.relic = reg("Épave ancienne", relic)
        m.relicGlow = reg("Veines", relicVeins)
        for v in 0..<6 {
            m.asteroids.append(reg("Astéroïde \(v)") { asteroid(&$0, variant: v) })
        }
        m.ore = reg("Minerai") { b in
            b.addIcosphere(center: .zero, radius: float3(1, 0.8, 0.9), subdivisions: 1, color: rgb(0x8A7A6A), jitter: 0.25, seed: 5)
        }
        m.crystal = reg("Cristal") { b in
            for k in 0..<4 {
                let a = Float(k) * 1.7
                b.transform = float4x4.rotationY(a) * float4x4.rotationX(0.4 + Float(k) * 0.2)
                b.addCylinder(base: .zero, height: 1.6, r0: 0.35, r1: 0, segments: 5, color: rgb(0x8AE8FF, emissive: 0.8))
            }
        }
        m.canister = reg("Conteneur") { b in
            b.addBox(center: .zero, size: float3(2.2, 2.2, 3.6), color: rgb(0x6A7078))
            b.addBox(center: .zero, size: float3(2.4, 0.4, 3.0), color: rgb(0xFFB040, emissive: 1.2))
        }
        m.leviathan = reg("Léviathan", leviathanHull)
        m.turret = reg("Tourelle", turretMesh)
        m.missile = reg("Missile", missileMesh)
        m.bubble = reg("Bulle") { b in
            b.addIcosphere(center: .zero, radius: float3(1, 1, 1), subdivisions: 3, color: float4(1, 1, 1, 0))
        }
        for v in 0..<4 {
            m.debris.append(reg("Débris \(v)") { debrisShard(&$0, variant: v) })
        }
        return m
    }

    // MARK: Ships

    static func playerHull(_ b: inout MeshBuilder) {
        let hull = rgb(0xD8DDE4), dark = rgb(0x3A424C), accent = rgb(0x2E6FD8), stripe = rgb(0xF2A23A)
        // Fuselage: tapered nose to a wide tail.
        let nose = float3(0, 0, -10), top = float3(0, 1.6, 2), bottom = float3(0, -1.2, 2)
        let lt = float3(-2.2, 0.4, 7.5), rt = float3(2.2, 0.4, 7.5), lb = float3(-2.0, -0.9, 7.5), rb = float3(2.0, -0.9, 7.5)
        let tail = float3(0, 1.2, 8.2)
        let c = float3(0, 0, 2)
        b.addTriangle(nose, top, lt, color: hull, inside: c)
        b.addTriangle(nose, rt, top, color: hull, inside: c)
        b.addTriangle(nose, lb, bottom, color: dark, inside: c)
        b.addTriangle(nose, bottom, rb, color: dark, inside: c)
        b.addTriangle(nose, lt, lb, color: hull, inside: c)
        b.addTriangle(nose, rb, rt, color: hull, inside: c)
        b.addTriangle(top, tail, lt, color: hull, inside: c)
        b.addTriangle(top, rt, tail, color: hull, inside: c)
        b.addTriangle(lt, tail, rt, color: dark, inside: c)
        b.addTriangle(lb, rb, bottom, color: dark, inside: c)
        b.addTriangle(lt, rt, rb, color: dark, inside: c)
        b.addTriangle(lt, rb, lb, color: dark, inside: c)
        // Swept wings with accent tips.
        for s: Float in [-1, 1] {
            let root0 = float3(1.6 * s, -0.2, -1), root1 = float3(2.0 * s, -0.2, 6.5)
            let tip0 = float3(8.0 * s, -0.6, 5.0), tip1 = float3(8.4 * s, -0.6, 7.2)
            b.addQuad(root0, tip0, tip1, root1, normal: float3(0, 1, 0), color: hull)
            b.addQuad(root0 + float3(0, -0.35, 0), tip0 + float3(0, -0.3, 0), tip1 + float3(0, -0.3, 0), root1 + float3(0, -0.35, 0),
                      normal: float3(0, -1, 0), color: dark)
            b.addBox(center: float3(8.2 * s, -0.4, 6.1), size: float3(0.6, 0.7, 2.6), color: accent)
            b.addBox(center: float3(4.6 * s, -0.4, -2.5), size: float3(0.4, 0.4, 4), color: dark)
            b.addBox(center: float3(4.0 * s, -0.25, 3.4), size: float3(3.2, 0.12, 0.5), color: stripe)
            // Engine nacelles.
            b.transform = float4x4(translation: float3(2.4 * s, 0.2, 9.0)) * float4x4.rotationX(.pi / 2)
            b.addCylinder(base: float3(0, -4, 0), height: 4, r0: 1.0, r1: 1.2, segments: 10, color: dark)
            b.addCylinder(base: float3(0, -0.2, 0), height: 0.4, r0: 1.25, r1: 0.9, segments: 10, color: rgb(0x1A1E22))
            b.transform = .identity
        }
        // Dorsal fin.
        b.addTriangle(float3(0, 1.4, 3), float3(0, 3.4, 7.6), float3(0, 1.2, 8), color: accent, inside: float3(1, 2, 6))
        b.addTriangle(float3(0, 1.4, 3), float3(0, 3.4, 7.6), float3(0, 1.2, 8), color: accent, inside: float3(-1, 2, 6))
    }

    static func playerGlass(_ b: inout MeshBuilder) {
        let glass = rgb(0x7FC4FF, emissive: 0.35)
        let c = float3(0, 0.6, -2)
        b.addTriangle(float3(0, 0.3, -6.5), float3(-0.9, 1.0, -1.5), float3(0, 1.75, -0.5), color: glass, inside: c)
        b.addTriangle(float3(0, 0.3, -6.5), float3(0, 1.75, -0.5), float3(0.9, 1.0, -1.5), color: glass, inside: c)
    }

    static func pirateHull(_ b: inout MeshBuilder) {
        let rust = rgb(0x7A3A26), dark = rgb(0x2A2420), red = rgb(0xC0302A), spike = rgb(0x9A8A7A)
        let c = float3(0, 0, 0)
        let nose = float3(0, -0.4, -11)
        let ring: [float3] = [float3(-2.6, 1.2, 1), float3(2.6, 1.2, 1), float3(3.0, -1.4, 1), float3(-3.0, -1.4, 1)]
        for i in 0..<4 {
            b.addTriangle(nose, ring[i], ring[(i + 1) % 4], color: i == 0 ? red : rust, inside: c)
        }
        let back: [float3] = ring.map { $0 * float3(0.8, 0.8, 1) + float3(0, 0, 7) }
        for i in 0..<4 {
            let j = (i + 1) % 4
            b.addQuad(ring[i], ring[j], back[j], back[i], normal: simd_normalize((ring[i] + ring[j]) * float3(1, 1, 0) + float3(0, 0.001, 0)), color: rust)
        }
        b.addQuad(back[0], back[1], back[2], back[3], normal: float3(0, 0, 1), color: dark)
        for s: Float in [-1, 1] {
            // Forward-swept blades.
            b.addTriangle(float3(2.6 * s, 0, 0), float3(9.5 * s, -1.2, -5.5), float3(3.0 * s, -0.6, 6), color: rust, inside: float3(2 * s, 3, 0))
            b.addTriangle(float3(2.6 * s, -0.3, 0), float3(9.5 * s, -1.5, -5.5), float3(3.0 * s, -0.9, 6), color: dark, inside: float3(2 * s, -3, 0))
            b.addBox(center: float3(3.6 * s, -0.4, 6.0), size: float3(1.4, 1.4, 3.4), color: dark)
            b.addCylinder(base: float3(9.5 * s, -1.3, -5.5), height: 2.2, r0: 0.35, r1: 0, segments: 5, color: spike)
        }
        b.addBox(center: float3(0, 0.4, 7.2), size: float3(2, 2, 2.4), color: dark)
        b.addCylinder(base: float3(0, 1.0, -2), height: 2.4, r0: 0.5, r1: 0.1, segments: 5, color: spike)
    }

    static func policeHull(_ b: inout MeshBuilder) {
        let white = rgb(0xE8ECF2), blue = rgb(0x2A4C9A), dark = rgb(0x2A3038), light = rgb(0x6AA8FF, emissive: 1.5)
        b.addBox(center: float3(0, 0, -1), size: float3(3.6, 2.4, 14), color: white, topColor: blue)
        b.addBox(center: float3(0, 0.6, -8.2), size: float3(2.4, 1.4, 2.4), color: white)
        b.addBox(center: float3(0, 1.5, -3), size: float3(2.0, 0.8, 3.0), color: rgb(0x80C0FF, emissive: 0.3))
        for s: Float in [-1, 1] {
            b.addBox(center: float3(5.0 * s, -0.3, 1.0), size: float3(6.0, 0.4, 6.5), color: white)
            b.addBox(center: float3(7.6 * s, -0.3, 1.0), size: float3(0.8, 0.8, 7.0), color: blue)
            b.addBox(center: float3(2.8 * s, 0, 6.5), size: float3(1.8, 1.8, 4.4), color: dark)
            b.addBox(center: float3(8.0 * s, -0.3, -2.4), size: float3(0.5, 0.5, 0.5), color: light)
            b.addBox(center: float3(3.4 * s, -0.8, -5.0), size: float3(0.4, 0.4, 3.0), color: dark)
        }
    }

    static func traderHull(_ b: inout MeshBuilder) {
        let hull = rgb(0x9AA0A8), dark = rgb(0x3A3E44), colors: [UInt32] = [0xC0502A, 0x2A7AB8, 0xD8B040, 0x4A9A5A, 0x8A5AB0, 0xC8C8C8]
        b.addBox(center: float3(0, 0.5, -20), size: float3(6, 5, 7), color: hull)
        b.addBox(center: float3(0, 2.6, -22.5), size: float3(4.5, 1.6, 2.2), color: rgb(0xA8D8FF, emissive: 0.4))
        b.addBox(center: float3(0, 0, 0), size: float3(1.6, 1.6, 38), color: dark)
        var k = 0
        for z in stride(from: Float(-12), through: 12, by: 6) {
            for (x, y) in [(Float(-2.4), Float(1.6)), (2.4, 1.6), (-2.4, -1.6), (2.4, -1.6)] {
                b.addBox(center: float3(x, y, z), size: float3(3.0, 3.0, 5.4), color: rgb(colors[k % colors.count]))
                k += 1
            }
        }
        b.addBox(center: float3(0, 0, 19), size: float3(9, 6, 4), color: hull)
        b.addBox(center: float3(0, 4.6, 19), size: float3(0.6, 3.2, 3.0), color: dark)
    }

    /// Le Léviathan: a rusted ram-prowed dreadnought, armour plates, a stepped tower and four great nozzles.
    static func leviathanHull(_ b: inout MeshBuilder) {
        let rust = rgb(0x5E3A2C), dark = rgb(0x231D1B), plate = rgb(0x3E302A), red = rgb(0xA8261E)
        let bone = rgb(0xA8988A), glow = rgb(0xFF3A1E, emissive: 2.2), amber = rgb(0xFFB060, emissive: 1.6)
        // Spine.
        b.addBox(center: float3(0, 0, -5), size: float3(34, 22, 144), color: rust, topColor: plate)
        // Ram: a wedge from the spine to a cutting edge.
        let tip = float3(0, -5, -116)
        let face: [float3] = [float3(-17, 11, -77), float3(17, 11, -77), float3(17, -11, -77), float3(-17, -11, -77)]
        let c = float3(0, 0, -90)
        for i in 0..<4 {
            b.addTriangle(tip, face[i], face[(i + 1) % 4], color: i == 0 ? plate : (i == 2 ? dark : rust), inside: c)
        }
        b.addBox(center: float3(0, -11.5, -96), size: float3(4, 1.2, 34), color: bone)
        // Missile tubes glowing under the ram.
        for t in LeviathanGeometry.tubes {
            b.addBox(center: t + float3(0, 0, 4), size: float3(4.2, 4.2, 10), color: dark)
            b.addBox(center: t, size: float3(3, 3, 0.6), color: glow)
        }
        // Armoured sponsons along the flanks, with a red war stripe.
        for s: Float in [-1, 1] {
            b.addBox(center: float3(22 * s, -2, -12), size: float3(12, 16, 88), color: plate, topColor: rust)
            b.addBox(center: float3(28.3 * s, 1, -12), size: float3(0.6, 3, 80), color: red)
            for k in 0..<6 {
                let z = Float(k) * 15 - 50
                b.addBox(center: float3(28.4 * s, -6, z), size: float3(0.8, 1.2, 1.2), color: amber)
            }
            // Slanted armour skirts.
            b.transform = float4x4(translation: float3(25 * s, -10, -12)) * float4x4.rotationZ(0.5 * s)
            b.addBox(center: .zero, size: float3(10, 1.6, 84), color: dark)
            b.transform = .identity
            // Broadside spikes.
            for k in 0..<4 {
                let z = Float(k) * 26 - 50
                b.transform = float4x4(translation: float3(28 * s, 3, z)) * float4x4.rotationZ(-1.2 * s)
                b.addCylinder(base: .zero, height: 9, r0: 1.4, r1: 0.1, segments: 5, color: bone)
                b.transform = .identity
            }
        }
        // Ribs across the deck.
        for k in 0..<7 {
            let z = Float(k) * 18 - 70
            b.addBox(center: float3(0, 11.6, z), size: float3(36, 1.8, 3), color: dark)
        }
        // Stepped superstructure and the bridge tower.
        b.addBox(center: float3(0, 15, 12), size: float3(20, 10, 68), color: plate, topColor: rust)
        b.addBox(center: float3(0, 22, 30), size: float3(15, 6, 28), color: rust)
        b.addBox(center: float3(0, 26, 36), size: float3(12, 14, 18), color: plate, topColor: dark)
        b.addBox(center: float3(0, 29, 26.8), size: float3(10, 1.8, 0.6), color: amber)
        b.addBox(center: float3(0, 25, 26.8), size: float3(8, 1.2, 0.6), color: amber)
        b.addCylinder(base: float3(0, 33, 40), height: 22, r0: 1.2, r1: 0.2, segments: 6, color: bone)
        b.addCylinder(base: float3(4, 33, 42), height: 12, r0: 0.8, r1: 0.1, segments: 6, color: bone)
        b.addBox(center: float3(0, 55.5, 40), size: float3(1.6, 1.6, 1.6), color: glow)
        // Turret sockets.
        for t in LeviathanGeometry.turrets {
            b.addCylinder(base: t - float3(0, 4.5, 0), height: 2.5, r0: 6.5, r1: 5.5, segments: 12, color: dark)
        }
        // Engine block and four great nozzles.
        b.addBox(center: float3(0, 0, 84), size: float3(44, 28, 32), color: plate, topColor: rust)
        b.addBox(center: float3(0, 14.5, 84), size: float3(46, 1.2, 30), color: red)
        for e in ShipRole.dreadnought.engines {
            b.transform = float4x4(translation: e) * float4x4.rotationX(.pi / 2)
            b.addCylinder(base: float3(0, -8, 0), height: 8, r0: 5.2, r1: 6.4, segments: 14, color: dark)
            b.addCylinder(base: float3(0, -0.6, 0), height: 0.8, r0: 6.6, r1: 4.6, segments: 14, color: rgb(0x120E0C))
            b.transform = .identity
        }
        // Dorsal blade on the engine block.
        b.addTriangle(float3(0, 14, 70), float3(0, 34, 96), float3(0, 14, 100), color: red, inside: float3(2, 20, 88))
        b.addTriangle(float3(0, 14, 70), float3(0, 34, 96), float3(0, 14, 100), color: red, inside: float3(-2, 20, 88))
        // Hangar mouth under the hull.
        b.addBox(center: float3(0, -11.4, -30), size: float3(16, 0.6, 26), color: glow)
    }

    /// A twin-barrelled ball turret (barrels along -Z).
    static func turretMesh(_ b: inout MeshBuilder) {
        let hull = rgb(0x4A3A32), dark = rgb(0x1E1A18), eye = rgb(0xFF2A1A, emissive: 2.4)
        b.addIcosphere(center: .zero, radius: float3(4.6, 3.6, 4.6), subdivisions: 1, color: hull, colorVariation: 0.06)
        b.addBox(center: float3(0, -2.6, 0), size: float3(7, 1.6, 7), color: dark)
        for s: Float in [-1, 1] {
            b.transform = float4x4(translation: float3(1.1 * s, 0.4, -2)) * float4x4.rotationX(-.pi / 2)
            b.addCylinder(base: .zero, height: 6.5, r0: 0.55, r1: 0.45, segments: 8, color: dark)
            b.transform = .identity
        }
        b.addBox(center: float3(0, 1.4, -4.1), size: float3(1.6, 0.7, 0.5), color: eye)
    }

    /// A missile: slim body along -Z, cruciform fins, a red seeker band.
    static func missileMesh(_ b: inout MeshBuilder) {
        let body = rgb(0xD8D4CC), dark = rgb(0x3A3634), band = rgb(0xFF4030, emissive: 1.4)
        b.transform = float4x4.rotationX(-.pi / 2)
        b.addCylinder(base: float3(0, -2.2, 0), height: 3.6, r0: 0.32, r1: 0.32, segments: 8, color: body)
        b.addCylinder(base: float3(0, 1.4, 0), height: 1.1, r0: 0.32, r1: 0.02, segments: 8, color: dark)
        b.addCylinder(base: float3(0, 0.9, 0), height: 0.3, r0: 0.34, r1: 0.34, segments: 8, color: band)
        b.transform = .identity
        for k in 0..<4 {
            let a = Float(k) * .pi / 2
            b.transform = float4x4.rotationZ(a)
            b.addTriangle(float3(0.3, 0, 1.0), float3(1.1, 0, 2.2), float3(0.3, 0, 2.2), color: dark, inside: float3(0.4, 0.3, 1.8))
            b.addTriangle(float3(0.3, 0, 1.0), float3(1.1, 0, 2.2), float3(0.3, 0, 2.2), color: dark, inside: float3(0.4, -0.3, 1.8))
            b.transform = .identity
        }
    }

    /// A torn hull plate with a glowing edge, for explosions.
    static func debrisShard(_ b: inout MeshBuilder, variant v: Int) {
        var rng = SeededRandom(seed: UInt64(400 + v * 37))
        let metal = rgb(0x7A706A), dark = rgb(0x2E2826), hot = rgb(0xFF6A24, emissive: 1.8)
        let w = rng.float(1.6, 3.0), h = rng.float(1.2, 2.4)
        b.addBox(center: .zero, size: float3(w, 0.25, h), color: metal, topColor: dark)
        b.transform = float4x4(translation: float3(w * 0.5, 0, 0)) * float4x4.rotationZ(rng.float(0.4, 1.1))
        b.addBox(center: float3(w * 0.3, 0, 0), size: float3(w * 0.6, 0.22, h * 0.8), color: dark)
        b.transform = .identity
        b.addBox(center: float3(-w * 0.25, 0.3, h * 0.15), size: float3(0.3, 0.3, h * 1.3), color: metal)
        b.addBox(center: float3(-w * 0.5, 0, 0), size: float3(0.14, 0.3, h * 0.9), color: hot)
        if v % 2 == 1 {
            b.addTriangle(float3(0, 0.1, h * 0.5), float3(w * 0.4, 0.1, h * 0.5 + 1.2), float3(-w * 0.3, 0.1, h * 0.5), color: metal,
                          inside: float3(0, -1, h * 0.4))
        }
    }

    // MARK: Stations

    /// Central hub: a long cylinder along +Y (the docking bay is at +Y), with modules and solar wings.
    static func stationHub(_ b: inout MeshBuilder) {
        let g = StationGeometry.self
        let hull = rgb(0xC8CCD2), dark = rgb(0x4A5058), panel = rgb(0x2A3A5A), gold = rgb(0xC8A050)
        b.addCylinder(base: float3(0, -g.hubHalfLength, 0), height: g.hubHalfLength * 2, r0: g.hubRadius, r1: g.hubRadius,
                      segments: 16, color: hull, caps: true)
        // Docking bay: a dark mouth with a lit frame.
        b.addCylinder(base: float3(0, g.hubHalfLength, 0), height: 40, r0: g.hubRadius, r1: g.hubRadius * 0.82, segments: 16, color: hull, caps: false)
        b.addBox(center: float3(0, g.hubHalfLength + 36, 0), size: float3(110, 6, 70), color: rgb(0x0A0C10))
        // Spokes to the ring.
        for i in 0..<4 {
            let a = Float(i) / 4 * 2 * .pi + .pi / 4
            b.transform = float4x4.rotationY(a)
            b.addBox(center: float3((g.ringRadius + g.hubRadius) * 0.5, 0, 0), size: float3(g.ringRadius - g.hubRadius, 26, 26), color: dark)
            b.transform = .identity
        }
        // Modules along the spine.
        for (y, r) in [(Float(-150), Float(130)), (-40, 120), (110, 115)] {
            b.addCylinder(base: float3(0, y - 22, 0), height: 44, r0: r, r1: r, segments: 12, color: dark, topColor: hull)
        }
        // Solar wings on the far end.
        for s: Float in [-1, 1] {
            b.addBox(center: float3(0, -g.hubHalfLength - 30, 0), size: float3(30, 60, 30), color: dark)
            b.addBox(center: float3(s * 260, -g.hubHalfLength - 40, 0), size: float3(420, 4, 120), color: panel)
            b.addBox(center: float3(s * 260, -g.hubHalfLength - 40, 0), size: float3(430, 2, 6), color: gold)
        }
        // Antennas.
        b.addCylinder(base: float3(0, -g.hubHalfLength - 60, 0), height: 160, r0: 4, r1: 1, segments: 6, color: hull)
    }

    /// Habitation ring (torus approximated by box segments) in the XZ plane; it spins around Y.
    static func stationRing(_ b: inout MeshBuilder) {
        let g = StationGeometry.self
        let hull = rgb(0xD0D4DA), window = rgb(0xFFD9A0, emissive: 1.4), dark = rgb(0x5A6068)
        let n = 48
        for i in 0..<n {
            let a = Float(i) / Float(n) * 2 * .pi
            b.transform = float4x4.rotationY(a)
            let segLen = 2 * .pi * g.ringRadius / Float(n) * 1.04
            b.addBox(center: float3(g.ringRadius, 0, 0), size: float3(g.ringTube * 2, g.ringTube * 1.6, segLen), color: hull, topColor: dark)
            if i % 2 == 0 {
                b.addBox(center: float3(g.ringRadius + g.ringTube + 0.5, 0, 0), size: float3(1, 8, segLen * 0.6), color: window)
            }
            b.transform = .identity
        }
    }

    /// Navigation lights (drawn as glows).
    static func stationLights(_ b: inout MeshBuilder) {
        let g = StationGeometry.self
        for i in 0..<8 {
            let a = Float(i) / 8 * 2 * .pi
            b.addIcosphere(center: float3(cos(a) * (g.hubRadius * 1.15), g.hubHalfLength + 42, sin(a) * (g.hubRadius * 1.15)),
                           radius: float3(6, 6, 6), color: float4(1, 1, 1, 0))
        }
        b.addIcosphere(center: float3(0, -g.hubHalfLength - 220, 0), radius: float3(9, 9, 9), color: float4(1, 1, 1, 0))
    }

    /// La Vigie: an ancient observatory, a dark spindle held inside three golden hoops.
    static func vigie(_ b: inout MeshBuilder) {
        let black = rgb(0x18161C), gold = rgb(0xC8A060), glow = rgb(0xFFD9A0, emissive: 2)
        b.addCylinder(base: float3(0, -600, 0), height: 600, r0: 0, r1: 140, segments: 9, color: black)
        b.addCylinder(base: float3(0, 0, 0), height: 900, r0: 140, r1: 0, segments: 9, color: black)
        for k in 0..<3 {
            let tilt = Float(k) * .pi / 3
            let n = 40
            for i in 0..<n {
                let a = Float(i) / Float(n) * 2 * .pi
                b.transform = float4x4.rotationX(tilt) * float4x4.rotationY(a)
                b.addBox(center: float3(700, 0, 0), size: float3(30, 50, 2 * .pi * 700 / Float(n) * 1.05), color: gold)
                if i % 5 == 0 { b.addBox(center: float3(716, 0, 0), size: float3(4, 20, 30), color: glow) }
                b.transform = .identity
            }
        }
        b.addIcosphere(center: float3(0, 920, 0), radius: float3(40, 40, 40), subdivisions: 1, color: glow)
    }

    /// Jump gate ring in the local XY plane (normal along Z), with four pylons.
    static func gate(_ b: inout MeshBuilder) {
        let r = GateGeometry.radius, t = GateGeometry.tube
        let metal = rgb(0x7A808A), dark = rgb(0x30343A), light = rgb(0x8AD8FF, emissive: 1.6)
        let n = 40
        for i in 0..<n {
            let a = Float(i) / Float(n) * 2 * .pi
            b.transform = float4x4.rotationZ(a)
            let seg = 2 * .pi * r / Float(n) * 1.05
            b.addBox(center: float3(r, 0, 0), size: float3(t * 2, seg, t * 2.4), color: i % 5 == 0 ? dark : metal)
            if i % 2 == 0 { b.addBox(center: float3(r - t - 0.5, 0, 0), size: float3(1, seg * 0.5, t), color: light) }
            b.transform = .identity
        }
        for k in 0..<4 {
            let a = Float(k) / 4 * 2 * .pi + .pi / 4
            b.transform = float4x4.rotationZ(a)
            b.addBox(center: float3(r + t * 2.4, 0, 0), size: float3(t * 3, t * 3, t * 5), color: dark)
            b.addBox(center: float3(r + t * 4.2, 0, 0), size: float3(6, 6, 6), color: light)
            b.transform = .identity
        }
    }

    /// An ancient hull: ribbed, organic, no seams (local length along -Z).
    static func relic(_ b: inout MeshBuilder) {
        let shell = rgb(0x3A3640), rib = rgb(0x6A6070)
        b.addIcosphere(center: .zero, radius: float3(60, 34, 220), subdivisions: 2, color: shell, jitter: 0.05, seed: 77,
                       colorVariation: 0.08)
        for i in 0..<9 {
            let z = Float(i - 4) * 44
            let k = 1 - abs(z) / 240
            b.transform = float4x4(translation: float3(0, 0, z)) * float4x4.rotationX(.pi / 2)
            b.addCylinder(base: float3(0, -6, 0), height: 12, r0: 66 * k + 6, r1: 66 * k + 6, segments: 14, color: rib, caps: false)
            b.transform = .identity
        }
        // A broken fin.
        b.addTriangle(float3(0, 30, 40), float3(0, 140, 150), float3(0, 26, 170), color: rib, inside: float3(10, 60, 120))
        b.addTriangle(float3(0, 30, 40), float3(0, 140, 150), float3(0, 26, 170), color: rib, inside: float3(-10, 60, 120))
    }

    static func relicVeins(_ b: inout MeshBuilder) {
        for i in 0..<14 {
            let z = Float(i) * 30 - 200
            let a = Float(i) * 0.9
            b.addBox(center: float3(cos(a) * 52, sin(a) * 30, z), size: float3(4, 4, 24), color: float4(1, 1, 1, 0))
        }
    }

    // MARK: Rocks

    static func asteroid(_ b: inout MeshBuilder, variant v: Int) {
        let palettes: [UInt32] = [0x6E655C, 0x5A5450, 0x7A6A58, 0x4E4A48, 0x857868, 0x605850]
        let stretch: [float3] = [float3(1, 0.8, 0.9), float3(1.2, 0.7, 0.8), float3(0.9, 0.9, 1.1),
                                 float3(1.3, 0.6, 0.7), float3(1, 1, 0.75), float3(0.8, 0.7, 1.25)]
        b.addIcosphere(center: .zero, radius: stretch[v], subdivisions: 2, color: rgb(palettes[v]), jitter: 0.22,
                       seed: UInt32(31 + v * 17), colorVariation: 0.12, bottomDarken: 0.15)
        var rng = SeededRandom(seed: UInt64(v * 101 + 3))
        for _ in 0..<3 {
            let dir = simd_normalize(float3(rng.float(-1, 1), rng.float(-1, 1), rng.float(-1, 1)) + float3(0.01, 0, 0))
            let s = rng.float(0.3, 0.55)
            b.addIcosphere(center: dir * stretch[v] * 0.75, radius: float3(s, s * 0.8, s), subdivisions: 1,
                           color: rgb(palettes[(v + 2) % 6]), jitter: 0.25, seed: UInt32(rng.int(9999)), colorVariation: 0.1)
        }
    }
}
