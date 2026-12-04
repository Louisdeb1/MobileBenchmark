import simd

/// Colours of a low-poly humanoid.
struct CharacterLook {
    var skin = rgb(0xE0AC84)
    var shirt = rgb(0x2E6FA8)
    var pants = rgb(0x3B3A44)
    var boots = rgb(0x4A3426)
    var hair = rgb(0x3A2516)
    var accent = rgb(0xD9A441)
    var hat = false
    var cape = false
    var backpack = false
    /// 0 short, 1 long, 2 bun, 3 bald, 4 braids.
    var hairStyle = 0
    var beard = false
    var dress = false
    /// 0 none (or `hat` = wide brim), 1 wide brim, 2 hood, 3 straw hat, 4 cap, 5 headscarf.
    var hatStyle = 0
    var apron = false
    var scarf = false

    /// A random villager-like look.
    static func random(_ rng: inout SeededRandom) -> CharacterLook {
        let skins = [0xF3D2B8, 0xE8B896, 0xD8A07A, 0xC08A62, 0xA06A48, 0x7A4E34, 0x5E3A26].map { rgb($0) }
        let shirts = [0xB8443A, 0x3E7A5A, 0xE0C04A, 0x7A5AA8, 0x2E6FA8, 0xD8763A, 0xEDE4D0, 0x4A8A9A,
                      0xC8507A, 0x6A8A3A, 0x8A3A3A, 0x3A4A7A, 0xE8A0B0, 0x50B0A0].map { rgb($0) }
        let pants = [0x3B3A44, 0x5A4A3A, 0x2E3A5A, 0x6A4A30, 0x4A4A4A, 0x7A6A50, 0x3A4A3A].map { rgb($0) }
        let hairs = [0x1A1210, 0x2A1A10, 0x4A2E1A, 0x8A5A2A, 0xC8A060, 0xD8D8D8, 0xA03A1A, 0x101010].map { rgb($0) }
        let accents = [0xD9A441, 0x3E8ED0, 0xE84A5A, 0x8A3E2A, 0xE0D0A0, 0x2E8A5A, 0xF0F0E8, 0xA050C0].map { rgb($0) }
        var l = CharacterLook()
        l.skin = rng.pick(skins)
        l.shirt = rng.pick(shirts)
        l.pants = rng.pick(pants)
        l.boots = rng.pick([rgb(0x4A3426), rgb(0x2A2020), rgb(0x3A2A1E), rgb(0x6A5040)])
        l.hair = rng.pick(hairs)
        l.accent = rng.pick(accents)
        l.hairStyle = rng.int(5)
        l.dress = rng.chance(0.3)
        l.beard = !l.dress && rng.chance(0.3)
        l.hatStyle = rng.chance(0.45) ? 1 + rng.int(5) : 0
        l.apron = rng.chance(0.2)
        l.scarf = rng.chance(0.25)
        l.backpack = rng.chance(0.15)
        return l
    }
}

enum CharacterPose {
    case idle, walk, run, glide, swim, climb, fall, sit, work, wave, dance, cheer, fish
}

/// Procedurally animated humanoid made of rigid parts drawn through an ObjectBatch.
/// Height ≈ 1.75 m, origin at the feet, facing -Z for yaw 0.
final class CharacterRig {
    private let head: Int, torso: Int, hips: Int, upperArm: Int, lowerArm: Int, upperLeg: Int, lowerLeg: Int
    private let cape: Int?, glider: Int?
    let look: CharacterLook

    init(gpu: GPU, batch: ObjectBatch, look: CharacterLook, withGlider: Bool = false) {
        self.look = look
        func make(_ name: String, _ build: (inout MeshBuilder) -> Void) -> Int {
            var b = MeshBuilder()
            build(&b)
            return batch.register(GPUMesh(gpu: gpu, builder: b, label: name))
        }
        head = make("Head") { b in
            b.addIcosphere(center: float3(0, 0.13, 0), radius: float3(0.13, 0.15, 0.14), subdivisions: 1, color: look.skin)
            // Nose and ears.
            b.addIcosphere(center: float3(0, 0.12, -0.135), radius: float3(0.022, 0.03, 0.025), subdivisions: 0, color: scaleColor(look.skin, 0.95))
            b.addIcosphere(center: float3(-0.13, 0.13, 0), radius: float3(0.02, 0.035, 0.025), subdivisions: 0, color: look.skin)
            b.addIcosphere(center: float3(0.13, 0.13, 0), radius: float3(0.02, 0.035, 0.025), subdivisions: 0, color: look.skin)
            if look.hairStyle != 3 {
                b.addIcosphere(center: float3(0, 0.2, 0.025), radius: float3(0.14, 0.11, 0.145), subdivisions: 1, color: look.hair)
            } else {
                b.addIcosphere(center: float3(0, 0.12, 0.06), radius: float3(0.135, 0.06, 0.1), subdivisions: 1, color: look.hair)
            }
            switch look.hairStyle {
            case 1:
                b.addBox(center: float3(0, 0.03, 0.09), size: float3(0.24, 0.3, 0.08), color: look.hair)
            case 2:
                b.addIcosphere(center: float3(0, 0.27, 0.1), radius: float3(0.07, 0.065, 0.07), subdivisions: 1, color: look.hair)
            case 4:
                b.addCylinder(base: float3(-0.11, -0.12, 0.05), height: 0.24, r0: 0.03, r1: 0.035, segments: 5, color: look.hair)
                b.addCylinder(base: float3(0.11, -0.12, 0.05), height: 0.24, r0: 0.03, r1: 0.035, segments: 5, color: look.hair)
            default: break
            }
            if look.beard {
                b.addIcosphere(center: float3(0, 0.04, -0.08), radius: float3(0.1, 0.08, 0.07), subdivisions: 1, color: look.hair)
            }
            b.addBox(center: float3(-0.045, 0.15, -0.125), size: float3(0.025, 0.03, 0.01), color: rgb(0x1A1A22))
            b.addBox(center: float3(0.045, 0.15, -0.125), size: float3(0.025, 0.03, 0.01), color: rgb(0x1A1A22))
            b.addBox(center: float3(0, 0.07, -0.128), size: float3(0.05, 0.012, 0.01), color: rgb(0x8A3A3A))
            let style = look.hatStyle != 0 ? look.hatStyle : (look.hat ? 1 : 0)
            switch style {
            case 1:
                b.addCylinder(base: float3(0, 0.24, 0), height: 0.02, r0: 0.25, r1: 0.25, segments: 10, color: look.accent)
                b.addCylinder(base: float3(0, 0.25, 0), height: 0.14, r0: 0.13, r1: 0.11, segments: 10, color: look.accent)
            case 2:
                b.addIcosphere(center: float3(0, 0.17, 0.03), radius: float3(0.165, 0.17, 0.165), subdivisions: 1, color: look.accent)
                b.addCylinder(base: float3(0, 0.3, 0.1), height: 0.12, r0: 0.07, r1: 0, segments: 6, color: look.accent)
            case 3:
                let straw = rgb(0xE0C070)
                b.addCylinder(base: float3(0, 0.23, 0), height: 0.025, r0: 0.32, r1: 0.3, segments: 12, color: straw)
                b.addCylinder(base: float3(0, 0.25, 0), height: 0.1, r0: 0.14, r1: 0.1, segments: 10, color: straw)
                b.addCylinder(base: float3(0, 0.25, 0), height: 0.035, r0: 0.145, r1: 0.14, segments: 10, color: look.accent)
            case 4:
                b.addIcosphere(center: float3(0, 0.24, 0.01), radius: float3(0.145, 0.07, 0.15), subdivisions: 1, color: look.accent)
                b.addBox(center: float3(0, 0.22, -0.15), size: float3(0.2, 0.02, 0.1), color: look.accent)
            case 5:
                b.addIcosphere(center: float3(0, 0.2, 0.03), radius: float3(0.155, 0.12, 0.16), subdivisions: 1, color: look.accent)
                b.addBox(center: float3(0, 0.12, 0.15), size: float3(0.08, 0.12, 0.03), color: look.accent)
            default: break
            }
        }
        torso = make("Torso") { b in
            b.addCylinder(base: float3(0, 0, 0), height: 0.5, r0: 0.16, r1: 0.2, segments: 8, color: look.shirt)
            b.addBox(center: float3(0, 0.47, 0), size: float3(0.44, 0.08, 0.22), color: look.shirt)
            b.addCylinder(base: float3(0, 0.5, 0), height: 0.07, r0: 0.05, r1: 0.05, segments: 6, color: look.skin)
            b.addBox(center: float3(0, 0.02, 0), size: float3(0.34, 0.06, 0.22), color: look.boots)
            if look.apron {
                b.addBox(center: float3(0, 0.2, -0.17), size: float3(0.26, 0.36, 0.02), color: rgb(0xEDE6D6))
            }
            if look.scarf {
                b.addCylinder(base: float3(0, 0.46, 0), height: 0.08, r0: 0.11, r1: 0.09, segments: 8, color: look.accent)
                b.addBox(center: float3(0.06, 0.36, -0.12), size: float3(0.06, 0.18, 0.02), color: look.accent)
            }
            if look.backpack {
                b.addBox(center: float3(0, 0.28, 0.17), size: float3(0.3, 0.38, 0.14), color: rgb(0x6B4A2C))
                b.addBox(center: float3(0, 0.5, 0.17), size: float3(0.32, 0.07, 0.15), color: rgb(0x8A6A3C))
            }
        }
        hips = make("Hips") { b in
            b.addBox(center: float3(0, -0.06, 0), size: float3(0.32, 0.16, 0.2), color: look.pants)
            if look.dress {
                b.addCylinder(base: float3(0, -0.62, 0), height: 0.62, r0: 0.3, r1: 0.17, segments: 10, color: look.shirt)
            }
        }
        upperArm = make("Upper arm") { b in
            b.addCylinder(base: float3(0, -0.3, 0), height: 0.3, r0: 0.05, r1: 0.06, segments: 6, color: look.shirt)
        }
        lowerArm = make("Lower arm") { b in
            b.addCylinder(base: float3(0, -0.27, 0), height: 0.27, r0: 0.04, r1: 0.048, segments: 6, color: look.skin)
            b.addIcosphere(center: float3(0, -0.3, 0), radius: float3(0.05, 0.055, 0.04), subdivisions: 0, color: look.skin)
        }
        upperLeg = make("Upper leg") { b in
            b.addCylinder(base: float3(0, -0.42, 0), height: 0.42, r0: 0.065, r1: 0.085, segments: 6, color: look.pants)
        }
        lowerLeg = make("Lower leg") { b in
            b.addCylinder(base: float3(0, -0.4, 0), height: 0.4, r0: 0.05, r1: 0.065, segments: 6, color: look.pants)
            b.addBox(center: float3(0, -0.4, -0.04), size: float3(0.11, 0.09, 0.24), color: look.boots)
            b.addCylinder(base: float3(0, -0.37, 0), height: 0.14, r0: 0.062, r1: 0.062, segments: 6, color: look.boots)
        }
        if look.cape {
            cape = make("Cape") { b in
                b.addQuad(float3(-0.2, 0, 0), float3(0.2, 0, 0), float3(0.26, -0.85, 0.04), float3(-0.26, -0.85, 0.04),
                          normal: float3(0, 0, 1), color: look.accent)
            }
        } else {
            cape = nil
        }
        if withGlider {
            glider = make("Glider") { b in
                let fabric = rgb(0xE8E0CC), stripe = look.accent, wood = rgb(0x7A5634)
                b.addTriangle(float3(0, 0.05, -0.6), float3(-1.6, -0.1, 0.5), float3(0, 0.1, 0.4), color: fabric, inside: float3(0, -1, 0))
                b.addTriangle(float3(0, 0.05, -0.6), float3(1.6, -0.1, 0.5), float3(0, 0.1, 0.4), color: fabric, inside: float3(0, -1, 0))
                b.addTriangle(float3(-0.6, -0.01, 0.0), float3(-1.6, -0.1, 0.5), float3(-0.9, -0.03, 0.47), color: stripe, inside: float3(0, -1, 0))
                b.addTriangle(float3(0.6, -0.01, 0.0), float3(1.6, -0.1, 0.5), float3(0.9, -0.03, 0.47), color: stripe, inside: float3(0, -1, 0))
                b.addBox(center: float3(0, 0.06, -0.05), size: float3(0.04, 0.04, 1.0), color: wood)
                b.addBox(center: float3(0, 0, 0.1), size: float3(2.4, 0.03, 0.03), color: wood)
                b.addCylinder(base: float3(-0.25, -0.75, 0.1), height: 0.78, r0: 0.01, r1: 0.01, segments: 4, color: wood, caps: false)
                b.addCylinder(base: float3(0.25, -0.75, 0.1), height: 0.78, r0: 0.01, r1: 0.01, segments: 4, color: wood, caps: false)
            }
        } else {
            glider = nil
        }
    }

    /// Adds the character to the batch for this frame.
    /// - phase: walk cycle phase (radians), advanced by the caller according to speed.
    @discardableResult
    func draw(_ batch: ObjectBatch, position: float3, yaw: Float, pose: CharacterPose, phase: Float,
              time: Float, lean: Float = 0, tint: float4 = float4(1, 1, 1, 0), scale: Float = 1,
              shadows: Bool = true) -> float4x4 {
        let root = float4x4(translation: position) * .rotationY(yaw) * float4x4(uniformScale: scale)
        var rightHand = root
        var swing: Float = 0, bob: Float = 0, armSwing: Float = 0, forearm: Float = 0.25, knee: Float = 0
        var torsoPitch: Float = 0, armRaise: Float = 0, legSpread: Float = 0, bodyPitch: Float = 0
        var hipHeight: Float = 0.92
        switch pose {
        case .idle:
            let breath = sin(time * 1.8)
            bob = breath * 0.006
            armSwing = breath * 0.03
            forearm = 0.15
        case .walk:
            swing = sin(phase) * 0.55
            armSwing = -sin(phase) * 0.45
            bob = abs(cos(phase)) * 0.04 - 0.02
            knee = max(0, -cos(phase)) * 0.7
            torsoPitch = 0.05
            forearm = 0.35
        case .run:
            swing = sin(phase) * 0.85
            armSwing = -sin(phase) * 0.8
            bob = abs(cos(phase)) * 0.08 - 0.05
            knee = max(0, -cos(phase)) * 1.2 + 0.2
            torsoPitch = 0.22
            forearm = 1.2
        case .glide:
            armRaise = 2.9
            forearm = 0.1
            swing = sin(time * 2.0) * 0.12
            knee = 0.25
            bodyPitch = 0.25
        case .swim:
            bodyPitch = 1.25
            armSwing = sin(phase) * 1.3
            armRaise = 0.6
            swing = sin(phase * 2) * 0.3
            hipHeight = 0.55
        case .climb:
            armRaise = 2.4 + sin(phase) * 0.4
            swing = sin(phase) * 0.4
            knee = 0.6 + sin(phase) * 0.4
            torsoPitch = -0.1
        case .fall:
            armRaise = 1.9 + sin(time * 9) * 0.2
            legSpread = 0.2
            swing = sin(time * 7) * 0.3
            knee = 0.4
        case .sit:
            hipHeight = 0.45
            swing = 1.45
            knee = 1.5
            armSwing = -0.3
            forearm = 0.6
        case .work:
            armRaise = 1.2 + max(0, sin(time * 7)) * 0.8
            forearm = 0.5 + sin(time * 7) * 0.3
            torsoPitch = 0.15 + max(0, sin(time * 7)) * 0.15
            knee = 0.15
        case .wave, .cheer:
            let breath = sin(time * 1.8)
            bob = breath * 0.006 + (pose == .cheer ? max(0, sin(time * 9)) * 0.12 : 0)
            forearm = 0.2
        case .dance:
            swing = sin(time * 6) * 0.35
            bob = abs(sin(time * 6)) * 0.06
            armSwing = sin(time * 6) * 0.6
            armRaise = 0.9
            forearm = 0.9
            knee = 0.3 + abs(sin(time * 6)) * 0.3
            legSpread = 0.08
        case .fish:
            hipHeight = 0.45
            swing = 1.45
            knee = 1.4
            armRaise = 0.9
            forearm = 0.5
        }
        let bodyRoot = root * float4x4(translation: float3(0, hipHeight + bob, 0)) * .rotationX(-bodyPitch) * .rotationZ(lean)
        let hipM = bodyRoot
        let torsoM = bodyRoot * .rotationX(-torsoPitch)
        batch.add(hips, hipM, tint: tint, castsShadow: shadows)
        batch.add(torso, torsoM, tint: tint, castsShadow: shadows)
        let nod: Float = pose == .dance ? sin(time * 6) * 0.15 : 0
        let headM = torsoM * float4x4(translation: float3(0, 0.56, 0)) * .rotationX(torsoPitch * 0.5 + nod) * .rotationY(sin(time * 0.4) * 0.12)
        batch.add(head, headM, tint: tint, castsShadow: shadows)

        for side in [-1, 1] as [Float] {
            // Arms.
            let shoulder = torsoM * float4x4(translation: float3(side * 0.24, 0.46, 0))
            let armAngle = side * armSwing
            var raise = armRaise
            var outward: Float = 0.08 + legSpread * 0.3
            var fore = forearm
            if pose == .wave && side > 0 {
                raise = 2.6
                outward = 0.5
                fore = 0.3 + sin(time * 10) * 0.35
            } else if pose == .cheer {
                raise = 2.8 + sin(time * 9) * 0.15
                outward = 0.35
            }
            let up = shoulder * .rotationZ(side * outward) * .rotationX(armAngle + raise)
            batch.add(upperArm, up, tint: tint, castsShadow: shadows)
            let low = up * float4x4(translation: float3(0, -0.3, 0)) * .rotationX(fore)
            batch.add(lowerArm, low, tint: tint, castsShadow: shadows)
            if side > 0 { rightHand = low * float4x4(translation: float3(0, -0.3, 0)) }
            // Legs.
            let hip = hipM * float4x4(translation: float3(side * 0.1, -0.1, 0))
            let legAngle = side * swing
            let seated = pose == .sit || pose == .fish
            let thigh = hip * .rotationZ(side * legSpread) * .rotationX(seated ? swing : legAngle)
            batch.add(upperLeg, thigh, tint: tint, castsShadow: shadows)
            let kneeAngle = pose == .walk || pose == .run ? (side > 0 ? knee : max(0, cos(phase)) * (pose == .run ? 1.2 : 0.7)) : knee
            let shin = thigh * float4x4(translation: float3(0, -0.42, 0)) * .rotationX(-kneeAngle)
            batch.add(lowerLeg, shin, tint: tint, castsShadow: shadows)
        }
        if let cape {
            let flutter = sin(time * 6 + phase) * 0.08
            let c = torsoM * float4x4(translation: float3(0, 0.48, 0.12)) * .rotationX(-(0.15 + abs(swing) * 0.1 + flutter + (pose == .glide ? 0.9 : 0)))
            batch.add(cape, c, tint: tint, castsShadow: true)
        }
        if pose == .glide, let glider {
            let g = torsoM * float4x4(translation: float3(0, 1.25, 0)) * .rotationZ(lean * 0.5)
            batch.add(glider, g, tint: tint)
        }
        return rightHand
    }
}
