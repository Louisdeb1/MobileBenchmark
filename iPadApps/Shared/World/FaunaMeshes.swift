import simd

/// Rigid parts of a procedurally built animal and where they attach to the body.
struct AnimalParts {
    var torso = MeshBuilder()
    var head = MeshBuilder()
    var leg = MeshBuilder()
    var tail = MeshBuilder()
    var neckBase = float3.zero
    var tailBase = float3.zero
    var legPositions: [float3] = []
    /// Height of the body above the ground when lying / swimming.
    var bodyCenter: Float = 0
}

enum FaunaMeshes {
    static func build(_ s: AnimalShape) -> AnimalParts {
        switch s.plan {
        case .standard: return standard(s)
        case .crab: return crab(s)
        case .dolphin: return dolphin(s, length: 2.4)
        case .whale: return whale(s)
        case .fish: return fish(s)
        case .eagle: return flyer(s, span: 2.1, bat: false)
        case .bat: return flyer(s, span: 0.4, bat: true)
        }
    }

    // MARK: Quadrupeds and birds

    private static func standard(_ s: AnimalShape) -> AnimalParts {
        var p = AnimalParts()
        let L = s.bodyLength, H = s.bodyHeight, W = s.bodyWidth
        let legTop = s.legLength + H * 0.25
        let cy = s.legLength + H * 0.5
        p.bodyCenter = cy
        let headCol = s.headColor ?? s.body
        let legCol = s.legColor ?? s.body
        let darkEye = rgb(0x141216)

        // Torso.
        var t = MeshBuilder()
        t.addIcosphere(center: float3(0, cy, 0), radius: float3(W / 2, H / 2, L / 2), subdivisions: 1, color: s.body,
                       jitter: s.wool ? 0.08 : 0.02, seed: 3, colorVariation: 0.05, bottomDarken: 0.25)
        t.addIcosphere(center: float3(0, cy - H * 0.14, 0), radius: float3(W * 0.44, H * 0.38, L * 0.42), subdivisions: 1,
                       color: s.belly, seed: 4)
        if s.wool {
            for k in 0..<10 {
                let a = Float(k) * 2.39996
                let z = (Float(k % 5) / 4 - 0.5) * L * 0.75
                let c = float3(cos(a) * W * 0.42, cy + abs(sin(a)) * H * 0.38, z)
                t.addIcosphere(center: c, radius: float3(repeating: H * 0.22), subdivisions: 1, color: s.body, jitter: 0.1,
                               seed: UInt32(10 + k), colorVariation: 0.06)
            }
        }
        if s.spikes {
            for k in 0..<26 {
                let a = Float(k) * 2.39996
                let z = (Float(k % 7) / 6 - 0.5) * L * 0.8
                let up = float3(cos(a) * 0.9, abs(sin(a)) + 0.25, 0)
                let base = float3(cos(a) * W * 0.4, cy + abs(sin(a)) * H * 0.4, z)
                let dir = simd_normalize(up + float3(0, 0, 0.6))
                t.transform = float4x4(translation: base) * lookRotation(dir)
                t.addCylinder(base: .zero, height: 0.06, r0: 0.012, r1: 0, segments: 3, color: rgb(0x2E261E), caps: false)
            }
            t.transform = .identity
        }
        if s.spots > 0 {
            var rng = SeededRandom(seed: 99)
            for _ in 0..<s.spots {
                let a = rng.float(0.2, 2.9)
                let z = rng.float(-0.35, 0.35) * L
                let side: Float = rng.chance(0.5) ? 1 : -1
                let c = float3(side * cos(a) * W * 0.47, cy + sin(a) * H * 0.42, z)
                let r = rng.float(0.08, 0.16) * max(L, 0.6)
                t.addIcosphere(center: c, radius: float3(r * 0.5, r * 0.6, r), subdivisions: 1, color: s.spotColor, seed: 7)
            }
        }
        if s.legs == 2 && s.beak {
            // Folded wings.
            for side in [-1, 1] as [Float] {
                t.addIcosphere(center: float3(side * W * 0.42, cy + H * 0.08, L * 0.08), radius: float3(W * 0.12, H * 0.32, L * 0.42),
                               subdivisions: 1, color: scaleColor(s.body, 0.82), seed: 8)
            }
        }
        p.torso = t

        // Neck and head (pivot at the neck base).
        p.neckBase = float3(0, cy + H * 0.22, -L * 0.4)
        var h = MeshBuilder()
        h.transform = .rotationX(-s.neckTilt)
        h.addCylinder(base: float3(0, -s.neckRadius * 0.5, 0), height: s.neckLength + s.neckRadius * 0.5, r0: s.neckRadius,
                      r1: s.neckRadius * 0.8, segments: 7, color: headCol, caps: false)
        if s.mane {
            h.addBox(center: float3(0, s.neckLength * 0.5, s.neckRadius * 0.75), size: float3(0.05, s.neckLength * 1.05, s.neckRadius * 0.7),
                     color: s.maneColor)
        }
        h.transform = .identity
        let hc = float3(0, cos(s.neckTilt) * s.neckLength, -sin(s.neckTilt) * s.neckLength)
        let hd = s.head
        h.addIcosphere(center: hc, radius: hd, subdivisions: 1, color: headCol, seed: 5, bottomDarken: 0.15)
        let snoutCenter = hc + float3(0, -hd.y * 0.25, -hd.z * 0.7 - s.snout * 0.5)
        if s.beak {
            h.transform = float4x4(translation: hc + float3(0, -hd.y * 0.1, -hd.z * 0.85)) * .rotationX(-.pi / 2)
            h.addCylinder(base: .zero, height: s.snout, r0: s.snoutRadius, r1: 0.002, segments: 5, color: s.accent)
            h.transform = .identity
        } else if s.snout > 0.01 {
            h.addIcosphere(center: snoutCenter, radius: float3(s.snoutRadius, s.snoutRadius * 0.85, s.snout * 0.6 + s.snoutRadius * 0.3),
                           subdivisions: 1, color: s.accent == rgb(0x1E1A18) ? mixColor(headCol, rgb(0xE8DCCC), 0.2) : s.accent, seed: 6)
            h.addIcosphere(center: snoutCenter + float3(0, s.snoutRadius * 0.3, -s.snout * 0.6), radius: float3(repeating: s.snoutRadius * 0.38),
                           subdivisions: 0, color: rgb(0x1A1414))
        }
        for side in [-1, 1] as [Float] {
            h.addIcosphere(center: hc + float3(side * hd.x * 0.78, hd.y * 0.2, -hd.z * 0.45), radius: float3(repeating: max(hd.x * 0.16, 0.008)),
                           subdivisions: 0, color: darkEye)
            let es = s.earSize
            switch s.ears {
            case .pointy:
                h.transform = float4x4(translation: hc + float3(side * hd.x * 0.6, hd.y * 0.75, hd.z * 0.1)) * .rotationZ(-side * 0.35)
                h.addCylinder(base: .zero, height: hd.y * 0.9 * es, r0: hd.x * 0.32 * es, r1: 0.003, segments: 4, color: headCol)
                h.transform = .identity
            case .long:
                h.transform = float4x4(translation: hc + float3(side * hd.x * 0.4, hd.y * 0.7, hd.z * 0.2)) * .rotationZ(-side * 0.15) * .rotationX(0.25)
                h.addIcosphere(center: float3(0, hd.y * 1.3, 0), radius: float3(hd.x * 0.22, hd.y * 1.5, hd.x * 0.12), subdivisions: 1,
                               color: headCol, seed: 9)
                h.transform = .identity
            case .floppy:
                h.addIcosphere(center: hc + float3(side * hd.x * 1.05, -hd.y * 0.05, hd.z * 0.05), radius: float3(hd.x * 0.18, hd.y * 0.7, hd.z * 0.35),
                               subdivisions: 1, color: scaleColor(headCol, 0.85), seed: 10)
            case .round:
                h.addIcosphere(center: hc + float3(side * hd.x * 0.65, hd.y * 0.85, hd.z * 0.1), radius: float3(hd.x * 0.25, hd.y * 0.25, hd.x * 0.12),
                               subdivisions: 1, color: headCol, seed: 11)
            case .none: break
            }
            switch s.horns {
            case .antlers:
                let antler = rgb(0xD8C8A8)
                let base = hc + float3(side * hd.x * 0.45, hd.y * 0.8, hd.z * 0.15)
                let beam = simd_normalize(float3(side * 0.45, 1, 0.35))
                h.transform = float4x4(translation: base) * lookRotation(beam)
                h.addCylinder(base: .zero, height: 0.62, r0: 0.025, r1: 0.012, segments: 4, color: antler, caps: false)
                h.transform = .identity
                for k in 0..<3 {
                    let pk = base + beam * (0.18 + Float(k) * 0.17)
                    let tine = simd_normalize(float3(side * 0.2, 0.7, -0.6 + Float(k) * 0.15))
                    h.transform = float4x4(translation: pk) * lookRotation(tine)
                    h.addCylinder(base: .zero, height: 0.2 - Float(k) * 0.03, r0: 0.014, r1: 0.004, segments: 4, color: antler, caps: false)
                }
                h.transform = .identity
            case .curled:
                let horn = rgb(0x6A5E4E)
                var pos = hc + float3(side * hd.x * 0.45, hd.y * 0.75, -hd.z * 0.1)
                var dir = simd_normalize(float3(side * 0.25, 1, 0.5))
                for k in 0..<6 {
                    let len: Float = 0.11
                    h.transform = float4x4(translation: pos) * lookRotation(dir)
                    h.addCylinder(base: .zero, height: len, r0: 0.035 - Float(k) * 0.005, r1: 0.03 - Float(k) * 0.005, segments: 5,
                                  color: horn, caps: false)
                    pos += dir * len
                    dir = simd_normalize(dir + float3(side * 0.08, -0.35, 0.25))
                }
                h.transform = .identity
            case .cow:
                let horn = rgb(0xE8E0CC)
                h.transform = float4x4(translation: hc + float3(side * hd.x * 0.8, hd.y * 0.7, hd.z * 0.1)) * lookRotation(simd_normalize(float3(side, 0.6, 0)))
                h.addCylinder(base: .zero, height: 0.16, r0: 0.03, r1: 0.008, segments: 5, color: horn, caps: false)
                h.transform = .identity
            case .tusks:
                h.transform = float4x4(translation: snoutCenter + float3(side * s.snoutRadius * 0.8, -s.snoutRadius * 0.3, -s.snout * 0.2))
                    * lookRotation(simd_normalize(float3(side * 0.3, 1, -0.4)))
                h.addCylinder(base: .zero, height: 0.08, r0: 0.014, r1: 0.002, segments: 4, color: rgb(0xF2EEE2))
                h.transform = .identity
            case .crest, .comb, .none: break
            }
        }
        if s.horns == .crest {
            h.transform = float4x4(translation: hc + float3(0, hd.y * 0.5, hd.z * 0.5)) * lookRotation(simd_normalize(float3(0, 0.3, 1)))
            h.addCylinder(base: .zero, height: 0.14, r0: 0.008, r1: 0.001, segments: 3, color: rgb(0x1A1A1E))
            h.transform = .identity
        } else if s.horns == .comb {
            for k in 0..<3 {
                h.addIcosphere(center: hc + float3(0, hd.y * 0.95, -hd.z * 0.4 + Float(k) * hd.z * 0.35), radius: float3(0.012, 0.022, 0.016),
                               subdivisions: 0, color: rgb(0xD82A2A))
            }
            h.addIcosphere(center: hc + float3(0, -hd.y * 0.9, -hd.z * 0.6), radius: float3(0.01, 0.02, 0.012), subdivisions: 0, color: rgb(0xD82A2A))
        }
        p.head = h

        // Leg (pivot at the hip, pointing down).
        var l = MeshBuilder()
        if s.flippers {
            l.transform = .rotationZ(.pi / 2)
            l.addIcosphere(center: float3(0, -0.05, 0), radius: float3(0.03, max(W * 0.28, 0.1), 0.08), subdivisions: 1, color: legCol, seed: 12)
            l.transform = .identity
        } else {
            l.addCylinder(base: float3(0, -legTop, 0), height: legTop, r0: s.legRadius * 0.75, r1: s.legRadius, segments: 5,
                          color: legCol, caps: false)
            if s.legs == 2 {
                l.addBox(center: float3(0, -legTop + 0.008, -s.legRadius * 2), size: float3(s.legRadius * 4, 0.012, s.legRadius * 6), color: s.hoof)
            } else {
                l.addCylinder(base: float3(0, -legTop, 0), height: min(0.07, legTop * 0.2), r0: s.legRadius * 0.85, r1: s.legRadius * 0.75,
                              segments: 5, color: s.hoof)
            }
        }
        p.leg = l
        if s.legs == 2 {
            p.legPositions = [float3(-W * 0.28, legTop, L * 0.05), float3(W * 0.28, legTop, L * 0.05)]
        } else if s.legs == 4 {
            let fx = W * 0.32, fz = L * 0.33
            p.legPositions = [float3(-fx, legTop, -fz), float3(fx, legTop, -fz), float3(-fx, legTop, fz), float3(fx, legTop, fz)]
            if s.flippers { p.legPositions = p.legPositions.map { float3($0.x * 1.5, cy - H * 0.1, $0.z) } }
        }

        // Tail (pivot at the rump, pointing backwards).
        p.tailBase = float3(0, cy + H * 0.15, L * 0.46)
        var tl = MeshBuilder()
        let tip = s.tailTip ?? s.body
        tl.transform = .rotationX(-s.tailAngle)
        switch s.tail {
        case .stub:
            tl.addIcosphere(center: float3(0, 0, max(s.tailLength, 0.04) * 0.4), radius: float3(repeating: max(s.tailLength, 0.04) * 0.45),
                            subdivisions: 1, color: tip, seed: 13)
        case .bushy:
            tl.addIcosphere(center: float3(0, 0, s.tailLength * 0.45), radius: float3(s.tailLength * 0.2, s.tailLength * 0.22, s.tailLength * 0.5),
                            subdivisions: 1, color: s.body, seed: 14)
            tl.addIcosphere(center: float3(0, 0, s.tailLength * 0.9), radius: float3(s.tailLength * 0.13, s.tailLength * 0.14, s.tailLength * 0.16),
                            subdivisions: 1, color: tip, seed: 15)
        case .thin, .tuft:
            tl.transform = .rotationX(-s.tailAngle) * .rotationX(.pi / 2)
            tl.addCylinder(base: .zero, height: s.tailLength, r0: max(s.legRadius * 0.5, 0.012), r1: max(s.legRadius * 0.3, 0.008),
                           segments: 5, color: s.tail == .tuft ? scaleColor(s.body, 0.9) : s.body, caps: false)
            if s.tail == .tuft {
                tl.addIcosphere(center: float3(0, s.tailLength, 0), radius: float3(0.05, 0.13, 0.05) * max(s.tailLength, 0.3) * 1.5,
                                subdivisions: 1, color: s.mane ? s.maneColor : scaleColor(s.spotColor, 1.2), seed: 16)
            }
        case .fan:
            for k in 0..<5 {
                let a = (Float(k) / 4 - 0.5) * 1.0
                let d = float3(sin(a) * 0.4, 0.2, 1)
                tl.addTriangle(float3(-0.015, 0, 0), float3(0.015, 0, 0), d * s.tailLength, color: k % 2 == 0 ? tip : s.body,
                               inside: float3(0, -1, 0))
            }
        case .curly:
            for k in 0..<5 {
                let a = Float(k) * 1.3
                tl.addIcosphere(center: float3(cos(a) * 0.03, sin(a) * 0.03, 0.02 + Float(k) * 0.015), radius: float3(repeating: 0.018),
                                subdivisions: 0, color: s.body)
            }
        case .flipper:
            for side in [-1, 1] as [Float] {
                tl.addIcosphere(center: float3(side * 0.12, 0, s.tailLength * 0.5), radius: float3(0.1, 0.025, s.tailLength * 0.5),
                                subdivisions: 1, color: s.legColor ?? s.body, seed: 17)
            }
        case .none: break
        }
        tl.transform = .identity
        p.tail = tl
        return p
    }

    // MARK: Special body plans

    private static func crab(_ s: AnimalShape) -> AnimalParts {
        var p = AnimalParts()
        var t = MeshBuilder()
        let shell = s.body
        t.addIcosphere(center: float3(0, 0.09, 0), radius: float3(0.13, 0.05, 0.1), subdivisions: 1, color: shell, seed: 3, bottomDarken: 0.3)
        for side in [-1, 1] as [Float] {
            for k in 0..<3 {
                let z = (Float(k) - 1) * 0.05
                t.transform = float4x4(translation: float3(side * 0.11, 0.08, z)) * .rotationZ(side * -0.9)
                t.addCylinder(base: .zero, height: 0.1, r0: 0.012, r1: 0.008, segments: 4, color: scaleColor(shell, 0.85), caps: false)
                t.transform = float4x4(translation: float3(side * 0.19, 0.1, z)) * .rotationZ(side * 2.4)
                t.addCylinder(base: .zero, height: 0.1, r0: 0.008, r1: 0.003, segments: 4, color: scaleColor(shell, 0.85), caps: false)
            }
            t.transform = .identity
            t.addIcosphere(center: float3(side * 0.12, 0.1, -0.13), radius: float3(0.045, 0.03, 0.06), subdivisions: 1, color: shell, seed: 5)
            t.addCylinder(base: float3(side * 0.035, 0.12, -0.08), height: 0.04, r0: 0.006, r1: 0.006, segments: 3, color: shell)
            t.addIcosphere(center: float3(side * 0.035, 0.165, -0.08), radius: float3(repeating: 0.012), subdivisions: 0, color: rgb(0x101010))
        }
        t.transform = .identity
        p.torso = t
        return p
    }

    private static func dolphin(_ s: AnimalShape, length: Float) -> AnimalParts {
        var p = AnimalParts()
        var t = MeshBuilder()
        let L = length
        t.addIcosphere(center: .zero, radius: float3(0.28, 0.3, L * 0.42), subdivisions: 1, color: s.body, seed: 3, bottomDarken: 0.0)
        t.addIcosphere(center: float3(0, -0.08, -0.05), radius: float3(0.22, 0.2, L * 0.36), subdivisions: 1, color: s.belly, seed: 4)
        t.addIcosphere(center: float3(0, -0.05, -L * 0.48), radius: float3(0.07, 0.06, 0.18), subdivisions: 1, color: s.body, seed: 5)
        t.addTriangle(float3(0, 0.22, -0.1), float3(0, 0.22, 0.35), float3(0, 0.58, 0.3), color: s.body, inside: float3(1, 0, 0))
        for side in [-1, 1] as [Float] {
            t.addTriangle(float3(side * 0.2, -0.12, -0.45), float3(side * 0.2, -0.12, -0.2), float3(side * 0.55, -0.3, -0.05),
                          color: s.body, inside: float3(0, 1, 0))
            t.addIcosphere(center: float3(side * 0.19, 0.04, -L * 0.36), radius: float3(repeating: 0.025), subdivisions: 0, color: rgb(0x101014))
        }
        p.torso = t
        var tl = MeshBuilder()
        tl.addIcosphere(center: float3(0, 0, 0.3), radius: float3(0.1, 0.1, 0.35), subdivisions: 1, color: s.body, seed: 6)
        tl.addTriangle(float3(0, 0, 0.5), float3(-0.45, 0, 0.8), float3(-0.1, 0, 0.62), color: s.body, inside: float3(0, 1, 0))
        tl.addTriangle(float3(0, 0, 0.5), float3(0.45, 0, 0.8), float3(0.1, 0, 0.62), color: s.body, inside: float3(0, 1, 0))
        p.tail = tl
        p.tailBase = float3(0, 0, L * 0.38)
        return p
    }

    private static func whale(_ s: AnimalShape) -> AnimalParts {
        var p = AnimalParts()
        var t = MeshBuilder()
        let L: Float = 13
        t.addIcosphere(center: .zero, radius: float3(1.7, 1.5, L * 0.42), subdivisions: 2, color: s.body, jitter: 0.03, seed: 3,
                       colorVariation: 0.04)
        t.addIcosphere(center: float3(0, -0.5, -1.2), radius: float3(1.4, 1.0, L * 0.34), subdivisions: 1, color: s.belly, seed: 4)
        for k in 0..<7 {
            t.addBox(center: float3(0, -1.25, -4.5 + Float(k) * 0.55), size: float3(2.2, 0.06, 0.12), color: scaleColor(s.belly, 0.8))
        }
        for side in [-1, 1] as [Float] {
            t.addIcosphere(center: float3(side * 2.6, -0.7, -2.2), radius: float3(1.6, 0.12, 0.5), subdivisions: 1, color: s.belly, seed: 5)
            t.addIcosphere(center: float3(side * 1.45, 0.1, -4.6), radius: float3(repeating: 0.12), subdivisions: 0, color: rgb(0x101014))
        }
        t.addTriangle(float3(0, 1.3, 2.2), float3(0, 1.3, 3.4), float3(0, 1.75, 3.2), color: s.body, inside: float3(1, 0, 0))
        for k in 0..<6 {
            t.addIcosphere(center: float3(Float(k % 2) * 0.4 - 0.2, 1.35, -5 + Float(k) * 0.4), radius: float3(repeating: 0.12),
                           subdivisions: 0, color: scaleColor(s.body, 0.8))
        }
        p.torso = t
        var tl = MeshBuilder()
        tl.addIcosphere(center: float3(0, 0, 1.4), radius: float3(0.6, 0.6, 1.8), subdivisions: 1, color: s.body, seed: 6)
        tl.addTriangle(float3(0, 0, 2.8), float3(-2.4, 0, 4.0), float3(-0.4, 0, 3.4), color: s.body, inside: float3(0, 1, 0))
        tl.addTriangle(float3(0, 0, 2.8), float3(2.4, 0, 4.0), float3(0.4, 0, 3.4), color: s.body, inside: float3(0, 1, 0))
        tl.addTriangle(float3(0, -0.01, 2.85), float3(-2.3, -0.01, 3.95), float3(2.3, -0.01, 3.95), color: s.belly, inside: float3(0, 1, 0))
        p.tail = tl
        p.tailBase = float3(0, 0, L * 0.38)
        return p
    }

    private static func fish(_ s: AnimalShape) -> AnimalParts {
        var p = AnimalParts()
        var t = MeshBuilder()
        t.addIcosphere(center: .zero, radius: float3(0.03, 0.06, 0.13), subdivisions: 1, color: s.body, seed: 3)
        t.addIcosphere(center: float3(0, -0.015, 0), radius: float3(0.026, 0.04, 0.11), subdivisions: 0, color: s.belly, seed: 4)
        t.addTriangle(float3(0, 0, 0.11), float3(0, 0.06, 0.2), float3(0, -0.06, 0.2), color: s.body, inside: float3(1, 0, 0))
        t.addTriangle(float3(0, 0.05, -0.02), float3(0, 0.05, 0.06), float3(0, 0.09, 0.05), color: s.body, inside: float3(1, 0, 0))
        p.torso = t
        return p
    }

    /// Soaring bird (eagle, owl) or bat: body in the torso, one wing (right side) in `leg`.
    private static func flyer(_ s: AnimalShape, span: Float, bat: Bool) -> AnimalParts {
        var p = AnimalParts()
        var t = MeshBuilder()
        let k = span / 2.1
        t.addIcosphere(center: .zero, radius: float3(0.16, 0.15, 0.45) * k, subdivisions: 1, color: s.body, seed: 3)
        t.addIcosphere(center: float3(0, -0.04, 0) * k, radius: float3(0.13, 0.11, 0.36) * k, subdivisions: 1, color: s.belly, seed: 4)
        let head = s.headColor ?? s.body
        t.addIcosphere(center: float3(0, 0.06, -0.42) * k, radius: float3(0.11, 0.11, 0.13) * k, subdivisions: 1, color: head, seed: 5)
        if !bat {
            t.transform = float4x4(translation: float3(0, 0.04, -0.54) * k) * .rotationX(-1.9)
            t.addCylinder(base: .zero, height: 0.1 * k, r0: 0.035 * k, r1: 0.004, segments: 4, color: s.accent)
            t.transform = .identity
            t.addTriangle(float3(-0.1, 0, 0.35) * k, float3(0.1, 0, 0.35) * k, float3(0, -0.02, 0.75) * k, color: s.body, inside: float3(0, 1, 0))
            t.addTriangle(float3(-0.1, 0, 0.35) * k, float3(-0.22, -0.02, 0.72) * k, float3(0, -0.02, 0.75) * k, color: s.belly, inside: float3(0, 1, 0))
            t.addTriangle(float3(0.1, 0, 0.35) * k, float3(0.22, -0.02, 0.72) * k, float3(0, -0.02, 0.75) * k, color: s.belly, inside: float3(0, 1, 0))
        } else {
            for side in [-1, 1] as [Float] {
                t.transform = float4x4(translation: float3(side * 0.06, 0.14, -0.45) * k)
                t.addCylinder(base: .zero, height: 0.1 * k, r0: 0.03 * k, r1: 0.003, segments: 3, color: s.body)
            }
            t.transform = .identity
        }
        p.torso = t
        var w = MeshBuilder()
        let wing = bat ? rgb(0x3A2E30) : scaleColor(s.body, 0.9)
        let tipCol = bat ? rgb(0x2A2224) : scaleColor(s.body, 0.6)
        let root0 = float3(0.1, 0, -0.18) * k, root1 = float3(0.1, 0, 0.18) * k
        let mid0 = float3(0.55, 0.04, -0.22) * k, mid1 = float3(0.55, 0.04, 0.28) * k
        let tip = float3(1.05, 0.02, 0.08) * k
        w.addQuad(root0, mid0, mid1, root1, normal: float3(0, 1, 0), color: wing)
        w.addTriangle(mid0, tip, mid1, color: tipCol, inside: float3(0.5, -1, 0) * k)
        if !bat {
            for f in 0..<4 {
                let z = (0.08 + Float(f) * 0.07) * k
                w.addTriangle(float3(0.95, 0.02, 0.0) * k + float3(0, 0, z - 0.1 * k), float3(1.25, 0.03, 0.04) * k + float3(0, 0, z - 0.1 * k),
                              float3(0.95, 0.02, 0.05) * k + float3(0, 0, z - 0.1 * k), color: tipCol, inside: float3(1, -1, 0))
            }
        } else {
            w.addTriangle(root1, mid1, float3(0.4, -0.02, 0.42) * k, color: tipCol, inside: float3(0.2, -1, 0.2))
        }
        p.leg = w
        return p
    }

    /// Rotation taking +Y onto `dir`.
    static func lookRotation(_ dir: float3) -> float4x4 {
        let d = simd_normalize(dir)
        let up = float3(0, 1, 0)
        let axis = simd_cross(up, d)
        let s = simd_length(axis)
        let c = simd_dot(up, d)
        if s < 1e-5 { return c > 0 ? .identity : .rotationX(.pi) }
        let q = simd_quatf(angle: atan2(s, c), axis: axis / s)
        return float4x4(q)
    }
}
