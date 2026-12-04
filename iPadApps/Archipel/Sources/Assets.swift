import simd

/// Indices of the static prop kinds of Archipel (same order as `ArchipelAssets.makeKinds`).
enum K {
    static let pine = 0, oak = 1, palm = 2, birch = 3, acacia = 4
    static let bush = 5, fern = 6, flowers = 7, rock = 8, boulder = 9
    static let stack = 10, log = 11, reeds = 12, mushroom = 13
    static let house = 14, stoneHouse = 15, windmill = 16, stall = 17, barrel = 18
    static let crate = 19, lamp = 20, fence = 21, dock = 22
    static let ruinWall = 23, ruinColumn = 24, ruinArch = 25, shrine = 26, well = 27, hut = 28
    static let count = 29
}

/// Procedural low-poly meshes of the archipelago.
enum ArchipelAssets {
    static func makeKinds(gpu: GPU) -> [PropKind] {
        func mesh(_ name: String, _ build: (inout MeshBuilder) -> Void) -> GPUMesh {
            var b = MeshBuilder()
            build(&b)
            return GPUMesh(gpu: gpu, builder: b, label: name)
        }
        var kinds: [PropKind] = []
        func add(_ name: String, _ lods: [(inout MeshBuilder) -> Void], _ distances: [Float],
                 shadow: Bool = true, shape: PropShape = .none, height: Float = 2) {
            let meshes = lods.enumerated().map { i, f in mesh("\(name) LOD\(i)", f) }
            kinds.append(PropKind(name: name, meshes: meshes, distances: distances, castsShadow: shadow, shape: shape, height: height))
        }
        add("Pin", [{ pine(&$0, detail: 2) }, { pine(&$0, detail: 1) }, { pine(&$0, detail: 0) }], [110, 520, 2600],
            shape: .cylinder(radius: 0.4), height: 14)
        add("Chêne", [{ oak(&$0, detail: 2) }, { oak(&$0, detail: 1) }, { oak(&$0, detail: 0) }], [110, 520, 2600],
            shape: .cylinder(radius: 0.5), height: 10)
        add("Palmier", [{ palm(&$0, detail: 1) }, { palm(&$0, detail: 0) }], [140, 1800],
            shape: .cylinder(radius: 0.3), height: 9)
        add("Bouleau", [{ birch(&$0, detail: 1) }, { birch(&$0, detail: 0) }], [120, 1800],
            shape: .cylinder(radius: 0.25), height: 11)
        add("Acacia", [{ acacia(&$0, detail: 1) }, { acacia(&$0, detail: 0) }], [140, 2200],
            shape: .cylinder(radius: 0.35), height: 8)
        add("Buisson", [{ bush(&$0, detail: 1) }, { bush(&$0, detail: 0) }], [70, 260], height: 1.5)
        add("Fougère", [{ fern(&$0) }], [55], shadow: false, height: 1)
        add("Fleurs", [{ flowers(&$0) }], [60], shadow: false, height: 0.6)
        add("Rocher", [{ rock(&$0, detail: 1, seed: 3) }, { rock(&$0, detail: 0, seed: 3) }], [90, 420], height: 1.2)
        add("Bloc", [{ boulder(&$0, detail: 2) }, { boulder(&$0, detail: 1) }], [260, 2200],
            shape: .cylinder(radius: 2.6), height: 4)
        add("Aiguille", [{ seaStack(&$0, detail: 2) }, { seaStack(&$0, detail: 1) }], [900, 6000],
            shape: .cylinder(radius: 8), height: 40)
        add("Tronc", [{ log(&$0) }], [140], height: 1)
        add("Roseaux", [{ reeds(&$0) }], [60], shadow: false, height: 1.5)
        add("Champignons", [{ mushrooms(&$0) }], [35], shadow: false, height: 0.3)
        add("Maison", [{ house(&$0, detail: 1) }, { house(&$0, detail: 0) }], [260, 2600],
            shape: .box(halfX: 3.1, halfZ: 2.6), height: 7)
        add("Maison de pierre", [{ stoneHouse(&$0, detail: 1) }, { stoneHouse(&$0, detail: 0) }], [260, 2600],
            shape: .box(halfX: 2.6, halfZ: 2.6), height: 10)
        add("Moulin", [{ windmill(&$0, detail: 1) }, { windmill(&$0, detail: 0) }], [400, 3000],
            shape: .cylinder(radius: 2.8), height: 12)
        add("Étal", [{ stall(&$0) }], [160], shape: .box(halfX: 1.4, halfZ: 0.9), height: 2.5)
        add("Tonneau", [{ barrel(&$0) }], [90], shape: .cylinder(radius: 0.4), height: 1)
        add("Caisse", [{ crate(&$0) }], [90], shape: .box(halfX: 0.4, halfZ: 0.4), height: 0.8)
        add("Lanterne", [{ lamp(&$0) }], [220], shape: .cylinder(radius: 0.12), height: 3)
        add("Clôture", [{ fence(&$0) }], [120], height: 1.1)
        add("Ponton", [{ dock(&$0) }], [400], height: 1)
        add("Mur en ruine", [{ ruinWall(&$0, detail: 1) }, { ruinWall(&$0, detail: 0) }], [220, 1600],
            shape: .box(halfX: 3, halfZ: 0.45), height: 4)
        add("Colonne", [{ ruinColumn(&$0) }], [300], shape: .cylinder(radius: 0.6), height: 6)
        add("Arche", [{ ruinArch(&$0) }], [500], shape: .none, height: 7)
        add("Sanctuaire", [{ shrine(&$0) }], [700], shape: .none, height: 3)
        add("Puits", [{ well(&$0) }], [160], shape: .cylinder(radius: 1), height: 2.5)
        add("Cabane", [{ hut(&$0) }], [300], shape: .box(halfX: 2, halfZ: 1.8), height: 4)
        precondition(kinds.count == K.count)
        return kinds
    }

    // MARK: Vegetation

    static let leafDark = rgb(0x2F5A22), leaf = rgb(0x4C8A2E), leafLight = rgb(0x79A83E)
    static let bark = rgb(0x5A4030), barkDark = rgb(0x3E2C20)
    static let stone = rgb(0x8E8A80), stoneDark = rgb(0x67635C), moss = rgb(0x5D7A3A)

    static func pine(_ b: inout MeshBuilder, detail: Int) {
        let seg = [4, 6, 7][detail]
        if detail > 0 { b.addCylinder(base: .zero, height: 3, r0: 0.38, r1: 0.18, segments: 5, color: barkDark, caps: false) }
        let layers = [1, 3, 4][detail]
        for i in 0..<layers {
            let t = Float(i) / Float(max(layers - 1, 1))
            let y: Float = layers == 1 ? 1.2 : 2.2 + t * 7.2
            let r: Float = layers == 1 ? 3.0 : 3.2 - t * 1.9
            let h: Float = layers == 1 ? 12 : 4.6 - t * 1.0
            let col = mixColor(rgb(0x234A26), rgb(0x3D6E35), t)
            b.addCylinder(base: float3(0, y, 0), height: h, r0: r, r1: 0, segments: seg, color: scaleColor(col, 0.85),
                          topColor: col, caps: true, twist: Float(i) * 0.6)
        }
    }

    static func oak(_ b: inout MeshBuilder, detail: Int) {
        b.addCylinder(base: .zero, height: 4, r0: 0.5, r1: 0.32, segments: detail == 0 ? 4 : 6, color: bark, caps: false)
        if detail == 0 {
            b.addIcosphere(center: float3(0, 6, 0), radius: float3(3.6, 3.0, 3.6), subdivisions: 0, color: leaf, bottomDarken: 0.4)
            return
        }
        if detail == 2 {
            b.transform = float4x4(translation: float3(0, 3.2, 0)) * .rotationZ(0.7)
            b.addCylinder(base: .zero, height: 2.4, r0: 0.22, r1: 0.12, segments: 5, color: bark, caps: false)
            b.transform = float4x4(translation: float3(0, 3.5, 0)) * .rotationZ(-0.6) * .rotationY(1.3)
            b.addCylinder(base: .zero, height: 2.2, r0: 0.2, r1: 0.1, segments: 5, color: bark, caps: false)
            b.transform = .identity
        }
        let bigBlobs: [(float3, Float)] = [(float3(0, 6.4, 0), 2.9), (float3(1.9, 5.4, 0.6), 2.1), (float3(-1.8, 5.6, -0.4), 2.2),
                                           (float3(0.3, 5.2, 1.9), 2.0), (float3(-0.4, 5.0, -1.9), 2.0), (float3(0.5, 7.6, -0.3), 1.8)]
        let smallBlobs: [(float3, Float)] = [(float3(0, 6.2, 0), 3.0), (float3(1.6, 5.2, 0.8), 2.2), (float3(-1.5, 5.3, -0.7), 2.2)]
        let blobs = detail == 2 ? bigBlobs : smallBlobs
        for (i, (c, r)) in blobs.enumerated() {
            let col = i % 2 == 0 ? leaf : mixColor(leaf, leafLight, 0.5)
            b.addIcosphere(center: c, radius: float3(r, r * 0.85, r), subdivisions: 1, color: col,
                           jitter: 0.12, seed: UInt32(7 + i), colorVariation: 0.08, bottomDarken: 0.45)
        }
    }

    static func palm(_ b: inout MeshBuilder, detail: Int) {
        let segs = detail == 0 ? 3 : 6
        let height: Float = 7.5
        var top = float3.zero
        for i in 0..<segs {
            let t0 = Float(i) / Float(segs), t1 = Float(i + 1) / Float(segs)
            let p0 = float3(1.6 * t0 * t0, height * t0, 0), p1 = float3(1.6 * t1 * t1, height * t1, 0)
            let d = p1 - p0
            let ang = atan2(d.x, d.y)
            b.transform = float4x4(translation: p0) * .rotationZ(-ang)
            b.addCylinder(base: .zero, height: simd_length(d) + 0.05, r0: 0.28 - t0 * 0.1, r1: 0.26 - t1 * 0.1,
                          segments: 5, color: i % 2 == 0 ? rgb(0x8A6E4E) : rgb(0x7A5E40), caps: false)
            top = p1
        }
        b.transform = .identity
        let fronds = detail == 0 ? 5 : 9
        for i in 0..<fronds {
            let a = Float(i) / Float(fronds) * 2 * .pi + 0.3
            let dir = float3(cos(a), 0, sin(a))
            let side = float3(-dir.z, 0, dir.x)
            let len: Float = 3.6
            let mid = top + dir * len * 0.5 + float3(0, 0.5, 0)
            let tip = top + dir * len + float3(0, -1.3, 0)
            let col = i % 2 == 0 ? rgb(0x4E8A2A) : rgb(0x3E7424)
            let below = top + float3(0, -3, 0)
            b.addTriangle(top, mid + side * 0.7, mid, color: col, inside: below)
            b.addTriangle(top, mid, mid - side * 0.7, color: col, inside: below)
            b.addTriangle(mid + side * 0.7, tip, mid, color: scaleColor(col, 1.1), inside: below)
            b.addTriangle(mid, tip, mid - side * 0.7, color: scaleColor(col, 1.1), inside: below)
        }
        if detail > 0 {
            for i in 0..<3 {
                let a = Float(i) * 2.1
                b.addIcosphere(center: top + float3(cos(a) * 0.3, -0.35, sin(a) * 0.3), radius: float3(repeating: 0.2),
                               subdivisions: 0, color: rgb(0x5A4020))
            }
        }
    }

    static func birch(_ b: inout MeshBuilder, detail: Int) {
        let white = rgb(0xE6E2D6), black = rgb(0x2E2A26)
        let parts = detail == 0 ? 1 : 5
        for i in 0..<parts {
            let h0 = Float(i) * 7 / Float(parts)
            b.addCylinder(base: float3(0, h0, 0), height: 7 / Float(parts), r0: 0.22 - Float(i) * 0.02, r1: 0.2 - Float(i) * 0.02,
                          segments: 5, color: i % 2 == 1 ? mixColor(white, black, 0.3) : white, caps: false)
        }
        let canopyCol = rgb(0x8DB04A)
        let lowBlobs: [(float3, Float)] = [(float3(0, 7.5, 0), 2.2)]
        let highBlobs: [(float3, Float)] = [(float3(0, 8.4, 0), 1.6), (float3(0.9, 7.0, 0.3), 1.5), (float3(-0.8, 6.4, -0.3), 1.5), (float3(0.2, 5.4, 0.6), 1.2)]
        let blobs = detail == 0 ? lowBlobs : highBlobs
        for (i, (c, r)) in blobs.enumerated() {
            b.addIcosphere(center: c, radius: float3(r * 0.9, r * 1.2, r * 0.9), subdivisions: detail == 0 ? 0 : 1, color: canopyCol,
                           jitter: 0.12, seed: UInt32(20 + i), colorVariation: 0.1, bottomDarken: 0.4)
        }
    }

    static func acacia(_ b: inout MeshBuilder, detail: Int) {
        b.addCylinder(base: .zero, height: 3.5, r0: 0.35, r1: 0.22, segments: 5, color: rgb(0x6B5038), caps: false)
        if detail > 0 {
            for (i, a) in [0.0, 2.2, 4.2].enumerated() {
                let ang = Float(a)
                b.transform = float4x4(translation: float3(0, 3.2, 0)) * .rotationY(ang) * .rotationZ(0.75)
                b.addCylinder(base: .zero, height: 2.2 + Float(i) * 0.2, r0: 0.16, r1: 0.08, segments: 4, color: rgb(0x6B5038), caps: false)
            }
            b.transform = .identity
        }
        let col = rgb(0x6E8A34)
        b.addCylinder(base: float3(0, 4.9, 0), height: 0.9, r0: 4.2, r1: 3.6, segments: detail == 0 ? 6 : 9, color: scaleColor(col, 0.7), topColor: col)
        if detail > 0 {
            b.addCylinder(base: float3(1.2, 5.6, 0.6), height: 0.6, r0: 2.4, r1: 1.8, segments: 7, color: scaleColor(col, 0.8), topColor: scaleColor(col, 1.1))
        }
    }

    static func bush(_ b: inout MeshBuilder, detail: Int) {
        if detail == 0 {
            b.addIcosphere(center: float3(0, 0.6, 0), radius: float3(1.2, 0.85, 1.2), subdivisions: 0, color: leaf, bottomDarken: 0.4)
            return
        }
        let blobs: [(float3, Float)] = [(float3(0, 0.65, 0), 0.9), (float3(0.7, 0.45, 0.2), 0.65), (float3(-0.6, 0.45, -0.3), 0.7), (float3(0.1, 0.4, 0.7), 0.6)]
        for (i, (c, r)) in blobs.enumerated() {
            b.addIcosphere(center: c, radius: float3(r, r * 0.85, r), subdivisions: 1, color: i == 0 ? leaf : leafDark,
                           jitter: 0.15, seed: UInt32(40 + i), colorVariation: 0.1, bottomDarken: 0.5)
        }
        // A few berries.
        for i in 0..<4 {
            let a = Float(i) * 1.7
            b.addIcosphere(center: float3(cos(a) * 0.8, 0.7 + Float(i % 2) * 0.2, sin(a) * 0.8), radius: float3(repeating: 0.07),
                           subdivisions: 0, color: rgb(0xB0263A))
        }
    }

    static func fern(_ b: inout MeshBuilder) {
        let col = rgb(0x3F7A2C)
        for i in 0..<7 {
            let a = Float(i) / 7 * 2 * .pi
            let dir = float3(cos(a), 0, sin(a))
            let side = float3(-dir.z, 0, dir.x)
            let tip = dir * 1.0 + float3(0, 0.35, 0)
            let mid = dir * 0.5 + float3(0, 0.55, 0)
            let below = float3(0, -2, 0)
            b.addTriangle(.zero, mid + side * 0.2, mid, color: scaleColor(col, 0.8), inside: below)
            b.addTriangle(.zero, mid, mid - side * 0.2, color: scaleColor(col, 0.8), inside: below)
            b.addTriangle(mid + side * 0.2, tip, mid - side * 0.2, color: col, inside: below)
        }
    }

    static func flowers(_ b: inout MeshBuilder) {
        let petals = [rgb(0xE8C33A), rgb(0xE85A7A), rgb(0xF2F0EA), rgb(0x8A6AD8), rgb(0xE8823A)]
        var rng = SeededRandom(seed: 91)
        for i in 0..<9 {
            let p = float3(rng.float(-0.5, 0.5), 0, rng.float(-0.5, 0.5))
            let h = rng.float(0.25, 0.5)
            b.addCylinder(base: p, height: h, r0: 0.012, r1: 0.01, segments: 3, color: rgb(0x4A7A2C), caps: false)
            b.addIcosphere(center: p + float3(0, h, 0), radius: float3(0.07, 0.04, 0.07), subdivisions: 0,
                           color: petals[i % petals.count])
        }
        fern(&b)
    }

    // MARK: Rocks

    static func rock(_ b: inout MeshBuilder, detail: Int, seed: UInt32) {
        b.addIcosphere(center: float3(0, 0.25, 0), radius: float3(1, 0.65, 0.85), subdivisions: detail, color: stone,
                       jitter: 0.28, seed: seed, colorVariation: 0.12, bottomDarken: 0.3)
    }

    static func boulder(_ b: inout MeshBuilder, detail: Int) {
        b.addIcosphere(center: float3(0, 1.2, 0), radius: float3(3, 2.2, 2.6), subdivisions: detail, color: stone,
                       jitter: 0.22, seed: 11, colorVariation: 0.1, bottomDarken: 0.35)
        if detail > 1 {
            b.addIcosphere(center: float3(0.3, 3.0, 0.2), radius: float3(2.1, 0.5, 1.8), subdivisions: 1, color: moss,
                           jitter: 0.25, seed: 12, colorVariation: 0.1)
        }
    }

    static func seaStack(_ b: inout MeshBuilder, detail: Int) {
        b.addIcosphere(center: float3(0, 10, 0), radius: float3(8, 26, 7), subdivisions: detail, color: rgb(0x9A8E7C),
                       jitter: 0.18, seed: 31, colorVariation: 0.1, bottomDarken: 0.45)
        b.addIcosphere(center: float3(1.5, 33, 0.5), radius: float3(5.5, 2.5, 5), subdivisions: 1, color: rgb(0x5E8A3A),
                       jitter: 0.2, seed: 32, colorVariation: 0.1)
    }

    static func log(_ b: inout MeshBuilder) {
        b.transform = float4x4(translation: float3(-2, 0.35, 0)) * .rotationZ(-.pi / 2)
        b.addCylinder(base: .zero, height: 4, r0: 0.35, r1: 0.3, segments: 6, color: rgb(0x6A5644), topColor: rgb(0xB89A70))
        b.transform = .identity
        b.addIcosphere(center: float3(0.5, 0.7, 0), radius: float3(0.6, 0.15, 0.3), subdivisions: 0, color: moss)
    }

    static func reeds(_ b: inout MeshBuilder) {
        var rng = SeededRandom(seed: 77)
        for _ in 0..<12 {
            let p = float3(rng.float(-0.6, 0.6), 0, rng.float(-0.6, 0.6))
            let h = rng.float(0.9, 1.6)
            b.addCylinder(base: p, height: h, r0: 0.025, r1: 0.005, segments: 3, color: rgb(0x7A8A3A), caps: false)
            if rng.chance(0.4) {
                b.addCylinder(base: p + float3(0, h * 0.75, 0), height: 0.18, r0: 0.04, r1: 0.04, segments: 4, color: rgb(0x5A3E26))
            }
        }
    }

    static func mushrooms(_ b: inout MeshBuilder) {
        for (i, p) in [float3(0, 0, 0), float3(0.25, 0, 0.1), float3(-0.15, 0, 0.2)].enumerated() {
            let s: Float = i == 0 ? 1 : 0.7
            b.addCylinder(base: p, height: 0.16 * s, r0: 0.03 * s, r1: 0.025 * s, segments: 5, color: rgb(0xEDE3D0), caps: false)
            b.addCylinder(base: p + float3(0, 0.14 * s, 0), height: 0.08 * s, r0: 0.11 * s, r1: 0.02 * s, segments: 7,
                          color: rgb(0xC0322A))
        }
    }

    // MARK: Village

    static func house(_ b: inout MeshBuilder, detail: Int) {
        let wall = rgb(0xEDE4D0), wood = rgb(0x6A4A30), roof = rgb(0xB4553A), roofDark = rgb(0x8A3E2A)
        b.addBox(center: float3(0, 0.25, 0), size: float3(6.4, 0.5, 5.4), color: stoneDark)
        b.addBox(center: float3(0, 2.1, 0), size: float3(6, 3.2, 5), color: wall)
        // Gable roof along X.
        let y0: Float = 3.7, ridge: Float = 6.3, hx: Float = 3.4, hz: Float = 2.9
        let n1 = simd_normalize(float3(0, hz, -(ridge - y0)))
        let n2 = simd_normalize(float3(0, hz, ridge - y0))
        b.addQuad(float3(-hx, y0, -hz), float3(hx, y0, -hz), float3(hx, ridge, 0), float3(-hx, ridge, 0), normal: n1, color: roof)
        b.addQuad(float3(-hx, y0, hz), float3(-hx, ridge, 0), float3(hx, ridge, 0), float3(hx, y0, hz), normal: n2, color: roofDark)
        b.addTriangle(float3(-3, 3.7, -2.5), float3(-3, 3.7, 2.5), float3(-3, ridge - 0.1, 0), color: wall, inside: .zero)
        b.addTriangle(float3(3, 3.7, -2.5), float3(3, 3.7, 2.5), float3(3, ridge - 0.1, 0), color: wall, inside: .zero)
        if detail == 0 { return }
        // Door (front = -Z) and windows (emissive at night).
        b.addBox(center: float3(0.8, 1.55, -2.52), size: float3(1.1, 2.1, 0.08), color: wood)
        let glass = rgb(0xFFC56A, emissive: 0.55)
        for x: Float in [-1.6] {
            b.addBox(center: float3(x, 2.2, -2.52), size: float3(0.9, 0.9, 0.06), color: glass)
            b.addBox(center: float3(x, 2.2, -2.56), size: float3(1.1, 0.12, 0.06), color: wood)
        }
        for z: Float in [-1, 1] {
            b.addBox(center: float3(3.02, 2.2, z), size: float3(0.06, 0.8, 0.8), color: glass)
            b.addBox(center: float3(-3.02, 2.2, z), size: float3(0.06, 0.8, 0.8), color: glass)
        }
        b.addBox(center: float3(0, 2.2, 2.52), size: float3(0.9, 0.9, 0.06), color: glass)
        // Timber frame and chimney.
        for x: Float in [-3, 3] { b.addBox(center: float3(x, 2.1, -2.5), size: float3(0.2, 3.2, 0.2), color: wood) }
        b.addBox(center: float3(0, 3.6, -2.52), size: float3(6.1, 0.2, 0.12), color: wood)
        b.addBox(center: float3(-1.9, 5.8, 1.0), size: float3(0.7, 2.0, 0.7), color: stoneDark)
        // Flower boxes.
        b.addBox(center: float3(-1.6, 1.65, -2.7), size: float3(1.0, 0.2, 0.25), color: wood)
        for i in 0..<4 {
            b.addIcosphere(center: float3(-2.0 + Float(i) * 0.27, 1.82, -2.7), radius: float3(repeating: 0.11), subdivisions: 0,
                           color: i % 2 == 0 ? rgb(0xE84A5A) : rgb(0xF2D24A))
        }
    }

    static func stoneHouse(_ b: inout MeshBuilder, detail: Int) {
        let wall = rgb(0xA49C8C), roof = rgb(0x4A5A6E), wood = rgb(0x5A3E28)
        b.addBox(center: float3(0, 3.2, 0), size: float3(5, 6.4, 5), color: wall)
        let y0: Float = 6.4, apex = float3(0, 9.6, 0)
        let corners = [float3(-2.8, y0, -2.8), float3(2.8, y0, -2.8), float3(2.8, y0, 2.8), float3(-2.8, y0, 2.8)]
        for i in 0..<4 {
            b.addTriangle(corners[i], corners[(i + 1) % 4], apex, color: i % 2 == 0 ? roof : scaleColor(roof, 0.85), inside: float3(0, 6, 0))
        }
        if detail == 0 { return }
        let glass = rgb(0xFFC56A, emissive: 0.55)
        b.addBox(center: float3(0, 1.1, -2.52), size: float3(1.1, 2.2, 0.08), color: wood)
        for y: Float in [4.3] {
            for x: Float in [-1.2, 1.2] { b.addBox(center: float3(x, y, -2.52), size: float3(0.7, 1.0, 0.06), color: glass) }
            for z: Float in [-1.2, 1.2] {
                b.addBox(center: float3(2.52, y, z), size: float3(0.06, 1.0, 0.7), color: glass)
                b.addBox(center: float3(-2.52, y, z), size: float3(0.06, 1.0, 0.7), color: glass)
            }
        }
        b.addBox(center: float3(-1.6, 2.2, -2.52), size: float3(0.7, 0.8, 0.06), color: glass)
        // Corner stones.
        for x: Float in [-2.5, 2.5] { for z: Float in [-2.5, 2.5] {
            b.addBox(center: float3(x, 3.2, z), size: float3(0.3, 6.4, 0.3), color: stoneDark)
        } }
    }

    static func windmill(_ b: inout MeshBuilder, detail: Int) {
        b.addCylinder(base: .zero, height: 9, r0: 2.8, r1: 1.9, segments: detail == 0 ? 6 : 10, color: rgb(0xE6DDC8), caps: false)
        b.addCylinder(base: float3(0, 9, 0), height: 2.6, r0: 2.2, r1: 0, segments: detail == 0 ? 6 : 10, color: rgb(0x7A4A30))
        if detail > 0 {
            b.addBox(center: float3(0, 1.1, -2.7), size: float3(1.1, 2.2, 0.3), color: rgb(0x5A3E28))
            b.addBox(center: float3(0, 5.5, -2.35), size: float3(0.7, 0.9, 0.2), color: rgb(0xFFC56A, emissive: 0.5))
            b.addBox(center: float3(0, 9.4, -2.1), size: float3(0.4, 0.4, 0.8), color: rgb(0x4A3020))
        }
    }

    /// Sails of the windmill (dynamic object, rotates around Z at the hub).
    static func windmillSails(_ b: inout MeshBuilder) {
        let wood = rgb(0x5A3E28), cloth = rgb(0xEEE6D4)
        for i in 0..<4 {
            b.transform = .rotationZ(Float(i) * .pi / 2)
            b.addBox(center: float3(0, 3.6, 0), size: float3(0.18, 7.2, 0.15), color: wood)
            b.addBox(center: float3(0.7, 4.3, 0.05), size: float3(1.2, 5.2, 0.04), color: cloth)
        }
        b.transform = .identity
        b.addCylinder(base: float3(0, 0, -0.3), height: 0.6, r0: 0.35, r1: 0.35, segments: 6, color: wood)
    }

    static func stall(_ b: inout MeshBuilder) {
        let wood = rgb(0x7A5634)
        for x: Float in [-1.3, 1.3] { for z: Float in [-0.8, 0.8] {
            b.addBox(center: float3(x, 1.2, z), size: float3(0.12, 2.4, 0.12), color: wood)
        } }
        b.addBox(center: float3(0, 0.9, 0), size: float3(2.8, 0.12, 1.7), color: wood)
        for i in 0..<5 {
            let col = i % 2 == 0 ? rgb(0xC8423A) : rgb(0xF0E6D0)
            let x = -1.4 + Float(i) * 0.56 + 0.28
            b.addQuad(float3(x - 0.28, 2.4, -0.95), float3(x + 0.28, 2.4, -0.95), float3(x + 0.28, 2.75, 0.95), float3(x - 0.28, 2.75, 0.95),
                      normal: simd_normalize(float3(0, 1, -0.18)), color: col)
        }
        let fruits = [rgb(0xE8A23A), rgb(0xD83A3A), rgb(0x9AC83A)]
        for i in 0..<9 {
            b.addIcosphere(center: float3(-1.0 + Float(i % 3) * 0.9 + Float(i / 3) * 0.1, 1.05, -0.4 + Float(i / 3) * 0.4),
                           radius: float3(0.28, 0.12, 0.18), subdivisions: 0, color: fruits[i % 3])
        }
    }

    static func barrel(_ b: inout MeshBuilder) {
        b.addCylinder(base: .zero, height: 0.5, r0: 0.38, r1: 0.42, segments: 8, color: rgb(0x7A5634), caps: true)
        b.addCylinder(base: float3(0, 0.5, 0), height: 0.5, r0: 0.42, r1: 0.38, segments: 8, color: rgb(0x7A5634), topColor: rgb(0x8A6644))
        b.addCylinder(base: float3(0, 0.45, 0), height: 0.1, r0: 0.43, r1: 0.43, segments: 8, color: rgb(0x3A3A3A), caps: false)
    }

    static func crate(_ b: inout MeshBuilder) {
        b.addBox(center: float3(0, 0.4, 0), size: float3(0.8, 0.8, 0.8), color: rgb(0x9A7A4E), topColor: rgb(0xAA8A5E))
        b.addBox(center: float3(0, 0.4, -0.41), size: float3(0.85, 0.12, 0.04), color: rgb(0x6A4A2E))
        b.addBox(center: float3(0, 0.4, 0.41), size: float3(0.85, 0.12, 0.04), color: rgb(0x6A4A2E))
    }

    static func lamp(_ b: inout MeshBuilder) {
        b.addCylinder(base: .zero, height: 2.8, r0: 0.07, r1: 0.05, segments: 5, color: rgb(0x2E2E32))
        b.addBox(center: float3(0, 2.95, 0), size: float3(0.32, 0.4, 0.32), color: rgb(0xFFD58A, emissive: 1.6))
        b.addCylinder(base: float3(0, 3.15, 0), height: 0.2, r0: 0.26, r1: 0.02, segments: 4, color: rgb(0x2E2E32))
    }

    static func fence(_ b: inout MeshBuilder) {
        let wood = rgb(0x8A6A48)
        for x: Float in [-1.5, 0, 1.5] { b.addBox(center: float3(x, 0.55, 0), size: float3(0.12, 1.1, 0.12), color: wood) }
        for y: Float in [0.45, 0.85] { b.addBox(center: float3(0, y, 0), size: float3(3.1, 0.08, 0.05), color: wood) }
    }

    static func dock(_ b: inout MeshBuilder) {
        let wood = rgb(0x8A6A48)
        // 14 m long pier along -Z, deck at y = 1.
        for i in 0..<14 {
            b.addBox(center: float3(0, 1.0, -Float(i) - 0.5), size: float3(2.4, 0.12, 0.9), color: i % 2 == 0 ? wood : scaleColor(wood, 0.9))
        }
        for i in stride(from: 0, through: 14, by: 3) {
            for x: Float in [-1.2, 1.2] {
                b.addCylinder(base: float3(x, -4, -Float(i)), height: 5.4, r0: 0.13, r1: 0.12, segments: 5, color: rgb(0x5A4230))
            }
        }
    }

    // MARK: Ruins & shrines

    static func ruinWall(_ b: inout MeshBuilder, detail: Int) {
        var rng = SeededRandom(seed: 5)
        let rows = detail == 0 ? 1 : 5
        for r in 0..<rows {
            let y = Float(r) * 0.8
            var x: Float = -3
            while x < 3 {
                let w = rng.float(0.8, 1.5)
                let top = 4 - abs(x) * 0.6 + rng.float(-0.8, 0.4)
                if detail == 0 {
                    b.addBox(center: float3(0, 1.6, 0), size: float3(6, 3.2, 0.8), color: stone)
                    break
                }
                if y < top {
                    let col = rng.chance(0.3) ? mixColor(stone, moss, 0.5) : scaleColor(stone, rng.float(0.85, 1.1))
                    b.addBox(center: float3(x + w / 2, y + 0.4, rng.float(-0.05, 0.05)), size: float3(w - 0.05, 0.78, 0.8), color: col)
                }
                x += w
            }
        }
    }

    static func ruinColumn(_ b: inout MeshBuilder) {
        b.addBox(center: float3(0, 0.25, 0), size: float3(1.4, 0.5, 1.4), color: stoneDark)
        b.addCylinder(base: float3(0, 0.5, 0), height: 4.6, r0: 0.5, r1: 0.45, segments: 8, color: rgb(0xBDB4A2), flat: false)
        b.addCylinder(base: float3(0, 5.1, 0), height: 0.6, r0: 0.45, r1: 0.42, segments: 8, color: rgb(0xBDB4A2), twist: 0.4)
        b.addIcosphere(center: float3(0.2, 0.6, 0.6), radius: float3(0.6, 0.25, 0.4), subdivisions: 0, color: moss)
    }

    static func ruinArch(_ b: inout MeshBuilder) {
        let col = rgb(0xB0A794)
        for x: Float in [-2.2, 2.2] {
            b.addBox(center: float3(x, 2.6, 0), size: float3(1.0, 5.2, 1.0), color: col)
        }
        let segs = 7
        for i in 0..<segs {
            let a0 = Float(i) / Float(segs) * .pi, a1 = Float(i + 1) / Float(segs) * .pi
            let am = (a0 + a1) / 2
            let c = float3(cos(am) * 2.2, 5.2 + sin(am) * 2.0, 0)
            b.addBox(center: c, size: float3(1.05, 0.9, 1.0), yaw: 0, color: i % 2 == 0 ? col : scaleColor(col, 0.9))
        }
        b.addIcosphere(center: float3(-1.2, 7.1, 0), radius: float3(0.9, 0.3, 0.7), subdivisions: 0, color: moss)
    }

    static func shrine(_ b: inout MeshBuilder) {
        let col = rgb(0xC8C0AE)
        b.addCylinder(base: .zero, height: 0.4, r0: 3.4, r1: 3.2, segments: 12, color: stoneDark, topColor: col)
        b.addCylinder(base: float3(0, 0.4, 0), height: 0.3, r0: 2.2, r1: 2.0, segments: 12, color: col)
        b.addBox(center: float3(0, 1.2, 0), size: float3(0.9, 1.2, 0.9), color: col)
        for i in 0..<5 {
            let a = Float(i) / 5 * 2 * .pi
            let p = float3(cos(a) * 3.0, 0, sin(a) * 3.0)
            b.addBox(center: p + float3(0, 1.4, 0), size: float3(0.6, 2.8, 0.4), yaw: -a, color: scaleColor(col, 0.9))
            b.addBox(center: p + float3(0, 2.4, 0), size: float3(0.3, 0.3, 0.42), yaw: -a, color: rgb(0x7FE0FF, emissive: 1.2))
        }
    }

    static func well(_ b: inout MeshBuilder) {
        b.addCylinder(base: .zero, height: 0.9, r0: 1.0, r1: 1.0, segments: 10, color: stone, topColor: stoneDark)
        b.addCylinder(base: float3(0, 0.85, 0), height: 0.05, r0: 0.85, r1: 0.85, segments: 10, color: rgb(0x1E3A4A))
        for x: Float in [-0.9, 0.9] { b.addBox(center: float3(x, 1.6, 0), size: float3(0.12, 1.5, 0.12), color: rgb(0x6A4A30)) }
        b.addQuad(float3(-1.2, 2.3, -0.8), float3(1.2, 2.3, -0.8), float3(1.2, 2.7, 0), float3(-1.2, 2.7, 0),
                  normal: simd_normalize(float3(0, 1, -0.5)), color: rgb(0xB4553A))
        b.addQuad(float3(-1.2, 2.3, 0.8), float3(-1.2, 2.7, 0), float3(1.2, 2.7, 0), float3(1.2, 2.3, 0.8),
                  normal: simd_normalize(float3(0, 1, 0.5)), color: rgb(0x8A3E2A))
    }

    static func hut(_ b: inout MeshBuilder) {
        b.addBox(center: float3(0, 1.3, 0), size: float3(4, 2.6, 3.6), color: rgb(0xF0EBE0))
        b.addQuad(float3(-2.3, 2.6, -2.0), float3(2.3, 2.6, -2.0), float3(2.3, 3.9, 0), float3(-2.3, 3.9, 0),
                  normal: simd_normalize(float3(0, 2, -1.3)), color: rgb(0xC8423A))
        b.addQuad(float3(-2.3, 2.6, 2.0), float3(-2.3, 3.9, 0), float3(2.3, 3.9, 0), float3(2.3, 2.6, 2.0),
                  normal: simd_normalize(float3(0, 2, 1.3)), color: rgb(0xA8362E))
        b.addTriangle(float3(-2, 2.6, -1.8), float3(-2, 2.6, 1.8), float3(-2, 3.85, 0), color: rgb(0xF0EBE0), inside: .zero)
        b.addTriangle(float3(2, 2.6, -1.8), float3(2, 2.6, 1.8), float3(2, 3.85, 0), color: rgb(0xF0EBE0), inside: .zero)
        b.addBox(center: float3(0.6, 1.0, -1.82), size: float3(0.9, 2.0, 0.06), color: rgb(0x2E5A8A))
        b.addBox(center: float3(-1.0, 1.5, -1.82), size: float3(0.7, 0.7, 0.06), color: rgb(0xFFC56A, emissive: 0.55))
    }

    // MARK: Dynamic objects

    /// Lighthouse tower (drawn as an object so it stays visible from very far).
    static func lighthouse(_ b: inout MeshBuilder, detail: Int) {
        let white = rgb(0xF2EEE6), red = rgb(0xC0392B)
        let seg = detail == 0 ? 6 : 14
        b.addCylinder(base: float3(0, -3, 0), height: 3.5, r0: 3.6, r1: 3.4, segments: seg, color: stoneDark, topColor: stone)
        let bands = 5
        for i in 0..<bands {
            let t0 = Float(i) / Float(bands), t1 = Float(i + 1) / Float(bands)
            b.addCylinder(base: float3(0, 0.5 + t0 * 22, 0), height: 22 / Float(bands), r0: 2.8 - t0 * 0.9, r1: 2.8 - t1 * 0.9,
                          segments: seg, color: i % 2 == 0 ? white : red, caps: false)
        }
        b.addCylinder(base: float3(0, 22.5, 0), height: 0.35, r0: 2.7, r1: 2.7, segments: seg, color: rgb(0x2E2E32))
        b.addCylinder(base: float3(0, 22.85, 0), height: 2.6, r0: 1.45, r1: 1.45, segments: seg, color: rgb(0x9AB4C0), caps: false)
        b.addCylinder(base: float3(0, 25.45, 0), height: 1.9, r0: 1.8, r1: 0, segments: seg, color: red)
        b.addIcosphere(center: float3(0, 27.4, 0), radius: float3(repeating: 0.25), subdivisions: 0, color: rgb(0x2E2E32))
        if detail > 0 {
            // Railing posts, door and windows.
            for i in 0..<12 {
                let a = Float(i) / 12 * 2 * .pi
                b.addBox(center: float3(cos(a) * 2.6, 23.4, sin(a) * 2.6), size: float3(0.07, 1.0, 0.07), color: rgb(0x2E2E32))
            }
            b.addCylinder(base: float3(0, 23.85, 0), height: 0.08, r0: 2.65, r1: 2.65, segments: seg, color: rgb(0x2E2E32), caps: false)
            b.addBox(center: float3(0, 1.6, -2.75), size: float3(1.2, 2.2, 0.3), color: rgb(0x3A2A1E))
            for y: Float in [7, 12, 17] {
                let r = 2.8 - (y / 22) * 0.9
                b.addBox(center: float3(0, y, -r), size: float3(0.5, 0.8, 0.15), color: rgb(0x2E3A44))
            }
            // Keeper's cottage.
            b.addBox(center: float3(5.5, 1.5, 0), size: float3(4.5, 3, 4), color: white)
            b.addQuad(float3(3.1, 3, -2.2), float3(7.9, 3, -2.2), float3(7.9, 4.5, 0), float3(3.1, 4.5, 0),
                      normal: simd_normalize(float3(0, 2.2, -1.5)), color: red)
            b.addQuad(float3(3.1, 3, 2.2), float3(3.1, 4.5, 0), float3(7.9, 4.5, 0), float3(7.9, 3, 2.2),
                      normal: simd_normalize(float3(0, 2.2, 1.5)), color: scaleColor(red, 0.8))
            b.addTriangle(float3(3.25, 3, -2), float3(3.25, 3, 2), float3(3.25, 4.45, 0), color: white, inside: float3(5.5, 3, 0))
            b.addTriangle(float3(7.75, 3, -2), float3(7.75, 3, 2), float3(7.75, 4.45, 0), color: white, inside: float3(5.5, 3, 0))
        }
    }

    /// Glowing lantern core of a lit lighthouse.
    static func lanternGlow(_ b: inout MeshBuilder) {
        b.addIcosphere(center: .zero, radius: float3(repeating: 0.9), subdivisions: 1, color: float4(1, 0.85, 0.5, 1))
    }

    /// Light beam: a long cone along +Z.
    static func beam(_ b: inout MeshBuilder) {
        let seg = 12
        let len: Float = 160
        for i in 0..<seg {
            let a0 = Float(i) / Float(seg) * 2 * .pi, a1 = Float(i + 1) / Float(seg) * 2 * .pi
            let p0 = float3(cos(a0) * 0.6, sin(a0) * 0.6, 0), p1 = float3(cos(a1) * 0.6, sin(a1) * 0.6, 0)
            let q0 = float3(cos(a0) * 9, sin(a0) * 9, len), q1 = float3(cos(a1) * 9, sin(a1) * 9, len)
            let n0 = float3(cos(a0), sin(a0), 0), n1 = float3(cos(a1), sin(a1), 0)
            let col0 = float4(1, 0.9, 0.65, 0), col1 = float4(0, 0, 0, 0)
            let i0 = b.addVertex(p0, n0, col0), i1 = b.addVertex(p1, n1, col0)
            let i2 = b.addVertex(q1, n1, col1), i3 = b.addVertex(q0, n0, col1)
            b.indices += [i0, i1, i2, i0, i2, i3]
        }
    }

    static func chest(_ b: inout MeshBuilder) {
        let wood = rgb(0x7A4E2A), metal = rgb(0xC8A24A)
        b.addBox(center: float3(0, 0.3, 0), size: float3(1.0, 0.6, 0.65), color: wood)
        for x: Float in [-0.4, 0.4] { b.addBox(center: float3(x, 0.3, 0), size: float3(0.08, 0.62, 0.67), color: metal) }
    }

    static func chestLid(_ b: inout MeshBuilder) {
        let wood = rgb(0x8A5E34), metal = rgb(0xC8A24A)
        // Pivot at the back edge (z = +0.33).
        b.addBox(center: float3(0, 0.12, -0.33), size: float3(1.02, 0.24, 0.67), color: wood)
        b.addBox(center: float3(0, 0.12, -0.67), size: float3(0.16, 0.2, 0.04), color: metal)
    }

    static func shard(_ b: inout MeshBuilder) {
        b.addIcosphere(center: .zero, radius: float3(0.22, 0.5, 0.22), subdivisions: 0, color: float4(0.5, 0.9, 1.0, 1))
    }

    static func orb(_ b: inout MeshBuilder) {
        b.addIcosphere(center: .zero, radius: float3(repeating: 0.45), subdivisions: 1, color: float4(0.6, 0.95, 1.0, 1))
    }

    static func pillar(_ b: inout MeshBuilder) {
        b.addCylinder(base: .zero, height: 60, r0: 0.5, r1: 0.1, segments: 8, color: float4(0.5, 0.85, 1, 1), caps: false, flat: false)
    }

    static func boat(_ b: inout MeshBuilder) {
        let hull = rgb(0x8A5A34), trim = rgb(0x2E5A8A), sail = rgb(0xF2ECDC)
        // Hull: tapered box pointing -Z.
        let pts: [float3] = [float3(-1.1, 0.9, 2.2), float3(1.1, 0.9, 2.2), float3(1.2, 0.9, -1.0), float3(0, 1.0, -3.2), float3(-1.2, 0.9, -1.0)]
        let bottom: [float3] = [float3(-0.7, -0.3, 2.0), float3(0.7, -0.3, 2.0), float3(0.6, -0.4, -1.0), float3(0, -0.2, -3.0), float3(-0.6, -0.4, -1.0)]
        for i in 0..<5 {
            let j = (i + 1) % 5
            let n = simd_normalize(simd_cross(bottom[j] - pts[i], pts[j] - pts[i]))
            b.addQuad(pts[i], bottom[i], bottom[j], pts[j], normal: simd_dot(n, (pts[i] + pts[j]) / 2) < 0 ? -n : n, color: i == 0 ? trim : hull)
        }
        b.addTriangle(bottom[0], bottom[1], bottom[2], color: hull, inside: float3(0, 1, 0))
        b.addTriangle(bottom[0], bottom[2], bottom[4], color: hull, inside: float3(0, 1, 0))
        b.addTriangle(bottom[2], bottom[3], bottom[4], color: hull, inside: float3(0, 1, 0))
        b.addBox(center: float3(0, 0.75, 0), size: float3(2.0, 0.08, 4.0), color: rgb(0xB89A70))
        b.addBox(center: float3(0, 1.0, 1.0), size: float3(1.9, 0.12, 0.4), color: hull)
        // Mast and sail.
        b.addCylinder(base: float3(0, 0.8, -0.6), height: 6.5, r0: 0.09, r1: 0.06, segments: 5, color: rgb(0x5A3E28))
        b.addBox(center: float3(0, 2.0, 0.6), size: float3(0.08, 0.08, 2.6), color: rgb(0x5A3E28))
        b.addTriangle(float3(0, 7.1, -0.55), float3(0, 2.05, -0.55), float3(0, 2.05, 1.85), color: sail, inside: float3(1, 4, 0))
        b.addTriangle(float3(0, 6.2, -0.7), float3(0, 1.6, -0.7), float3(0, 1.7, -2.8), color: scaleColor(sail, 0.92), inside: float3(1, 4, 0))
    }

    // MARK: Animals

    static func deerBody(_ b: inout MeshBuilder) {
        let fur = rgb(0x9A6A42), light = rgb(0xD8C0A0)
        b.addIcosphere(center: float3(0, 1.1, 0), radius: float3(0.32, 0.36, 0.75), subdivisions: 1, color: fur, colorVariation: 0.05, bottomDarken: -0.3)
        b.addIcosphere(center: float3(0, 1.0, 0.72), radius: float3(0.12, 0.12, 0.1), subdivisions: 0, color: light)
        // Neck + head.
        b.transform = float4x4(translation: float3(0, 1.3, -0.6)) * .rotationX(-0.6)
        b.addCylinder(base: .zero, height: 0.6, r0: 0.14, r1: 0.11, segments: 5, color: fur)
        b.transform = .identity
        b.addIcosphere(center: float3(0, 1.85, -0.98), radius: float3(0.13, 0.13, 0.25), subdivisions: 0, color: fur)
        b.addIcosphere(center: float3(0, 1.8, -1.2), radius: float3(0.06, 0.05, 0.05), subdivisions: 0, color: rgb(0x2A2020))
        for x: Float in [-0.12, 0.12] {
            b.addTriangle(float3(x, 1.95, -0.9), float3(x * 2.2, 2.15, -0.85), float3(x * 1.3, 1.98, -0.82), color: fur, inside: float3(0, 1.8, -0.9))
            b.transform = float4x4(translation: float3(x * 0.6, 1.98, -0.92)) * .rotationZ(x > 0 ? -0.35 : 0.35)
            b.addCylinder(base: .zero, height: 0.45, r0: 0.025, r1: 0.015, segments: 3, color: rgb(0xD8C8A8), caps: false)
            b.transform = .identity
        }
    }

    static func deerLeg(_ b: inout MeshBuilder) {
        b.addCylinder(base: float3(0, -0.9, 0), height: 0.9, r0: 0.04, r1: 0.07, segments: 4, color: rgb(0x8A5A38))
        b.addBox(center: float3(0, -0.9, 0), size: float3(0.08, 0.06, 0.1), color: rgb(0x2A2020))
    }

    static func bird(_ b: inout MeshBuilder, color: float4) {
        b.addIcosphere(center: .zero, radius: float3(0.09, 0.08, 0.22), subdivisions: 0, color: color)
        b.addTriangle(float3(0, 0.02, -0.22), float3(0, -0.01, -0.3), float3(0, 0.0, -0.2), color: rgb(0xE8A23A), inside: float3(0, -1, 0))
    }

    static func wing(_ b: inout MeshBuilder, color: float4) {
        // Right wing along +X, hinge at x = 0.
        b.addTriangle(float3(0, 0, -0.1), float3(0.45, 0, 0.05), float3(0, 0, 0.12), color: color, inside: float3(0, -1, 0))
        b.addTriangle(float3(0.45, 0, 0.05), float3(0.25, 0, 0.12), float3(0, 0, 0.12), color: scaleColor(color, 0.8), inside: float3(0, -1, 0))
    }

    static func butterflyWing(_ b: inout MeshBuilder) {
        b.addTriangle(float3(0, 0, 0), float3(0.08, 0, -0.06), float3(0.09, 0, 0.03), color: float4(0.95, 0.6, 0.15, 0.4), inside: float3(0, -1, 0))
        b.addTriangle(float3(0, 0, 0), float3(0.09, 0, 0.03), float3(0.05, 0, 0.08), color: float4(0.2, 0.15, 0.1, 0), inside: float3(0, -1, 0))
    }

    static func fish(_ b: inout MeshBuilder) {
        b.addIcosphere(center: .zero, radius: float3(0.08, 0.14, 0.35), subdivisions: 0, color: rgb(0x8AA8C0))
        b.addTriangle(float3(0, 0, 0.3), float3(0, 0.15, 0.5), float3(0, -0.15, 0.5), color: rgb(0x6A88A0), inside: float3(1, 0, 0.4))
    }
}
