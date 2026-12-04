import Metal
import simd

/// Vertex layout shared with Metal (`MeshVertex` in EngineCommon.h): 48 bytes.
/// color.a is the emissive strength (0 = lit normally).
struct MeshVertex {
    var position: float3
    var normal: float3
    var color: float4
}

/// GPU-ready indexed triangle mesh.
final class GPUMesh {
    let vertexBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    let indexCount: Int
    let boundsMin: float3
    let boundsMax: float3
    var radius: Float { simd_length(simd_max(simd_abs(boundsMin), simd_abs(boundsMax))) }

    init(gpu: GPU, builder: MeshBuilder, label: String) {
        let verts = builder.vertices.isEmpty ? [MeshVertex(position: .zero, normal: float3(0, 1, 0), color: .zero)] : builder.vertices
        let idx = builder.indices.isEmpty ? [UInt32](repeating: 0, count: 3) : builder.indices
        vertexBuffer = gpu.buffer(verts, label: label + " vertices")
        indexBuffer = gpu.buffer(idx, label: label + " indices")
        indexCount = idx.count
        var lo = float3(repeating: .greatestFiniteMagnitude), hi = float3(repeating: -.greatestFiniteMagnitude)
        for v in verts {
            lo = simd_min(lo, v.position)
            hi = simd_max(hi, v.position)
        }
        boundsMin = lo
        boundsMax = hi
    }

    func draw(_ encoder: MTLRenderCommandEncoder, instances: Int = 1) {
        guard instances > 0 else { return }
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint32,
                                      indexBuffer: indexBuffer, indexBufferOffset: 0, instanceCount: instances)
    }
}

/// CPU-side mesh construction with simple primitives. Geometry is rendered without
/// back-face culling, so normals are computed from the shape (always outward)
/// rather than from triangle winding.
struct MeshBuilder {
    var vertices: [MeshVertex] = []
    var indices: [UInt32] = []
    /// Transform applied to everything added (positions and normals).
    var transform: float4x4 = .identity

    private func tp(_ p: float3) -> float3 { transform.transformPoint(p) }
    private func tn(_ n: float3) -> float3 {
        let r = transform.transformDirection(n)
        let l = simd_length(r)
        return l > 0 ? r / l : float3(0, 1, 0)
    }

    mutating func addVertex(_ p: float3, _ n: float3, _ c: float4) -> UInt32 {
        vertices.append(MeshVertex(position: tp(p), normal: tn(n), color: c))
        return UInt32(vertices.count - 1)
    }

    /// Flat triangle whose normal points away from `inside`.
    mutating func addTriangle(_ a: float3, _ b: float3, _ c: float3, color: float4, inside: float3? = nil) {
        var n = simd_cross(b - a, c - a)
        let len = simd_length(n)
        n = len > 1e-9 ? n / len : float3(0, 1, 0)
        if let inside, simd_dot(n, (a + b + c) / 3 - inside) < 0 { n = -n }
        let i0 = addVertex(a, n, color), i1 = addVertex(b, n, color), i2 = addVertex(c, n, color)
        indices += [i0, i1, i2]
    }

    mutating func addQuad(_ a: float3, _ b: float3, _ c: float3, _ d: float3, normal: float3, color: float4) {
        let i0 = addVertex(a, normal, color), i1 = addVertex(b, normal, color)
        let i2 = addVertex(c, normal, color), i3 = addVertex(d, normal, color)
        indices += [i0, i1, i2, i0, i2, i3]
    }

    /// Axis-aligned box (in the current transform).
    mutating func addBox(center: float3, size: float3, color: float4, topColor: float4? = nil) {
        let h = size * 0.5
        let c = center
        let faces: [(float3, float3, float3)] = [
            (float3(1, 0, 0), float3(0, 1, 0), float3(0, 0, 1)),
            (float3(-1, 0, 0), float3(0, 1, 0), float3(0, 0, -1)),
            (float3(0, 1, 0), float3(0, 0, 1), float3(1, 0, 0)),
            (float3(0, -1, 0), float3(0, 0, -1), float3(1, 0, 0)),
            (float3(0, 0, 1), float3(0, 1, 0), float3(-1, 0, 0)),
            (float3(0, 0, -1), float3(0, 1, 0), float3(1, 0, 0)),
        ]
        for (n, u, v) in faces {
            let fc = c + n * h
            let du = u * simd_dot(simd_abs(u), h)
            let dv = v * simd_dot(simd_abs(v), h)
            let col = (n.y > 0.5 ? topColor : nil) ?? color
            addQuad(fc - du - dv, fc - du + dv, fc + du + dv, fc + du - dv, normal: n, color: col)
        }
    }

    /// Box rotated around Y by `yaw` and centered at `center`.
    mutating func addBox(center: float3, size: float3, yaw: Float, color: float4, topColor: float4? = nil) {
        let saved = transform
        transform = transform * float4x4(translation: center) * float4x4.rotationY(yaw)
        addBox(center: .zero, size: size, color: color, topColor: topColor)
        transform = saved
    }

    /// Cylinder / frustum along +Y from `base`. r1 = 0 gives a cone.
    mutating func addCylinder(base: float3, height: Float, r0: Float, r1: Float, segments: Int,
                              color: float4, topColor: float4? = nil, caps: Bool = true, flat: Bool = true, twist: Float = 0) {
        let slope = (r0 - r1) / max(height, 1e-4)
        for i in 0..<segments {
            let a0 = Float(i) / Float(segments) * 2 * .pi + twist
            let a1 = Float(i + 1) / Float(segments) * 2 * .pi + twist
            let d0 = float3(cos(a0), 0, sin(a0)), d1 = float3(cos(a1), 0, sin(a1))
            let p0 = base + d0 * r0, p1 = base + d1 * r0
            let p2 = base + d1 * r1 + float3(0, height, 0), p3 = base + d0 * r1 + float3(0, height, 0)
            if flat {
                let mid = simd_normalize(d0 + d1)
                let n = simd_normalize(float3(mid.x, slope, mid.z))
                if r1 > 1e-5 {
                    addQuad(p0, p1, p2, p3, normal: n, color: color)
                } else {
                    let i0 = addVertex(p0, n, color), i1 = addVertex(p1, n, color), i2 = addVertex(p2, n, color)
                    indices += [i0, i1, i2]
                }
            } else {
                let n0 = simd_normalize(float3(d0.x, slope, d0.z)), n1 = simd_normalize(float3(d1.x, slope, d1.z))
                let i0 = addVertex(p0, n0, color), i1 = addVertex(p1, n1, color)
                let i2 = addVertex(p2, n1, topColor ?? color), i3 = addVertex(p3, n0, topColor ?? color)
                indices += [i0, i1, i2, i0, i2, i3]
            }
            if caps {
                let top = base + float3(0, height, 0)
                if r1 > 1e-5 {
                    let tc = topColor ?? color
                    let i0 = addVertex(top, float3(0, 1, 0), tc), i1 = addVertex(p3, float3(0, 1, 0), tc), i2 = addVertex(p2, float3(0, 1, 0), tc)
                    indices += [i0, i1, i2]
                }
                let i0 = addVertex(base, float3(0, -1, 0), color), i1 = addVertex(p0, float3(0, -1, 0), color), i2 = addVertex(p1, float3(0, -1, 0), color)
                indices += [i0, i1, i2]
            }
        }
    }

    /// Faceted (low-poly) sphere built from an icosahedron, optionally jittered.
    mutating func addIcosphere(center: float3, radius: float3, subdivisions: Int = 1, color: float4,
                               jitter: Float = 0, seed: UInt32 = 1, colorVariation: Float = 0, bottomDarken: Float = 0) {
        let (verts, faces) = MeshBuilder.icosphere(subdivisions: subdivisions)
        var rng = SeededRandom(seed: UInt64(seed))
        let displaced = verts.map { v -> float3 in
            let j = jitter > 0 ? 1 + rng.float(-jitter, jitter) : 1
            return center + v * radius * j
        }
        for f in faces {
            let a = displaced[Int(f.x)], b = displaced[Int(f.y)], c = displaced[Int(f.z)]
            var col = color
            if colorVariation > 0 {
                let k = 1 + rng.float(-colorVariation, colorVariation)
                col = float4(col.x * k, col.y * k, col.z * k, col.w)
            }
            if bottomDarken > 0 {
                let ny = ((a.y + b.y + c.y) / 3 - center.y) / max(radius.y, 1e-4)
                let k = 1 - bottomDarken * saturate(-ny * 0.5 + 0.5)
                col = float4(col.x * k, col.y * k, col.z * k, col.w)
            }
            addTriangle(a, b, c, color: col, inside: center)
        }
    }

    /// Smooth UV sphere (for planets, eyes, lights...).
    mutating func addSphere(center: float3, radius: Float, rings: Int, segments: Int, color: float4) {
        let start = UInt32(vertices.count)
        for r in 0...rings {
            let v = Float(r) / Float(rings)
            let phi = v * .pi
            for s in 0...segments {
                let u = Float(s) / Float(segments)
                let theta = u * 2 * .pi
                let n = float3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
                _ = addVertex(center + n * radius, n, color)
            }
        }
        let w = UInt32(segments + 1)
        for r in 0..<UInt32(rings) {
            for s in 0..<UInt32(segments) {
                let a = start + r * w + s, b = a + 1, c = a + w, d = c + 1
                indices += [a, c, b, b, c, d]
            }
        }
    }

    /// Double-sided flat quad (leaves, sails, banners). Normal is used for lighting only.
    mutating func addCard(center: float3, right: float3, up: float3, color: float4) {
        let n = simd_normalize(simd_cross(right, up))
        addQuad(center - right - up, center + right - up, center + right + up, center - right + up, normal: n, color: color)
    }

    /// Appends another builder's geometry through a transform.
    mutating func append(_ other: MeshBuilder, transform t: float4x4 = .identity) {
        let full = transform * t
        let base = UInt32(vertices.count)
        for v in other.vertices {
            var n = full.transformDirection(v.normal)
            let l = simd_length(n)
            n = l > 0 ? n / l : float3(0, 1, 0)
            vertices.append(MeshVertex(position: full.transformPoint(v.position), normal: n, color: v.color))
        }
        indices += other.indices.map { $0 + base }
    }

    // MARK: Icosphere cache

    private static var icoCache: [Int: ([float3], [SIMD3<UInt32>])] = [:]

    static func icosphere(subdivisions: Int) -> ([float3], [SIMD3<UInt32>]) {
        if let cached = icoCache[subdivisions] { return cached }
        let t: Float = (1 + sqrt(5)) / 2
        var verts: [float3] = [
            float3(-1, t, 0), float3(1, t, 0), float3(-1, -t, 0), float3(1, -t, 0),
            float3(0, -1, t), float3(0, 1, t), float3(0, -1, -t), float3(0, 1, -t),
            float3(t, 0, -1), float3(t, 0, 1), float3(-t, 0, -1), float3(-t, 0, 1),
        ].map { simd_normalize($0) }
        var faces: [SIMD3<UInt32>] = [
            SIMD3(0, 11, 5), SIMD3(0, 5, 1), SIMD3(0, 1, 7), SIMD3(0, 7, 10), SIMD3(0, 10, 11),
            SIMD3(1, 5, 9), SIMD3(5, 11, 4), SIMD3(11, 10, 2), SIMD3(10, 7, 6), SIMD3(7, 1, 8),
            SIMD3(3, 9, 4), SIMD3(3, 4, 2), SIMD3(3, 2, 6), SIMD3(3, 6, 8), SIMD3(3, 8, 9),
            SIMD3(4, 9, 5), SIMD3(2, 4, 11), SIMD3(6, 2, 10), SIMD3(8, 6, 7), SIMD3(9, 8, 1),
        ]
        for _ in 0..<max(subdivisions, 0) {
            var midCache: [UInt64: UInt32] = [:]
            func mid(_ a: UInt32, _ b: UInt32) -> UInt32 {
                let key = a < b ? (UInt64(a) << 32 | UInt64(b)) : (UInt64(b) << 32 | UInt64(a))
                if let m = midCache[key] { return m }
                verts.append(simd_normalize((verts[Int(a)] + verts[Int(b)]) * 0.5))
                let m = UInt32(verts.count - 1)
                midCache[key] = m
                return m
            }
            var next: [SIMD3<UInt32>] = []
            for f in faces {
                let a = mid(f.x, f.y), b = mid(f.y, f.z), c = mid(f.z, f.x)
                next += [SIMD3(f.x, a, c), SIMD3(f.y, b, a), SIMD3(f.z, c, b), SIMD3(a, b, c)]
            }
            faces = next
        }
        icoCache[subdivisions] = (verts, faces)
        return (verts, faces)
    }
}

/// Convenience colour constructor (sRGB-ish hex to linear float4).
func rgb(_ hex: UInt32, emissive: Float = 0) -> float4 {
    func lin(_ c: UInt32) -> Float {
        let v = Float(c) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    return float4(lin((hex >> 16) & 0xFF), lin((hex >> 8) & 0xFF), lin(hex & 0xFF), emissive)
}

func scaleColor(_ c: float4, _ k: Float) -> float4 { float4(c.x * k, c.y * k, c.z * k, c.w) }
func mixColor(_ a: float4, _ b: float4, _ t: Float) -> float4 { a + (b - a) * t }
