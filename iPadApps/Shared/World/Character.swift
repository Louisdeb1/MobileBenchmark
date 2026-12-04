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
}

enum CharacterPose {
    case idle, walk, run, glide, swim, climb, fall, sit, work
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
            b.addIcosphere(center: float3(0, 0.2, 0.025), radius: float3(0.14, 0.11, 0.145), subdivisions: 1, color: look.hair)
            b.addBox(center: float3(-0.045, 0.15, -0.125), size: float3(0.025, 0.03, 0.01), color: rgb(0x1A1A22))
            b.addBox(center: float3(0.045, 0.15, -0.125), size: float3(0.025, 0.03, 0.01), color: rgb(0x1A1A22))
            if look.hat {
                b.addCylinder(base: float3(0, 0.24, 0), height: 0.02, r0: 0.25, r1: 0.25, segments: 10, color: look.accent)
                b.addCylinder(base: float3(0, 0.25, 0), height: 0.14, r0: 0.13, r1: 0.11, segments: 10, color: look.accent)
            }
        }
        torso = make("Torso") { b in
            b.addCylinder(base: float3(0, 0, 0), height: 0.5, r0: 0.16, r1: 0.2, segments: 8, color: look.shirt)
            b.addBox(center: float3(0, 0.47, 0), size: float3(0.44, 0.08, 0.22), color: look.shirt)
            b.addCylinder(base: float3(0, 0.5, 0), height: 0.07, r0: 0.05, r1: 0.05, segments: 6, color: look.skin)
            b.addBox(center: float3(0, 0.02, 0), size: float3(0.34, 0.06, 0.22), color: look.boots)
            if look.backpack {
                b.addBox(center: float3(0, 0.28, 0.17), size: float3(0.3, 0.38, 0.14), color: rgb(0x6B4A2C))
                b.addBox(center: float3(0, 0.5, 0.17), size: float3(0.32, 0.07, 0.15), color: rgb(0x8A6A3C))
            }
        }
        hips = make("Hips") { b in
            b.addBox(center: float3(0, -0.06, 0), size: float3(0.32, 0.16, 0.2), color: look.pants)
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
    func draw(_ batch: ObjectBatch, position: float3, yaw: Float, pose: CharacterPose, phase: Float,
              time: Float, lean: Float = 0, tint: float4 = float4(1, 1, 1, 0)) {
        let root = float4x4(translation: position) * .rotationY(yaw)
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
        }
        let bodyRoot = root * float4x4(translation: float3(0, hipHeight + bob, 0)) * .rotationX(-bodyPitch) * .rotationZ(lean)
        let hipM = bodyRoot
        let torsoM = bodyRoot * .rotationX(-torsoPitch)
        batch.add(hips, hipM, tint: tint)
        batch.add(torso, torsoM, tint: tint)
        let headM = torsoM * float4x4(translation: float3(0, 0.56, 0)) * .rotationX(torsoPitch * 0.5) * .rotationY(sin(time * 0.4) * 0.12)
        batch.add(head, headM, tint: tint)

        for side in [-1, 1] as [Float] {
            // Arms.
            let shoulder = torsoM * float4x4(translation: float3(side * 0.24, 0.46, 0))
            let armAngle = side * armSwing
            let up = shoulder * .rotationZ(side * (0.08 + legSpread * 0.3)) * .rotationX(armAngle + armRaise)
            batch.add(upperArm, up, tint: tint)
            let low = up * float4x4(translation: float3(0, -0.3, 0)) * .rotationX(forearm)
            batch.add(lowerArm, low, tint: tint)
            // Legs.
            let hip = hipM * float4x4(translation: float3(side * 0.1, -0.1, 0))
            let legAngle = side * swing
            let thigh = hip * .rotationZ(side * legSpread) * .rotationX(pose == .sit ? swing : legAngle)
            batch.add(upperLeg, thigh, tint: tint)
            let kneeAngle = pose == .walk || pose == .run ? (side > 0 ? knee : max(0, cos(phase)) * (pose == .run ? 1.2 : 0.7)) : knee
            let shin = thigh * float4x4(translation: float3(0, -0.42, 0)) * .rotationX(-kneeAngle)
            batch.add(lowerLeg, shin, tint: tint)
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
    }
}
