import Foundation
import simd

// MARK: Hulls

/// Per-hull multipliers on the upgrade tables, plus the fixed weapon figures.
struct HullTraits {
    var speed: Float = 1, accel: Float = 1, turn: Float = 1
    var hull: Float = 1, shield: Float = 1, laser: Float = 1
    var cargo: Float = 1, cruise: Float = 1
    var fireInterval: Float = 0.15
    var missiles = 8
}

/// The ships sold at station hangars. Every pilot starts in the Alcyon.
enum HullModel: Int, CaseIterable, Identifiable {
    case alcyon, mistral, bastion, albatros

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .alcyon: return "Alcyon"
        case .mistral: return "Mistral"
        case .bastion: return "Bastion"
        case .albatros: return "Albatros"
        }
    }

    /// « l'Alcyon », « le Mistral »…
    var withArticle: String { self == .alcyon ? "l'Alcyon" : "le \(name)" }
    /// « de l'Alcyon », « du Mistral »…
    var ofName: String { self == .alcyon ? "de l'Alcyon" : "du \(name)" }

    var kind: String {
        switch self {
        case .alcyon: return "Chasseur polyvalent"
        case .mistral: return "Intercepteur"
        case .bastion: return "Canonnière lourde"
        case .albatros: return "Explorateur-cargo"
        }
    }

    var blurb: String {
        switch self {
        case .alcyon:
            return "Le chasseur de vos débuts : correct partout, brillant nulle part. Les mécaniciens de Port-Aube le démontent les yeux fermés."
        case .mistral:
            return "Une aiguille de 23 mètres autour d'un seul gros réacteur. Trois canons à cadence rapide, des virages secs, mais une coque qui n'aime pas les coups."
        case .bastion:
            return "Quatre canons lourds sur sponsons et un blindage de croiseur. Il tourne comme une enclume, emporte quatorze missiles et ne recule devant personne."
        case .albatros:
            return "Trente mètres d'envergure, six modules de fret et un moteur de croisière gonflé : le vaisseau des longues routes entre l'Aube et le Givre."
        }
    }

    var price: Int {
        switch self {
        case .alcyon: return 0
        case .mistral: return 18_000
        case .bastion: return 34_000
        case .albatros: return 24_000
        }
    }

    var traits: HullTraits {
        switch self {
        case .alcyon:
            return HullTraits()
        case .mistral:
            return HullTraits(speed: 1.22, accel: 1.3, turn: 1.25, hull: 0.8, shield: 0.9, laser: 0.85,
                              cargo: 0.6, cruise: 1.15, fireInterval: 0.1, missiles: 8)
        case .bastion:
            return HullTraits(speed: 0.82, accel: 0.75, turn: 0.78, hull: 1.9, shield: 1.6, laser: 1.3,
                              cargo: 1, cruise: 0.9, fireInterval: 0.17, missiles: 14)
        case .albatros:
            return HullTraits(speed: 0.95, accel: 0.85, turn: 0.9, hull: 1.25, shield: 1.1, laser: 0.8,
                              cargo: 2.5, cruise: 1.6, fireInterval: 0.18, missiles: 6)
        }
    }

    /// Engine nozzles in ship space (nose towards -Z, metres).
    var engines: [float3] {
        switch self {
        case .alcyon: return [float3(-2.4, 0.2, 8.6), float3(2.4, 0.2, 8.6)]
        case .mistral: return [float3(0, 0.05, 9.5), float3(-2.3, -0.15, 8.5), float3(2.3, -0.15, 8.5)]
        case .bastion: return [float3(-1.6, 0.9, 13.1), float3(1.6, 0.9, 13.1), float3(-1.6, -0.9, 13.1), float3(1.6, -0.9, 13.1)]
        case .albatros: return [float3(-5.2, 0.35, 12.7), float3(5.2, 0.35, 12.7), float3(0, 0.2, 13.8)]
        }
    }

    /// Gun muzzles, fired in turn.
    var guns: [float3] {
        switch self {
        case .alcyon: return [float3(-4.6, -0.4, -4), float3(4.6, -0.4, -4)]
        case .mistral: return [float3(0, -0.45, -11.8), float3(-3.6, -0.3, -2.0), float3(3.6, -0.3, -2.0)]
        case .bastion: return [float3(-4.3, -0.4, -14.4), float3(5.5, -0.4, -14.4), float3(-5.5, -0.4, -14.4), float3(4.3, -0.4, -14.4)]
        case .albatros: return [float3(-1.9, -0.75, -9.3), float3(1.9, -0.75, -9.3)]
        }
    }

    /// Collision sphere.
    var radius: Float {
        switch self {
        case .alcyon: return 11
        case .mistral: return 11.5
        case .bastion: return 14
        case .albatros: return 16
        }
    }

    /// How far back the chase camera sits, compared with the Alcyon.
    var cameraScale: Float {
        switch self {
        case .alcyon: return 1
        case .mistral: return 1.05
        case .bastion: return 1.25
        case .albatros: return 1.4
        }
    }

    var flameSize: Float {
        switch self {
        case .alcyon, .mistral: return 1
        case .bastion: return 0.95
        case .albatros: return 1.05
        }
    }

    /// Right half of the top view (x ≥ 0, z towards the tail), for the hangar's blueprints.
    var outline: [float2] {
        switch self {
        case .alcyon:
            return [float2(0, -10), float2(1.0, -5), float2(1.6, -1), float2(8.0, 4.9), float2(8.5, 4.9), float2(8.5, 7.4),
                    float2(3.6, 6.9), float2(3.6, 9.2), float2(1.2, 9.2), float2(0, 8.2)]
        case .mistral:
            return [float2(0, -13.5), float2(0.55, -10), float2(0.75, -8.4), float2(2.4, -6.6), float2(2.4, -6.0), float2(1.0, -5.8),
                    float2(1.2, -3), float2(6.4, 5.4), float2(6.65, 5.4), float2(6.65, 7.4), float2(3.1, 7.5), float2(3.1, 8.7),
                    float2(1.5, 8.7), float2(1.15, 9.7), float2(0, 9.7)]
        case .bastion:
            return [float2(0, -15.2), float2(1.3, -13.2), float2(2.6, -10), float2(3.7, -8.5), float2(3.98, -8.5), float2(3.98, -14.3),
                    float2(4.62, -14.3), float2(4.62, -8.5), float2(5.18, -8.5), float2(5.18, -14.3), float2(5.82, -14.3),
                    float2(5.82, -8.5), float2(6.1, -8.5), float2(6.1, 0.8), float2(10.2, 3.2), float2(10.7, 3.2), float2(10.7, 6.8),
                    float2(6.1, 6.85), float2(3.2, 7.0), float2(3.0, 9.4), float2(2.9, 9.4), float2(2.9, 12.6), float2(2.6, 13.3),
                    float2(0, 13.3)]
        case .albatros:
            return [float2(0, -15), float2(1.3, -12), float2(2.0, -8), float2(2.1, -4), float2(1.5, -0.5), float2(3.5, -0.15),
                    float2(3.5, 2.6), float2(15.0, 6.8), float2(15.2, 6.8), float2(15.2, 8.6), float2(6.15, 9.04), float2(6.15, 12.9),
                    float2(4.25, 12.9), float2(4.25, 9.1), float2(3.5, 9.15), float2(3.5, 11.35), float2(1.1, 11.35), float2(1.1, 13.4),
                    float2(0.9, 14.0), float2(0, 14.0)]
        }
    }

    /// Cockpit position in the top view.
    var cockpit: float2 {
        switch self {
        case .alcyon: return float2(0, -3)
        case .mistral: return float2(0, -4.5)
        case .bastion: return float2(0, -7.2)
        case .albatros: return float2(0, -10.5)
        }
    }

    func build(_ p: inout PaintBuilder) {
        switch self {
        case .alcyon: HullShapes.alcyon(&p)
        case .mistral: HullShapes.mistral(&p)
        case .bastion: HullShapes.bastion(&p)
        case .albatros: HullShapes.albatros(&p)
        }
    }
}

/// Mesh indices of one hull, one per paint layer.
struct PaintedHull {
    var bare = 0, main = 0, accent = 0, glass = 0
}

// MARK: Liveries

/// A paint scheme for the player's hull: main colour, accent colour and engine flame.
struct Livery {
    enum Trophy {
        case leviathan, heart

        var requirement: String {
            switch self {
            case .leviathan: return "Trophée : envoyez Le Léviathan par le fond pour la débloquer."
            case .heart: return "Trophée : atteignez l'Œil, au cœur de la galaxie, pour la débloquer."
            }
        }
    }

    let name: String
    let main: UInt32
    let accent: UInt32
    let flame: float3
    let price: Int
    var trophy: Trophy? = nil

    static let all: [Livery] = [
        Livery(name: "Alcyon", main: 0xD8DDE4, accent: 0x2E6FD8, flame: float3(0.45, 0.75, 1.0), price: 0),
        Livery(name: "Braise", main: 0x3A3D44, accent: 0xFF6A1F, flame: float3(1.0, 0.55, 0.2), price: 2500),
        Livery(name: "Corsaire", main: 0x2C2C33, accent: 0xD0162E, flame: float3(1.0, 0.3, 0.3), price: 2500),
        Livery(name: "Lagon", main: 0x1E8C8C, accent: 0xF4E9CF, flame: float3(0.4, 1.0, 0.85), price: 2500),
        Livery(name: "Aurore", main: 0xEDE8F5, accent: 0xA44BE0, flame: float3(0.8, 0.5, 1.0), price: 3000),
        Livery(name: "Sable d'or", main: 0xCDAE72, accent: 0x4A372C, flame: float3(1.0, 0.8, 0.45), price: 3000),
        Livery(name: "Givre", main: 0xC8E8F6, accent: 0x2D5F8A, flame: float3(0.6, 0.9, 1.0), price: 3000),
        Livery(name: "Amiral", main: 0x23365E, accent: 0xE2B24C, flame: float3(1.0, 0.85, 0.5), price: 4500),
        Livery(name: "Trophée du Léviathan", main: 0x5A3528, accent: 0xFF3A1E, flame: float3(1.0, 0.35, 0.15), price: 0,
               trophy: .leviathan),
        Livery(name: "Horizon de l'Œil", main: 0x2A2733, accent: 0xFFC46B, flame: float3(1.0, 0.75, 0.4), price: 0, trophy: .heart),
    ]

    var mainTint: float4 { rgb(main) }
    var accentTint: float4 { rgb(accent) }
}

// MARK: Paint layers

enum HullColor {
    /// Paint layers are white and take the livery's colour at draw time.
    static let paint = float4(1, 1, 1, 0)
    static let metal = rgb(0x3A424C)
    static let gunmetal = rgb(0x262B31)
    static let nozzle = rgb(0x1A1E22)
    static let steel = rgb(0x9AA3AD)
    static let glass = rgb(0x7FC4FF, emissive: 0.35)
}

/// Builds a hull in four layers so the paint shop can recolour it at draw time:
/// bare metal keeps its colours, main and accent paint take the livery's tint, glass glows.
/// Closures passed to `on` must not touch the builder itself.
struct PaintBuilder {
    enum Part { case bare, main, accent, glass }

    var bare = MeshBuilder()
    var main = MeshBuilder()
    var accent = MeshBuilder()
    var glass = MeshBuilder()
    var transform: float4x4 = .identity {
        didSet {
            bare.transform = transform
            main.transform = transform
            accent.transform = transform
            glass.transform = transform
        }
    }

    mutating func on(_ part: Part, _ build: (inout MeshBuilder) -> Void) {
        switch part {
        case .bare: build(&bare)
        case .main: build(&main)
        case .accent: build(&accent)
        case .glass: build(&glass)
        }
    }

    /// Two flat triangles; normals point away from `inside`.
    mutating func quad(_ a: float3, _ b: float3, _ c: float3, _ d: float3, part: Part, color: float4, inside: float3) {
        on(part) { m in
            m.addTriangle(a, b, c, color: color, inside: inside)
            m.addTriangle(a, c, d, color: color, inside: inside)
        }
    }

    /// Skins consecutive cross-sections (same point count, going round the hull) with flat facets.
    /// Facets that face up or sideways go to `top`, the belly to `bottom`. A one-point section makes a pointed end.
    mutating func loft(_ sections: [[float3]], top: Part = .main, bottom: Part = .bare,
                       topColor: float4 = HullColor.paint, bottomColor: float4 = HullColor.metal, split: Float = -0.35) {
        guard sections.count > 1 else { return }
        for k in 0..<(sections.count - 1) {
            let s0 = sections[k], s1 = sections[k + 1]
            guard !s0.isEmpty, !s1.isEmpty else { continue }
            let n = max(s0.count, s1.count)
            let c = (HullShapes.centroid(s0) + HullShapes.centroid(s1)) * 0.5
            for j in 0..<n {
                let a = s0[j % s0.count], b = s0[(j + 1) % s0.count]
                let d = s1[j % s1.count], e = s1[(j + 1) % s1.count]
                let out = (a + b + d + e) * 0.25 - c
                let up = out.y / max(simd_length(out), 1e-4)
                let isTop = up > split
                let color = isTop ? topColor : bottomColor
                let pointedStart = s0.count == 1, pointedEnd = s1.count == 1
                on(isTop ? top : bottom) { m in
                    if !pointedStart { m.addTriangle(a, b, e, color: color, inside: c) }
                    if !pointedEnd { m.addTriangle(a, e, d, color: color, inside: c) }
                }
            }
        }
    }

    /// Closes a cross-section with a fan of triangles.
    mutating func cap(_ section: [float3], part: Part, color: float4, inside: float3) {
        guard section.count > 2 else { return }
        let c = HullShapes.centroid(section)
        on(part) { m in
            for j in 0..<section.count {
                m.addTriangle(c, section[j], section[(j + 1) % section.count], color: color, inside: inside)
            }
        }
    }

    /// A thin double-faced plate: fins, winglets.
    mutating func plate(_ a: float3, _ b: float3, _ c: float3, part: Part, color: float4, thickness: Float = 0.1) {
        let cr = simd_cross(b - a, c - a)
        let len = simd_length(cr)
        guard len > 1e-6 else { return }
        let o = cr / len * (thickness * 0.5)
        let mid = (a + b + c) / 3
        on(part) { m in
            m.addTriangle(a + o, b + o, c + o, color: color, inside: mid)
            m.addTriangle(a - o, b - o, c - o, color: color, inside: mid)
        }
    }

    /// A wing slab from four top corners (root front, tip front, tip back, root back), `thickness` deep.
    mutating func slab(_ r0: float3, _ t0: float3, _ t1: float3, _ r1: float3, thickness: Float,
                       top: Part = .main, topColor: float4 = HullColor.paint,
                       bottom: Part = .bare, bottomColor: float4 = HullColor.metal) {
        let o = float3(0, -thickness, 0)
        let c = (r0 + t0 + t1 + r1) * 0.25 + o * 0.5
        quad(r0, t0, t1, r1, part: top, color: topColor, inside: c)
        quad(r0 + o, t0 + o, t1 + o, r1 + o, part: bottom, color: bottomColor, inside: c)
        quad(r0, t0, t0 + o, r0 + o, part: bottom, color: bottomColor, inside: c)
        quad(t0, t1, t1 + o, t0 + o, part: bottom, color: bottomColor, inside: c)
        quad(t1, r1, r1 + o, t1 + o, part: bottom, color: bottomColor, inside: c)
    }

    /// A frustum from `a` (radius r0) to `b` (radius r1).
    mutating func tube(from a: float3, to b: float3, r0: Float, r1: Float, segments: Int = 10,
                       part: Part, color: float4, caps: Bool = true) {
        let axis = b - a
        let len = simd_length(axis)
        guard len > 1e-4 else { return }
        let saved = transform
        transform = saved * float4x4(translation: a) * float4x4(simd_quatf(from: float3(0, 1, 0), to: axis / len))
        on(part) { m in
            m.addCylinder(base: .zero, height: len, r0: r0, r1: r1, segments: segments, color: color, caps: caps)
        }
        transform = saved
    }
}

// MARK: Hull geometry

enum HullShapes {
    static func centroid(_ pts: [float3]) -> float3 {
        guard !pts.isEmpty else { return .zero }
        return pts.reduce(float3.zero, +) / Float(pts.count)
    }

    /// Hexagonal cross-section at `z`: a ridge on top, flat flanks, a keel below.
    static func hex(_ z: Float, w: Float, up: Float, down: Float, y: Float = 0, shoulder: Float = 0.45) -> [float3] {
        [float3(0, y + up, z), float3(w, y + up * shoulder, z), float3(w, y - down * shoulder, z),
         float3(0, y - down, z), float3(-w, y - down * shoulder, z), float3(-w, y + up * shoulder, z)]
    }

    /// A canopy: a faceted bubble from the nose point `f` over the ridge `t` to `back`, edged at `l` / `r`.
    static func canopy(_ p: inout PaintBuilder, f: float3, side: float3, t: float3, back: float3) {
        let l = float3(-side.x, side.y, side.z), r = side
        let c = float3(0, (f.y + back.y) * 0.5 - 0.6, (f.z + back.z) * 0.5)
        let glass = HullColor.glass
        p.on(.glass) { m in
            m.addTriangle(f, l, t, color: glass, inside: c)
            m.addTriangle(f, t, r, color: glass, inside: c)
            m.addTriangle(l, back, t, color: glass, inside: c)
            m.addTriangle(t, back, r, color: glass, inside: c)
        }
    }

    /// The starting fighter: a wedge fuselage, swept wings and twin nacelles.
    static func alcyon(_ p: inout PaintBuilder) {
        let paint = HullColor.paint, metal = HullColor.metal
        let nose = float3(0, 0, -10), top = float3(0, 1.6, 2), bottom = float3(0, -1.2, 2)
        let lt = float3(-2.2, 0.4, 7.5), rt = float3(2.2, 0.4, 7.5), lb = float3(-2.0, -0.9, 7.5), rb = float3(2.0, -0.9, 7.5)
        let tail = float3(0, 1.2, 8.2)
        let c = float3(0, 0, 2)
        p.on(.main) { m in
            m.addTriangle(nose, top, lt, color: paint, inside: c)
            m.addTriangle(nose, rt, top, color: paint, inside: c)
            m.addTriangle(nose, lt, lb, color: paint, inside: c)
            m.addTriangle(nose, rb, rt, color: paint, inside: c)
            m.addTriangle(top, tail, lt, color: paint, inside: c)
            m.addTriangle(top, rt, tail, color: paint, inside: c)
        }
        p.on(.bare) { m in
            m.addTriangle(nose, lb, bottom, color: metal, inside: c)
            m.addTriangle(nose, bottom, rb, color: metal, inside: c)
            m.addTriangle(lt, tail, rt, color: metal, inside: c)
            m.addTriangle(lb, rb, bottom, color: metal, inside: c)
            m.addTriangle(lt, rt, rb, color: metal, inside: c)
            m.addTriangle(lt, rb, lb, color: metal, inside: c)
        }
        for s: Float in [-1, 1] {
            let root0 = float3(1.6 * s, -0.2, -1), root1 = float3(2.0 * s, -0.2, 6.5)
            let tip0 = float3(8.0 * s, -0.6, 5.0), tip1 = float3(8.4 * s, -0.6, 7.2)
            let drop = float3(0, -0.32, 0)
            p.on(.main) { m in m.addQuad(root0, tip0, tip1, root1, normal: float3(0, 1, 0), color: paint) }
            p.on(.bare) { m in
                m.addQuad(root0 + drop, tip0 + drop, tip1 + drop, root1 + drop, normal: float3(0, -1, 0), color: metal)
                m.addBox(center: float3(4.6 * s, -0.4, -2.5), size: float3(0.4, 0.4, 4), color: metal)
            }
            p.on(.accent) { m in
                m.addBox(center: float3(8.2 * s, -0.4, 6.1), size: float3(0.6, 0.7, 2.6), color: paint)
                m.addBox(center: float3(4.0 * s, -0.25, 3.4), size: float3(3.2, 0.12, 0.5), color: paint)
            }
            p.tube(from: float3(2.4 * s, 0.2, 5.0), to: float3(2.4 * s, 0.2, 9.0), r0: 1.0, r1: 1.2, part: .bare, color: metal)
            p.tube(from: float3(2.4 * s, 0.2, 8.8), to: float3(2.4 * s, 0.2, 9.2), r0: 1.25, r1: 0.9, part: .bare, color: HullColor.nozzle)
            p.tube(from: float3(2.4 * s, 0.2, 4.6), to: float3(2.4 * s, 0.2, 5.1), r0: 0.55, r1: 1.0, part: .accent, color: paint)
        }
        p.plate(float3(0, 1.4, 3), float3(0, 3.4, 7.6), float3(0, 1.2, 8), part: .accent, color: paint, thickness: 0.12)
        canopy(&p, f: float3(0, 0.3, -6.5), side: float3(0.9, 1.0, -1.5), t: float3(0, 1.75, -0.5), back: float3(0, 1.55, 1.2))
    }

    /// The interceptor: a needle around one big reactor, delta wings, canards and two small pods.
    static func mistral(_ p: inout PaintBuilder) {
        let paint = HullColor.paint, metal = HullColor.metal
        let tailSection = hex(9, w: 1.1, up: 0.85, down: 0.8)
        p.loft([
            [float3(0, -0.05, -13.5)],
            hex(-10, w: 0.55, up: 0.45, down: 0.4),
            hex(-6, w: 1.0, up: 0.85, down: 0.7),
            hex(-2, w: 1.35, up: 1.15, down: 0.9),
            hex(3, w: 1.5, up: 1.25, down: 1.0),
            hex(7, w: 1.35, up: 1.05, down: 0.95),
            tailSection,
        ])
        p.cap(tailSection, part: .bare, color: metal, inside: float3(0, 0, 7))
        // A painted band behind the nose.
        let grow = float3(1.06, 1.06, 1)
        p.loft([hex(-6.9, w: 0.9, up: 0.76, down: 0.63).map { $0 * grow }, hex(-6.1, w: 0.99, up: 0.84, down: 0.69).map { $0 * grow }],
               top: .accent, bottom: .accent)
        // Main reactor and the chin gun.
        p.tube(from: float3(0, 0.05, 8.7), to: float3(0, 0.05, 9.7), r0: 0.95, r1: 1.15, segments: 12, part: .bare, color: HullColor.nozzle)
        p.tube(from: float3(0, -0.45, -8.0), to: float3(0, -0.45, -11.7), r0: 0.16, r1: 0.12, segments: 6, part: .bare, color: HullColor.gunmetal)
        // Dorsal fin.
        p.plate(float3(0, 1.1, 0.5), float3(0, 1.85, 7.8), float3(0, 1.0, 8.4), part: .accent, color: paint, thickness: 0.12)
        for s: Float in [-1, 1] {
            // Delta wing with a winglet.
            p.slab(float3(1.2 * s, 0, -3), float3(6.4 * s, -0.35, 5.4), float3(6.4 * s, -0.35, 7.3), float3(1.2 * s, 0, 7.6), thickness: 0.28)
            p.plate(float3(6.5 * s, -0.4, 4.7), float3(6.65 * s, 1.5, 7.6), float3(6.5 * s, -0.4, 7.4), part: .accent, color: paint, thickness: 0.12)
            // Canard.
            p.slab(float3(0.6 * s, -0.05, -8.4), float3(2.4 * s, -0.2, -6.6), float3(2.4 * s, -0.2, -6.0), float3(0.8 * s, -0.05, -5.8),
                   thickness: 0.12, top: .accent)
            // Engine pod.
            p.tube(from: float3(2.3 * s, -0.15, 2.0), to: float3(2.3 * s, -0.15, 8.1), r0: 0.55, r1: 0.8, part: .main, color: paint)
            p.tube(from: float3(2.3 * s, -0.15, 8.0), to: float3(2.3 * s, -0.15, 8.7), r0: 0.82, r1: 0.92, part: .bare, color: HullColor.nozzle)
            p.tube(from: float3(2.3 * s, -0.15, 1.5), to: float3(2.3 * s, -0.15, 2.1), r0: 0.25, r1: 0.56, part: .accent, color: paint)
            // Wing gun.
            p.tube(from: float3(3.6 * s, -0.3, 1.6), to: float3(3.6 * s, -0.3, -1.9), r0: 0.2, r1: 0.14, segments: 6, part: .bare, color: HullColor.gunmetal)
        }
        canopy(&p, f: float3(0, 0.66, -8.2), side: float3(0.62, 0.72, -4.2), t: float3(0, 1.5, -3.6), back: float3(0, 1.2, -0.8))
    }

    /// The gunship: an armoured wedge, two sponsons with twin heavy barrels, stub wings and four nozzles.
    static func bastion(_ p: inout PaintBuilder) {
        let paint = HullColor.paint, metal = HullColor.metal
        let s0: [float3] = [float3(0, -0.3, -15.2)]
        let s1 = hex(-13.2, w: 1.3, up: 0.6, down: 0.7, y: -0.2)
        let s2 = hex(-10, w: 2.6, up: 1.4, down: 1.3)
        let s3 = hex(-4, w: 3.2, up: 2.0, down: 1.6)
        let s4 = hex(4, w: 3.3, up: 2.1, down: 1.7)
        let s5 = hex(9.5, w: 3.0, up: 1.9, down: 1.6)
        p.loft([s0, s1, s2], top: .accent)
        p.loft([s2, s3, s4, s5])
        // Engine block and nozzles.
        p.on(.bare) { m in m.addBox(center: float3(0, 0, 11.0), size: float3(5.8, 3.8, 3.2), color: metal) }
        let nozzles: [float2] = [float2(-1.6, 0.9), float2(1.6, 0.9), float2(-1.6, -0.9), float2(1.6, -0.9)]
        for n in nozzles {
            p.tube(from: float3(n.x, n.y, 12.5), to: float3(n.x, n.y, 13.3), r0: 0.8, r1: 0.95, part: .bare, color: HullColor.nozzle)
        }
        // Dorsal hump with a sensor mast.
        p.on(.main) { m in m.addBox(center: float3(0, 2.25, 3.5), size: float3(2.4, 0.9, 5.0), color: paint) }
        p.on(.accent) { m in m.addBox(center: float3(0, 2.72, 3.5), size: float3(2.45, 0.08, 1.2), color: paint) }
        p.on(.bare) { m in m.addCylinder(base: float3(0, 2.6, 5.4), height: 1.8, r0: 0.08, r1: 0.05, segments: 5, color: HullColor.steel) }
        for s: Float in [-1, 1] {
            // Sponson on a pylon, with two armour bands.
            p.on(.bare) { m in m.addBox(center: float3(3.4 * s, -0.4, -2.2), size: float3(1.2, 1.2, 9), color: metal) }
            p.on(.main) { m in m.addBox(center: float3(4.9 * s, -0.4, -2.2), size: float3(2.4, 2.3, 12.6), color: paint) }
            p.on(.accent) { m in
                m.addBox(center: float3(4.9 * s, -0.4, -6.8), size: float3(2.5, 2.4, 0.9), color: paint)
                m.addBox(center: float3(4.9 * s, -0.4, 2.6), size: float3(2.5, 2.4, 0.9), color: paint)
            }
            for dx: Float in [-0.6, 0.6] {
                let x = 4.9 * s + dx
                p.tube(from: float3(x, -0.4, -8.4), to: float3(x, -0.4, -13.6), r0: 0.34, r1: 0.28, segments: 8, part: .bare, color: HullColor.gunmetal)
                p.tube(from: float3(x, -0.4, -13.6), to: float3(x, -0.4, -14.3), r0: 0.42, r1: 0.42, segments: 8, part: .bare, color: metal)
            }
            // Stub wing, missile rack and two missiles under it.
            p.slab(float3(3.0 * s, -0.5, -1.0), float3(10.2 * s, -0.8, 3.2), float3(10.2 * s, -0.8, 6.8), float3(3.0 * s, -0.5, 7.0), thickness: 0.45)
            p.on(.accent) { m in m.addBox(center: float3(10.35 * s, -0.95, 5.0), size: float3(0.8, 0.9, 4.0), color: paint) }
            for mx: Float in [7.2, 8.5] {
                p.tube(from: float3(mx * s, -1.32, 6.0), to: float3(mx * s, -1.32, 3.2), r0: 0.22, r1: 0.22, segments: 6, part: .bare, color: HullColor.steel)
                p.tube(from: float3(mx * s, -1.32, 3.2), to: float3(mx * s, -1.32, 2.5), r0: 0.22, r1: 0, segments: 6, part: .accent, color: paint)
            }
        }
        canopy(&p, f: float3(0, 1.42, -10.2), side: float3(1.1, 1.4, -7), t: float3(0, 2.4, -6.6), back: float3(0, 2.1, -4.2))
    }

    /// The explorer: a cabin, a spine carrying six cargo pods, long wings with nacelles, a dish and a tall fin.
    static func albatros(_ p: inout PaintBuilder) {
        let paint = HullColor.paint, metal = HullColor.metal
        let cabinEnd = hex(-0.5, w: 1.5, up: 1.3, down: 1.1)
        p.loft([
            [float3(0, 0.1, -15)],
            hex(-12, w: 1.3, up: 1.1, down: 0.9),
            hex(-8, w: 2.0, up: 1.7, down: 1.3),
            hex(-4, w: 2.1, up: 1.8, down: 1.4),
            cabinEnd,
        ])
        p.cap(cabinEnd, part: .bare, color: metal, inside: float3(0, 0, -3))
        // Spine, rear engine and the dish.
        p.on(.main) { m in m.addBox(center: float3(0, 0.2, 6.2), size: float3(2.2, 1.8, 14.4), color: paint) }
        p.tube(from: float3(0, 0.2, 13.3), to: float3(0, 0.2, 14.0), r0: 0.8, r1: 0.9, part: .bare, color: HullColor.nozzle)
        p.on(.bare) { m in m.addCylinder(base: float3(0, 1.0, 2.0), height: 1.0, r0: 0.12, r1: 0.1, segments: 5, color: HullColor.steel) }
        p.transform = float4x4(translation: float3(0, 1.95, 2.0)) * float4x4.rotationX(-0.5)
        p.on(.bare) { m in
            m.addCylinder(base: .zero, height: 0.45, r0: 0.15, r1: 1.3, segments: 14, color: HullColor.steel, caps: false)
        }
        p.transform = .identity
        // Tail fin.
        p.plate(float3(0, 1.0, 7.6), float3(0, 4.8, 12.6), float3(0, 1.0, 13.2), part: .accent, color: paint, thickness: 0.14)
        // Six cargo pods with painted bands and dark hatches.
        for z: Float in [1.6, 5.6, 9.6] {
            for s: Float in [-1, 1] {
                p.on(.main) { m in m.addBox(center: float3(2.3 * s, 0, z), size: float3(2.4, 2.4, 3.5), color: paint) }
                p.on(.accent) { m in m.addBox(center: float3(2.3 * s, 0, z), size: float3(2.5, 0.45, 3.6), color: paint) }
                p.on(.bare) { m in m.addBox(center: float3(2.3 * s, 0, z), size: float3(1.9, 2.5, 2.9), color: metal) }
            }
        }
        for s: Float in [-1, 1] {
            p.slab(float3(3.0 * s, 0.6, 2.4), float3(15.0 * s, 1.1, 6.8), float3(15.0 * s, 1.1, 8.6), float3(3.0 * s, 0.6, 9.2), thickness: 0.32)
            // Navigation lights: red to port, green to starboard.
            let light = s < 0 ? rgb(0xFF3030, emissive: 1.4) : rgb(0x30FF60, emissive: 1.4)
            p.on(.bare) { m in m.addBox(center: float3(15.08 * s, 0.95, 7.7), size: float3(0.32, 0.36, 1.8), color: light) }
            // Nacelle.
            p.tube(from: float3(5.2 * s, 0.35, 5.6), to: float3(5.2 * s, 0.35, 12.2), r0: 0.75, r1: 0.95, part: .main, color: paint)
            p.tube(from: float3(5.2 * s, 0.35, 12.1), to: float3(5.2 * s, 0.35, 12.9), r0: 0.97, r1: 1.05, part: .bare, color: HullColor.nozzle)
            p.tube(from: float3(5.2 * s, 0.35, 5.0), to: float3(5.2 * s, 0.35, 5.7), r0: 0.4, r1: 0.76, part: .accent, color: paint)
            // Gun under the cabin and a side window.
            p.tube(from: float3(1.9 * s, -0.75, -6.2), to: float3(1.9 * s, -0.75, -9.2), r0: 0.17, r1: 0.13, segments: 6, part: .bare, color: HullColor.gunmetal)
            p.on(.glass) { m in m.addBox(center: float3(2.06 * s, 0.25, -6.0), size: float3(0.08, 0.35, 3.2), color: HullColor.glass) }
        }
        canopy(&p, f: float3(0, 0.8, -13.2), side: float3(1.05, 0.95, -10), t: float3(0, 1.8, -9.4), back: float3(0, 1.85, -6.5))
    }
}

// MARK: Buying and flying

extension AstralGame {
    var currentHull: HullModel { HullModel(rawValue: save.ship ?? 0) ?? .alcyon }

    var currentLiveryIndex: Int {
        let i = save.paint ?? 0
        return Livery.all.indices.contains(i) ? i : 0
    }

    var currentLivery: Livery { Livery.all[currentLiveryIndex] }

    func ownsHull(_ h: HullModel) -> Bool { h == .alcyon || (save.fleet ?? []).contains(h.rawValue) }

    func trophyEarned(_ t: Livery.Trophy) -> Bool {
        switch t {
        case .leviathan: return save.leviathanDefeated ?? false
        case .heart: return save.ended
        }
    }

    func ownsLivery(_ i: Int) -> Bool {
        guard Livery.all.indices.contains(i) else { return false }
        if i == 0 { return true }
        if let t = Livery.all[i].trophy { return trophyEarned(t) }
        return (save.paints ?? []).contains(i)
    }

    private func hangarNotice(_ text: String) {
        hud.notice = text.frenchSpacing
    }

    /// Checks the cargo fits the other hull's hold; explains why not.
    private func cargoFits(_ h: HullModel) -> Bool {
        let cap = ShipStats(levels: save.levels, hull: h).cargo
        guard save.cargoCount > cap else { return true }
        hangarNotice("Vos \(save.cargoCount) unités de fret ne tiennent pas dans la soute \(h.ofName) (\(cap)). Vendez-en une partie d'abord.")
        audio.deny()
        return false
    }

    func buyHull(_ h: HullModel) {
        guard docked != nil else { return }
        if ownsHull(h) {
            flyHull(h)
            return
        }
        guard cargoFits(h) else { return }
        guard save.credits >= h.price else {
            hangarNotice("Il vous manque \(formatCredits(h.price - save.credits)) pour \(h.withArticle).")
            audio.deny()
            return
        }
        save.credits -= h.price
        save.fleet = (save.fleet ?? []) + [h.rawValue]
        switchHull(to: h)
        hangarNotice("\(h.name) acheté \(formatCredits(h.price)) : il vous attend sur le pont d'envol.")
        audio.cash()
        audio.confirm()
        refreshStation()
        storeSave()
    }

    func flyHull(_ h: HullModel) {
        guard docked != nil, ownsHull(h), h != currentHull, cargoFits(h) else { return }
        switchHull(to: h)
        hangarNotice("Vous prenez les commandes \(h.ofName).")
        audio.confirm()
        refreshStation()
        storeSave()
    }

    /// Swaps hulls, keeping the share of hull points; the hangar refills shields and missiles.
    private func switchHull(to h: HullModel) {
        let ratio = player.hull / max(player.maxHull, 1)
        save.ship = h.rawValue
        applyStats(refill: false)
        player.hull = max(1, player.maxHull * ratio)
        player.shield = player.maxShield
        save.missileStock = missileCapacity
    }

    func applyLivery(_ i: Int) {
        guard docked != nil, Livery.all.indices.contains(i), i != currentLiveryIndex else { return }
        let l = Livery.all[i]
        if !ownsLivery(i) {
            if let t = l.trophy {
                hangarNotice(t.requirement)
                audio.deny()
                return
            }
            guard save.credits >= l.price else {
                hangarNotice("Il vous manque \(formatCredits(l.price - save.credits)) pour la livrée « \(l.name) ».")
                audio.deny()
                return
            }
            save.credits -= l.price
            save.paints = (save.paints ?? []) + [i]
            audio.cash()
        }
        save.paint = i
        applyStats(refill: false)
        hangarNotice("Livrée « \(l.name) » appliquée sur \(currentHull.withArticle).")
        audio.confirm()
        refreshStation()
        storeSave()
    }

    // MARK: Station rows

    func hangarRows() -> [HullRow] {
        let maxLevels = Dictionary(uniqueKeysWithValues: UpgradeKind.allCases.map { ($0, UpgradeKind.maxLevel) })
        let tops = HullModel.allCases.map { ShipStats(levels: maxLevels, hull: $0) }
        func top(_ v: (ShipStats) -> Float) -> Float { max(tops.map(v).max() ?? 1, 0.001) }
        let speedTop = top { $0.maxSpeed }
        let turnTop = top { $0.turnRate }
        let hullTop = top { $0.maxHull }
        let shieldTop = top { $0.maxShield }
        let fireTop = top { $0.laserDamage / $0.fireInterval }
        let cargoTop = top { Float($0.cargo) }
        let missileTop = top { Float($0.missiles) }
        let current = currentHull
        return HullModel.allCases.map { h -> HullRow in
            let s = ShipStats(levels: save.levels, hull: h)
            let dps = s.laserDamage / s.fireInterval
            let stats = [
                HullStat(label: "Vitesse", value: "\(Int(s.maxSpeed)) m/s", fraction: Double(s.maxSpeed / speedTop)),
                HullStat(label: "Virage", value: "\(Int((s.turnRate * 180 / .pi).rounded()))°/s", fraction: Double(s.turnRate / turnTop)),
                HullStat(label: "Coque", value: "\(Int(s.maxHull))", fraction: Double(s.maxHull / hullTop)),
                HullStat(label: "Bouclier", value: "\(Int(s.maxShield))", fraction: Double(s.maxShield / shieldTop)),
                HullStat(label: "Feu", value: "\(Int(dps)) dégâts/s", fraction: Double(dps / fireTop)),
                HullStat(label: "Soute", value: "\(s.cargo) unités", fraction: Double(Float(s.cargo) / cargoTop)),
                HullStat(label: "Missiles", value: "\(s.missiles)", fraction: Double(Float(s.missiles) / missileTop)),
            ]
            return HullRow(model: h, owned: ownsHull(h), current: h == current, price: h.price, stats: stats)
        }
    }

    func liveryRows() -> [LiveryRow] {
        let current = currentLiveryIndex
        return Livery.all.indices.map { i -> LiveryRow in
            let l = Livery.all[i]
            let owned = ownsLivery(i)
            return LiveryRow(id: i, name: l.name, main: l.main, accent: l.accent, price: l.price, owned: owned, current: i == current,
                             trophy: l.trophy != nil, requirement: (l.trophy != nil && !owned) ? l.trophy?.requirement : nil)
        }
    }
}
