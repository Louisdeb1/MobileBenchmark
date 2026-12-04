import simd

/// Static prop kinds of Refuge (order of `RefugeAssets.makeKinds`).
enum RK {
    static let spruce = 0, pine = 1, birch = 2, deadTree = 3, berryBush = 4, bush = 5, fern = 6, grassTuft = 7
    static let pebbles = 8, flint = 9, rock = 10, oreRock = 11, boulder = 12, branches = 13, mushroom = 14
    static let cabin = 15, cairn = 16, tower = 17, wreck = 18, stump = 19
    static let count = 20

    /// Kinds that are harvested and removed.
    static let harvestable: Set<Int> = [spruce, pine, birch, deadTree, berryBush, bush, fern, grassTuft, pebbles, flint, rock, oreRock, branches, mushroom]
    static let trees: Set<Int> = [spruce, pine, birch, deadTree]
}

enum RefugeAssets {
    static let bark = rgb(0x4E3A2C), barkLight = rgb(0x6E5844)
    static let stone = rgb(0x878580), stoneDark = rgb(0x5E5C58), moss = rgb(0x4E6A34)
    static let plank = rgb(0x9A7650), plankDark = rgb(0x6E5236)

    static func makeKinds(gpu: GPU) -> [PropKind] {
        var kinds: [PropKind] = []
        func add(_ name: String, _ lods: [(inout MeshBuilder) -> Void], _ distances: [Float],
                 shadow: Bool = true, shape: PropShape = .none, height: Float = 2) {
            let meshes = lods.enumerated().map { i, f -> GPUMesh in
                var b = MeshBuilder()
                f(&b)
                return GPUMesh(gpu: gpu, builder: b, label: "\(name) \(i)")
            }
            kinds.append(PropKind(name: name, meshes: meshes, distances: distances, castsShadow: shadow, shape: shape, height: height))
        }
        add("Épicéa", [{ spruce(&$0, detail: 2) }, { spruce(&$0, detail: 1) }, { spruce(&$0, detail: 0) }], [110, 520, 2600],
            shape: .cylinder(radius: 0.4), height: 16)
        add("Pin", [{ pine(&$0, detail: 1) }, { pine(&$0, detail: 0) }], [140, 2400], shape: .cylinder(radius: 0.35), height: 14)
        add("Bouleau", [{ birch(&$0, detail: 1) }, { birch(&$0, detail: 0) }], [120, 1800], shape: .cylinder(radius: 0.25), height: 11)
        add("Arbre mort", [{ deadTree(&$0) }], [600], shape: .cylinder(radius: 0.3), height: 8)
        add("Buisson à baies", [{ bush(&$0, berries: true) }], [90], height: 1.4)
        add("Buisson", [{ bush(&$0, berries: false) }, { bushLow(&$0) }], [70, 260], height: 1.4)
        add("Fougère", [{ fern(&$0) }], [50], shadow: false, height: 1)
        add("Herbes hautes", [{ tuft(&$0) }], [45], shadow: false, height: 0.8)
        add("Cailloux", [{ pebbles(&$0) }], [45], shadow: false, height: 0.3)
        add("Silex", [{ flint(&$0) }], [55], shadow: false, height: 0.4)
        add("Rocher", [{ rock(&$0, detail: 1, ore: false) }, { rock(&$0, detail: 0, ore: false) }], [120, 600],
            shape: .cylinder(radius: 1.1), height: 1.5)
        add("Filon de fer", [{ rock(&$0, detail: 1, ore: true) }, { rock(&$0, detail: 0, ore: true) }], [140, 700],
            shape: .cylinder(radius: 1.1), height: 1.5)
        add("Bloc", [{ boulder(&$0, detail: 2) }, { boulder(&$0, detail: 1) }], [260, 2200], shape: .cylinder(radius: 2.6), height: 4)
        add("Branches", [{ branches(&$0) }], [60], shadow: false, height: 0.3)
        add("Champignons", [{ mushrooms(&$0) }], [35], shadow: false, height: 0.3)
        add("Cabane abandonnée", [{ cabin(&$0, detail: 1) }, { cabin(&$0, detail: 0) }], [260, 2200],
            shape: .box(halfX: 2.6, halfZ: 2.1), height: 5)
        add("Cairn", [{ cairn(&$0) }], [600], shape: .cylinder(radius: 0.8), height: 2.2)
        add("Tour de signal", [{ tower(&$0) }], [6000], shape: .box(halfX: 2.2, halfZ: 2.2), height: 12)
        add("Épave", [{ wreck(&$0) }], [900], shape: .box(halfX: 1.8, halfZ: 5), height: 4)
        add("Souche", [{ stump(&$0) }], [90], height: 0.5)
        precondition(kinds.count == RK.count)
        return kinds
    }

    // MARK: Vegetation

    static func spruce(_ b: inout MeshBuilder, detail: Int) {
        let seg = [4, 6, 7][detail]
        if detail > 0 { b.addCylinder(base: .zero, height: 3, r0: 0.4, r1: 0.2, segments: 5, color: bark, caps: false) }
        let layers = [1, 4, 6][detail]
        for i in 0..<layers {
            let t = Float(i) / Float(max(layers - 1, 1))
            let y: Float = layers == 1 ? 1 : 1.6 + t * 10.5
            let r: Float = layers == 1 ? 3 : 3.3 - t * 2.4
            let h: Float = layers == 1 ? 15 : 4.2 - t * 1.6
            let col = mixColor(rgb(0x1E3A24), rgb(0x34583A), t)
            b.addCylinder(base: float3(0, y, 0), height: h, r0: r, r1: 0, segments: seg, color: scaleColor(col, 0.8),
                          topColor: col, caps: true, twist: Float(i) * 0.7)
        }
    }

    static func pine(_ b: inout MeshBuilder, detail: Int) {
        b.addCylinder(base: .zero, height: 9, r0: 0.35, r1: 0.18, segments: detail == 0 ? 4 : 6, color: rgb(0x7A5034), caps: false)
        let col = rgb(0x3A5E32)
        let lowBlobs: [float3] = [float3(0, 10, 0)]
        let highBlobs: [float3] = [float3(0, 10.5, 0), float3(1.2, 9.3, 0.4), float3(-1.1, 9.0, -0.5), float3(0.2, 8.4, 1.0)]
        let blobs = detail == 0 ? lowBlobs : highBlobs
        for (i, c) in blobs.enumerated() {
            b.addIcosphere(center: c, radius: float3(1.9, 1.0, 1.9) * (i == 0 ? 1.1 : 0.85), subdivisions: detail == 0 ? 0 : 1,
                           color: col, jitter: 0.15, seed: UInt32(60 + i), colorVariation: 0.08, bottomDarken: 0.5)
        }
    }

    static func birch(_ b: inout MeshBuilder, detail: Int) {
        let white = rgb(0xE2DED2), black = rgb(0x2E2A26)
        let parts = detail == 0 ? 1 : 5
        for i in 0..<parts {
            b.addCylinder(base: float3(0, Float(i) * 7 / Float(parts), 0), height: 7 / Float(parts), r0: 0.22 - Float(i) * 0.02,
                          r1: 0.2 - Float(i) * 0.02, segments: 5, color: i % 2 == 1 ? mixColor(white, black, 0.3) : white, caps: false)
        }
        let canopy = rgb(0xB8A040)
        let lowBlobs: [(float3, Float)] = [(float3(0, 7.5, 0), 2.2)]
        let highBlobs: [(float3, Float)] = [(float3(0, 8.4, 0), 1.6), (float3(0.9, 7.0, 0.3), 1.5), (float3(-0.8, 6.4, -0.3), 1.5), (float3(0.2, 5.4, 0.6), 1.2)]
        let blobs = detail == 0 ? lowBlobs : highBlobs
        for (i, (c, r)) in blobs.enumerated() {
            b.addIcosphere(center: c, radius: float3(r * 0.9, r * 1.2, r * 0.9), subdivisions: detail == 0 ? 0 : 1,
                           color: i % 2 == 0 ? canopy : rgb(0xC88A30), jitter: 0.12, seed: UInt32(20 + i), colorVariation: 0.1, bottomDarken: 0.4)
        }
    }

    static func deadTree(_ b: inout MeshBuilder) {
        let col = rgb(0x6A5E52)
        b.addCylinder(base: .zero, height: 6, r0: 0.3, r1: 0.12, segments: 5, color: col, caps: false)
        for (k, a) in [0.4, 2.5, 4.4].enumerated() {
            b.transform = float4x4(translation: float3(0, 3 + Float(k) * 1.1, 0)) * .rotationY(Float(a)) * .rotationZ(0.9)
            b.addCylinder(base: .zero, height: 1.8 - Float(k) * 0.3, r0: 0.09, r1: 0.03, segments: 4, color: col, caps: false)
        }
        b.transform = .identity
    }

    static func bush(_ b: inout MeshBuilder, berries: Bool) {
        let leaf = berries ? rgb(0x3E6A2E) : rgb(0x4A6A2A)
        let blobs: [(float3, Float)] = [(float3(0, 0.6, 0), 0.85), (float3(0.65, 0.45, 0.2), 0.6), (float3(-0.6, 0.45, -0.3), 0.65)]
        for (i, (c, r)) in blobs.enumerated() {
            b.addIcosphere(center: c, radius: float3(r, r * 0.85, r), subdivisions: 1, color: leaf, jitter: 0.15, seed: UInt32(40 + i),
                           colorVariation: 0.1, bottomDarken: 0.5)
        }
        if berries {
            for i in 0..<10 {
                let a = Float(i) * 2.4
                b.addIcosphere(center: float3(cos(a) * 0.75, 0.55 + Float(i % 3) * 0.2, sin(a) * 0.75), radius: float3(repeating: 0.08),
                               subdivisions: 0, color: i % 2 == 0 ? rgb(0x3A3AA8) : rgb(0xB02040))
            }
        }
    }

    static func bushLow(_ b: inout MeshBuilder) {
        b.addIcosphere(center: float3(0, 0.55, 0), radius: float3(1.1, 0.8, 1.1), subdivisions: 0, color: rgb(0x4A6A2A), bottomDarken: 0.4)
    }

    static func fern(_ b: inout MeshBuilder) {
        let col = rgb(0x3E6E2C)
        for i in 0..<7 {
            let a = Float(i) / 7 * 2 * .pi
            let dir = float3(cos(a), 0, sin(a)), side = float3(-dir.z, 0, dir.x)
            let tip = dir + float3(0, 0.35, 0), mid = dir * 0.5 + float3(0, 0.55, 0)
            b.addTriangle(.zero, mid + side * 0.2, mid, color: scaleColor(col, 0.8), inside: float3(0, -2, 0))
            b.addTriangle(.zero, mid, mid - side * 0.2, color: scaleColor(col, 0.8), inside: float3(0, -2, 0))
            b.addTriangle(mid + side * 0.2, tip, mid - side * 0.2, color: col, inside: float3(0, -2, 0))
        }
    }

    static func tuft(_ b: inout MeshBuilder) {
        var rng = SeededRandom(seed: 5)
        for _ in 0..<14 {
            let p = float3(rng.float(-0.3, 0.3), 0, rng.float(-0.3, 0.3))
            let tip = p * 2.2 + float3(0, rng.float(0.5, 0.9), 0)
            let side = simd_normalize(float3(-p.z, 0, p.x) + 1e-3) * 0.04
            b.addTriangle(p - side, p + side, tip, color: mixColor(rgb(0x8A9040), rgb(0xB8B060), rng.float()), inside: float3(0, -3, 0))
        }
    }

    static func pebbles(_ b: inout MeshBuilder) {
        for (i, p) in [float3(0, 0.05, 0), float3(0.25, 0.04, 0.1), float3(-0.18, 0.04, 0.2)].enumerated() {
            b.addIcosphere(center: p, radius: float3(0.14, 0.08, 0.12) * (i == 0 ? 1.2 : 0.8), subdivisions: 0, color: stone,
                           jitter: 0.2, seed: UInt32(i + 3))
        }
    }

    static func flint(_ b: inout MeshBuilder) {
        let col = rgb(0x30343C)
        for (i, p) in [float3(0, 0.08, 0), float3(0.2, 0.05, -0.1)].enumerated() {
            b.addIcosphere(center: p, radius: float3(0.12, 0.1, 0.16), subdivisions: 0, color: i == 0 ? col : rgb(0x484C58), jitter: 0.3, seed: 9)
        }
        b.addIcosphere(center: float3(-0.15, 0.04, 0.1), radius: float3(0.1, 0.05, 0.1), subdivisions: 0, color: stone, jitter: 0.2, seed: 2)
    }

    static func rock(_ b: inout MeshBuilder, detail: Int, ore: Bool) {
        b.addIcosphere(center: float3(0, 0.45, 0), radius: float3(1.3, 0.95, 1.1), subdivisions: detail, color: ore ? rgb(0x6E6660) : stone,
                       jitter: 0.25, seed: ore ? 17 : 13, colorVariation: 0.1, bottomDarken: 0.3)
        if ore && detail > 0 {
            var rng = SeededRandom(seed: 4)
            for _ in 0..<9 {
                let a = rng.float(0, 6.28), y = rng.float(0.3, 1.1)
                b.addIcosphere(center: float3(cos(a) * 1.05, y, sin(a) * 0.9), radius: float3(repeating: 0.16), subdivisions: 0,
                               color: rgb(0xB0602A), jitter: 0.3, seed: UInt32(rng.int(100)))
            }
        }
    }

    static func boulder(_ b: inout MeshBuilder, detail: Int) {
        b.addIcosphere(center: float3(0, 1.2, 0), radius: float3(3, 2.2, 2.6), subdivisions: detail, color: stone,
                       jitter: 0.22, seed: 11, colorVariation: 0.1, bottomDarken: 0.35)
        if detail > 1 {
            b.addIcosphere(center: float3(0.3, 3.0, 0.2), radius: float3(2.1, 0.5, 1.8), subdivisions: 1, color: moss, jitter: 0.25, seed: 12)
        }
    }

    static func branches(_ b: inout MeshBuilder) {
        let col = rgb(0x6A5038)
        for (k, a) in [0.2, 1.4, 2.6].enumerated() {
            b.transform = float4x4(translation: float3(0, 0.06 + Float(k) * 0.05, 0)) * .rotationY(Float(a)) * .rotationZ(.pi / 2)
            b.addCylinder(base: float3(0, -0.8, 0), height: 1.6, r0: 0.05, r1: 0.03, segments: 4, color: col, caps: false)
        }
        b.transform = .identity
    }

    static func mushrooms(_ b: inout MeshBuilder) {
        for (i, p) in [float3(0, 0, 0), float3(0.25, 0, 0.1), float3(-0.15, 0, 0.2)].enumerated() {
            let s: Float = i == 0 ? 1 : 0.7
            b.addCylinder(base: p, height: 0.16 * s, r0: 0.03 * s, r1: 0.025 * s, segments: 5, color: rgb(0xEDE3D0), caps: false)
            b.addCylinder(base: p + float3(0, 0.14 * s, 0), height: 0.08 * s, r0: 0.11 * s, r1: 0.02 * s, segments: 7, color: rgb(0xA86A3A))
        }
    }

    static func stump(_ b: inout MeshBuilder) {
        b.addCylinder(base: .zero, height: 0.45, r0: 0.45, r1: 0.38, segments: 7, color: bark, topColor: rgb(0xC8A878))
    }

    // MARK: Landmarks

    static func cabin(_ b: inout MeshBuilder, detail: Int) {
        let wood = rgb(0x6A5240), roof = rgb(0x4A4A50)
        if detail > 0 {
            for k in 0..<7 {
                let y = 0.2 + Float(k) * 0.42
                b.transform = float4x4(translation: float3(-2.5, y, 0)) * .rotationX(.pi / 2)
                b.addCylinder(base: float3(0, -2.2, 0), height: 4.4, r0: 0.2, r1: 0.2, segments: 6, color: k % 2 == 0 ? wood : scaleColor(wood, 0.9), caps: false)
                b.transform = float4x4(translation: float3(2.5, y, 0)) * .rotationX(.pi / 2)
                b.addCylinder(base: float3(0, -2.2, 0), height: 4.4, r0: 0.2, r1: 0.2, segments: 6, color: k % 2 == 0 ? wood : scaleColor(wood, 0.9), caps: false)
                b.transform = float4x4(translation: float3(0, y, -2.0)) * .rotationZ(.pi / 2)
                b.addCylinder(base: float3(0, -2.7, 0), height: 5.4, r0: 0.2, r1: 0.2, segments: 6, color: wood, caps: false)
                b.transform = float4x4(translation: float3(0, y, 2.0)) * .rotationZ(.pi / 2)
                b.addCylinder(base: float3(0, -2.7, 0), height: 5.4, r0: 0.2, r1: 0.2, segments: 6, color: wood, caps: false)
            }
            b.transform = .identity
            b.addBox(center: float3(0.6, 1.1, -2.2), size: float3(1.0, 2.0, 0.1), color: rgb(0x3A2A1E))
        } else {
            b.addBox(center: float3(0, 1.5, 0), size: float3(5.2, 3, 4.2), color: wood)
        }
        let n1 = simd_normalize(float3(0, 2.6, -1.6)), n2 = simd_normalize(float3(0, 2.6, 1.6))
        b.addQuad(float3(-3, 3, -2.6), float3(3, 3, -2.6), float3(3, 4.6, 0), float3(-3, 4.6, 0), normal: n1, color: roof)
        b.addQuad(float3(-3, 3, 2.6), float3(-3, 4.6, 0), float3(3, 4.6, 0), float3(3, 3, 2.6), normal: n2, color: scaleColor(roof, 0.85))
        b.addTriangle(float3(-2.6, 3, -2.2), float3(-2.6, 3, 2.2), float3(-2.6, 4.5, 0), color: wood, inside: float3(0, 3, 0))
        b.addTriangle(float3(2.6, 3, -2.2), float3(2.6, 3, 2.2), float3(2.6, 4.5, 0), color: wood, inside: float3(0, 3, 0))
        b.addBox(center: float3(1.8, 4.4, 0.8), size: float3(0.6, 1.4, 0.6), color: stoneDark)
    }

    static func cairn(_ b: inout MeshBuilder) {
        var y: Float = 0
        for i in 0..<6 {
            let r = 0.7 - Float(i) * 0.1
            b.addIcosphere(center: float3(Float(i % 2) * 0.06, y + r * 0.45, 0), radius: float3(r, r * 0.55, r * 0.9), subdivisions: 0,
                           color: scaleColor(stone, 0.9 + Float(i % 3) * 0.08), jitter: 0.15, seed: UInt32(i + 30))
            y += r * 0.85
        }
        b.addBox(center: float3(0, y + 0.2, 0), size: float3(0.08, 0.6, 0.08), color: plankDark)
        b.addQuad(float3(0.04, y + 0.45, 0), float3(0.5, y + 0.38, 0), float3(0.5, y + 0.2, 0), float3(0.04, y + 0.25, 0),
                  normal: float3(0, 0, 1), color: rgb(0xC83A2A))
    }

    static func tower(_ b: inout MeshBuilder) {
        let wood = rgb(0x5E4632)
        for x: Float in [-1.8, 1.8] { for z: Float in [-1.8, 1.8] {
            b.transform = float4x4(translation: float3(x, 0, z)) * .rotationX(z * -0.03) * .rotationZ(x * 0.03)
            b.addCylinder(base: .zero, height: 10, r0: 0.22, r1: 0.18, segments: 6, color: wood, caps: false)
        } }
        b.transform = .identity
        for y: Float in [3, 6] {
            b.addBox(center: float3(0, y, -1.8), size: float3(3.8, 0.15, 0.15), color: wood)
            b.addBox(center: float3(0, y, 1.8), size: float3(3.8, 0.15, 0.15), color: wood)
            b.addBox(center: float3(-1.8, y, 0), size: float3(0.15, 0.15, 3.8), color: wood)
            b.addBox(center: float3(1.8, y, 0), size: float3(0.15, 0.15, 3.8), color: wood)
        }
        b.addBox(center: float3(0, 10, 0), size: float3(4.4, 0.3, 4.4), color: plank)
        b.addBox(center: float3(0, 10.5, -2.1), size: float3(4.4, 0.9, 0.12), color: plankDark)
        b.addBox(center: float3(0, 10.5, 2.1), size: float3(4.4, 0.9, 0.12), color: plankDark)
        b.addBox(center: float3(-2.1, 10.5, 0), size: float3(0.12, 0.9, 4.4), color: plankDark)
        // Brazier (empty until lit).
        b.addCylinder(base: float3(0, 10.15, 0), height: 0.8, r0: 0.6, r1: 0.9, segments: 8, color: rgb(0x3A3A3E))
        // Ladder.
        for y in stride(from: Float(0.5), through: 9.5, by: 0.6) {
            b.addBox(center: float3(0, y, 2.0), size: float3(0.8, 0.07, 0.07), color: wood)
        }
    }

    static func wreck(_ b: inout MeshBuilder) {
        let hull = rgb(0x5A4230)
        b.transform = .rotationZ(0.35)
        for k in 0..<8 {
            let z = -4.5 + Float(k) * 1.25
            b.addBox(center: float3(0, 0.8, z), size: float3(0.15, 2.2 - abs(z) * 0.15, 1.1), color: k % 2 == 0 ? hull : scaleColor(hull, 0.85))
        }
        b.transform = .identity
        for k in 0..<5 {
            let z = -4 + Float(k) * 2
            b.transform = float4x4(translation: float3(0.2, 0.4, z)) * .rotationZ(-0.9)
            b.addCylinder(base: .zero, height: 2.4, r0: 0.1, r1: 0.08, segments: 4, color: plankDark, caps: false)
        }
        b.transform = float4x4(translation: float3(-1, 0.3, 1)) * .rotationX(1.3) * .rotationZ(0.2)
        b.addCylinder(base: .zero, height: 6, r0: 0.14, r1: 0.1, segments: 5, color: plankDark)
        b.transform = .identity
    }

    // MARK: Building pieces (dynamic objects)

    static func piece(_ kind: PieceKind, _ b: inout MeshBuilder) {
        switch kind {
        case .foundation:
            b.addBox(center: float3(0, -0.15, 0), size: float3(3, 0.3, 3), color: plank, topColor: rgb(0xA8845C))
            for x: Float in [-1.35, 1.35] { for z: Float in [-1.35, 1.35] {
                b.addBox(center: float3(x, -1.2, z), size: float3(0.3, 2.2, 0.3), color: plankDark)
            } }
            for k in 0..<6 { b.addBox(center: float3(-1.25 + Float(k) * 0.5, 0.005, 0), size: float3(0.03, 0.01, 2.95), color: plankDark) }
        case .wall, .door, .window:
            let logs = 7
            for k in 0..<logs {
                let y = 0.22 + Float(k) * 0.42
                if kind == .door && y < 2.3 && k < logs - 1 {
                    b.addBox(center: float3(-1.05, y, 0), size: float3(0.9, 0.4, 0.26), color: k % 2 == 0 ? plank : scaleColor(plank, 0.9))
                    b.addBox(center: float3(1.05, y, 0), size: float3(0.9, 0.4, 0.26), color: k % 2 == 0 ? plank : scaleColor(plank, 0.9))
                    continue
                }
                if kind == .window && k >= 2 && k <= 4 {
                    b.addBox(center: float3(-1.0, y, 0), size: float3(1.0, 0.4, 0.26), color: plank)
                    b.addBox(center: float3(1.0, y, 0), size: float3(1.0, 0.4, 0.26), color: plank)
                    continue
                }
                b.transform = float4x4(translation: float3(0, y, 0)) * .rotationZ(.pi / 2)
                b.addCylinder(base: float3(0, -1.55, 0), height: 3.1, r0: 0.21, r1: 0.21, segments: 6, color: k % 2 == 0 ? plank : scaleColor(plank, 0.88))
                b.transform = .identity
            }
            if kind == .window {
                b.addBox(center: float3(0, 1.45, 0), size: float3(1.0, 1.2, 0.05), color: rgb(0xFFC872, emissive: 0.35))
            }
        case .roof:
            let n1 = simd_normalize(float3(0, 1.5, -1)), n2 = simd_normalize(float3(0, 1.5, 1))
            b.addQuad(float3(-1.6, 0, -1.6), float3(1.6, 0, -1.6), float3(1.6, 1.1, 0), float3(-1.6, 1.1, 0), normal: n1, color: rgb(0x6E5A3E))
            b.addQuad(float3(-1.6, 0, 1.6), float3(-1.6, 1.1, 0), float3(1.6, 1.1, 0), float3(1.6, 0, 1.6), normal: n2, color: rgb(0x5E4A32))
            b.addBox(center: float3(0, 0.02, 0), size: float3(3.1, 0.06, 3.1), color: plankDark)
        case .campfire:
            for i in 0..<8 {
                let a = Float(i) / 8 * 2 * .pi
                b.addIcosphere(center: float3(cos(a) * 0.55, 0.1, sin(a) * 0.55), radius: float3(0.17, 0.12, 0.15), subdivisions: 0,
                               color: stone, jitter: 0.2, seed: UInt32(i))
            }
            for i in 0..<4 {
                let a = Float(i) / 4 * 2 * .pi
                b.transform = float4x4(translation: float3(0, 0.05, 0)) * .rotationY(a) * .rotationX(0.8)
                b.addCylinder(base: .zero, height: 0.6, r0: 0.06, r1: 0.04, segments: 4, color: plankDark, caps: false)
            }
            b.transform = .identity
            b.addIcosphere(center: float3(0, 0.05, 0), radius: float3(0.3, 0.05, 0.3), subdivisions: 0, color: rgb(0xFF7A20, emissive: 1.5))
        case .workbench:
            b.addBox(center: float3(0, 0.85, 0), size: float3(1.8, 0.12, 0.9), color: plank)
            for x: Float in [-0.8, 0.8] { for z: Float in [-0.35, 0.35] {
                b.addBox(center: float3(x, 0.4, z), size: float3(0.1, 0.8, 0.1), color: plankDark)
            } }
            b.addBox(center: float3(-0.4, 0.98, 0), size: float3(0.5, 0.14, 0.2), color: stone)
            b.addBox(center: float3(0.4, 0.95, 0.1), size: float3(0.08, 0.08, 0.5), color: rgb(0x8A8A90))
        case .furnace:
            b.addCylinder(base: .zero, height: 1.4, r0: 0.85, r1: 0.6, segments: 8, color: stone)
            b.addCylinder(base: float3(0, 1.4, 0), height: 0.8, r0: 0.3, r1: 0.25, segments: 6, color: stoneDark)
            b.addBox(center: float3(0, 0.45, -0.72), size: float3(0.5, 0.45, 0.1), color: rgb(0xFF7A20, emissive: 1.2))
        case .bed:
            b.addBox(center: float3(0, 0.25, 0), size: float3(1.1, 0.3, 2.1), color: plankDark)
            b.addBox(center: float3(0, 0.45, 0.1), size: float3(1.0, 0.12, 1.8), color: rgb(0x8A6A4A))
            b.addBox(center: float3(0, 0.55, -0.75), size: float3(0.7, 0.12, 0.35), color: rgb(0xD8D0C0))
            b.addBox(center: float3(0, 0.53, 0.35), size: float3(1.02, 0.08, 1.1), color: rgb(0x7A3A2A))
        case .chest:
            b.addBox(center: float3(0, 0.3, 0), size: float3(1.0, 0.6, 0.65), color: plank)
            b.addBox(center: float3(0, 0.66, 0), size: float3(1.02, 0.14, 0.67), color: plankDark)
            for x: Float in [-0.4, 0.4] { b.addBox(center: float3(x, 0.35, 0), size: float3(0.08, 0.66, 0.67), color: rgb(0x5A5A5E)) }
        case .torchStand:
            b.addCylinder(base: .zero, height: 1.6, r0: 0.05, r1: 0.04, segments: 5, color: plankDark)
            b.addCylinder(base: float3(0, 1.6, 0), height: 0.18, r0: 0.07, r1: 0.1, segments: 5, color: rgb(0x3A2A1E))
        case .palisade:
            for k in 0..<6 {
                let x = -1.25 + Float(k) * 0.5
                b.addCylinder(base: float3(x, 0, 0), height: 2.4 + Float(k % 2) * 0.2, r0: 0.17, r1: 0.17, segments: 5, color: k % 2 == 0 ? plank : plankDark, caps: false)
                b.addCylinder(base: float3(x, 2.4 + Float(k % 2) * 0.2, 0), height: 0.35, r0: 0.17, r1: 0, segments: 5, color: plank)
            }
            b.addBox(center: float3(0, 1.6, 0.18), size: float3(3, 0.12, 0.06), color: plankDark)
        }
    }

    // MARK: Held tools and items

    static func tool(_ item: Item, _ b: inout MeshBuilder) {
        let handle = rgb(0x7A5634)
        switch item {
        case .stoneAxe, .ironAxe:
            b.addCylinder(base: float3(0, -0.1, 0), height: 0.7, r0: 0.025, r1: 0.025, segments: 5, color: handle)
            b.addBox(center: float3(0.08, 0.52, 0), size: float3(0.18, 0.14, 0.05), color: item == .ironAxe ? rgb(0xA8AAB0) : stoneDark)
        case .stonePick, .ironPick:
            b.addCylinder(base: float3(0, -0.1, 0), height: 0.7, r0: 0.025, r1: 0.025, segments: 5, color: handle)
            b.addBox(center: float3(0, 0.55, 0), size: float3(0.45, 0.06, 0.06), color: item == .ironPick ? rgb(0xA8AAB0) : stoneDark)
        case .spear:
            b.addCylinder(base: float3(0, -0.6, 0), height: 1.8, r0: 0.022, r1: 0.022, segments: 5, color: handle)
            b.addCylinder(base: float3(0, 1.2, 0), height: 0.22, r0: 0.05, r1: 0, segments: 4, color: rgb(0x30343C))
        case .bow:
            for k in 0..<6 {
                let a0 = (Float(k) / 6 - 0.5) * 1.8, a1 = (Float(k + 1) / 6 - 0.5) * 1.8
                let p0 = float3(0, sin(a0) * 0.6, -cos(a0) * 0.25 + 0.25), p1 = float3(0, sin(a1) * 0.6, -cos(a1) * 0.25 + 0.25)
                let d = p1 - p0
                b.transform = float4x4(translation: p0) * .rotationX(atan2(d.z, d.y))
                b.addCylinder(base: .zero, height: simd_length(d), r0: 0.02, r1: 0.02, segments: 4, color: handle, caps: false)
            }
            b.transform = .identity
            b.addBox(center: float3(0, 0, 0.25 - 0.25 * cos(0.9)), size: float3(0.005, 1.56, 0.005), color: rgb(0xE0E0D0))
        case .torch:
            b.addCylinder(base: float3(0, -0.2, 0), height: 0.6, r0: 0.03, r1: 0.04, segments: 5, color: handle)
            b.addCylinder(base: float3(0, 0.4, 0), height: 0.12, r0: 0.05, r1: 0.06, segments: 5, color: rgb(0x3A2A1E))
        default:
            b.addBox(center: .zero, size: float3(repeating: 0.2), color: plank)
        }
    }

    /// An arrow pointing along -Z, centred on its middle.
    static func arrow(_ b: inout MeshBuilder) {
        b.transform = .rotationX(-.pi / 2)
        b.addCylinder(base: float3(0, -0.35, 0), height: 0.7, r0: 0.012, r1: 0.012, segments: 4, color: rgb(0x8A6A48), caps: false)
        b.addCylinder(base: float3(0, 0.35, 0), height: 0.09, r0: 0.028, r1: 0, segments: 4, color: rgb(0x30343C))
        for k in 0..<3 {
            let a = Float(k) / 3 * 2 * .pi
            b.addBox(center: float3(cos(a) * 0.025, -0.28, sin(a) * 0.025), size: float3(0.006, 0.12, 0.04), color: rgb(0xE8E0D0))
        }
        b.transform = .identity
    }

    /// The rescue ship that answers the signal fires (bow towards -Z).
    static func ship(_ b: inout MeshBuilder) {
        let hull = rgb(0x2A2626), stripe = rgb(0xB0382A), deck = rgb(0x8A6A48), sail = rgb(0xE8E0CC)
        b.addBox(center: float3(0, 1.3, 0.5), size: float3(5, 2.6, 17), color: hull)
        b.addBox(center: float3(0, 1.4, -9.5), size: float3(3.6, 2.4, 3), color: hull)
        b.addBox(center: float3(0, 1.6, -11.9), size: float3(1.8, 2.0, 2), color: hull)
        b.addBox(center: float3(0, 2.45, 0.5), size: float3(5.06, 0.3, 17.06), color: stripe)
        b.addBox(center: float3(0, 2.66, -0.5), size: float3(4.7, 0.12, 21), color: deck)
        b.addBox(center: float3(0, 3.7, 6.2), size: float3(3.8, 2.0, 3.6), color: rgb(0xD8CFBE))
        b.addBox(center: float3(0, 4.8, 6.2), size: float3(4.1, 0.2, 3.9), color: rgb(0x4A3A2E))
        let masts: [(z: Float, h: Float)] = [(-3.5, 15), (3, 12)]
        for m in masts {
            b.addCylinder(base: float3(0, 2.7, m.z), height: m.h, r0: 0.22, r1: 0.13, segments: 6, color: deck)
            b.addBox(center: float3(0, 2.7 + m.h * 0.55, m.z + 0.25), size: float3(6.2, m.h * 0.55, 0.12), color: sail)
            b.addBox(center: float3(0, 2.7 + m.h * 0.84, m.z), size: float3(6.8, 0.14, 0.14), color: deck)
        }
        b.addBox(center: float3(0, 5.2, 8.1), size: float3(0.35, 0.35, 0.35), color: rgb(0xFFD080, emissive: 2.5))
        b.addBox(center: float3(0, 6.0, -12.4), size: float3(0.3, 0.3, 0.3), color: rgb(0xFFD080, emissive: 2.5))
    }

    static func flameCore(_ b: inout MeshBuilder) {
        b.addIcosphere(center: float3(0, 0.25, 0), radius: float3(0.22, 0.4, 0.22), subdivisions: 1, color: float4(1, 0.6, 0.2, 1))
    }

    static func ghostCube(_ b: inout MeshBuilder) {
        b.addBox(center: float3(0, 0.5, 0), size: float3(1, 1, 1), color: float4(1, 1, 1, 0))
    }
}
