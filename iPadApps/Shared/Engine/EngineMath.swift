import Foundation
import simd

typealias float2 = SIMD2<Float>
typealias float3 = SIMD3<Float>
typealias float4 = SIMD4<Float>
typealias float4x4 = simd_float4x4

extension float4x4 {
    static let identity = matrix_identity_float4x4

    init(translation t: float3) {
        self.init(columns: (float4(1, 0, 0, 0), float4(0, 1, 0, 0), float4(0, 0, 1, 0), float4(t.x, t.y, t.z, 1)))
    }

    init(scale s: float3) {
        self.init(columns: (float4(s.x, 0, 0, 0), float4(0, s.y, 0, 0), float4(0, 0, s.z, 0), float4(0, 0, 0, 1)))
    }

    init(uniformScale s: Float) { self.init(scale: float3(s, s, s)) }

    /// Rotation of `angle` radians around a normalized axis (right-handed).
    init(rotation angle: Float, axis: float3) {
        let a = simd_normalize(axis)
        let c = cos(angle), s = sin(angle), t = 1 - c
        self.init(columns: (
            float4(t * a.x * a.x + c, t * a.x * a.y + s * a.z, t * a.x * a.z - s * a.y, 0),
            float4(t * a.x * a.y - s * a.z, t * a.y * a.y + c, t * a.y * a.z + s * a.x, 0),
            float4(t * a.x * a.z + s * a.y, t * a.y * a.z - s * a.x, t * a.z * a.z + c, 0),
            float4(0, 0, 0, 1)
        ))
    }

    static func rotationX(_ a: Float) -> float4x4 { float4x4(rotation: a, axis: float3(1, 0, 0)) }
    static func rotationY(_ a: Float) -> float4x4 { float4x4(rotation: a, axis: float3(0, 1, 0)) }
    static func rotationZ(_ a: Float) -> float4x4 { float4x4(rotation: a, axis: float3(0, 0, 1)) }

    /// Right-handed look-at view matrix (camera looks down -Z).
    static func lookAt(eye: float3, target: float3, up: float3) -> float4x4 {
        let f = simd_normalize(target - eye)
        var s = simd_cross(f, up)
        if simd_length_squared(s) < 1e-8 { s = simd_cross(f, float3(0, 0, 1)) }
        s = simd_normalize(s)
        let u = simd_cross(s, f)
        return float4x4(columns: (
            float4(s.x, u.x, -f.x, 0),
            float4(s.y, u.y, -f.y, 0),
            float4(s.z, u.z, -f.z, 0),
            float4(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)
        ))
    }

    /// Infinite perspective with reversed depth: near plane -> 1, infinity -> 0.
    static func perspectiveReversedInfinite(fovY: Float, aspect: Float, near: Float) -> float4x4 {
        let f = 1 / tan(fovY * 0.5)
        return float4x4(columns: (
            float4(f / aspect, 0, 0, 0),
            float4(0, f, 0, 0),
            float4(0, 0, 0, -1),
            float4(0, 0, near, 0)
        ))
    }

    /// Orthographic projection with Metal depth range [0, 1] (near -> 0).
    static func orthographic(left: Float, right: Float, bottom: Float, top: Float, near: Float, far: Float) -> float4x4 {
        float4x4(columns: (
            float4(2 / (right - left), 0, 0, 0),
            float4(0, 2 / (top - bottom), 0, 0),
            float4(0, 0, -1 / (far - near), 0),
            float4(-(right + left) / (right - left), -(top + bottom) / (top - bottom), -near / (far - near), 1)
        ))
    }

    var translation: float3 { float3(columns.3.x, columns.3.y, columns.3.z) }

    func transformPoint(_ p: float3) -> float3 {
        let r = self * float4(p.x, p.y, p.z, 1)
        return float3(r.x, r.y, r.z) / r.w
    }

    func transformDirection(_ d: float3) -> float3 {
        let r = self * float4(d.x, d.y, d.z, 0)
        return float3(r.x, r.y, r.z)
    }
}

extension float3 {
    var xz: float2 { float2(x, z) }
    init(_ xz: float2, y: Float) { self.init(xz.x, y, xz.y) }
}

extension float4 {
    var xyz: float3 { float3(x, y, z) }
    init(_ v: float3, _ w: Float) { self.init(v.x, v.y, v.z, w) }
}

@inline(__always) func clampf(_ x: Float, _ a: Float, _ b: Float) -> Float { min(max(x, a), b) }
@inline(__always) func saturate(_ x: Float) -> Float { min(max(x, 0), 1) }
@inline(__always) func mixf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func smoothstepf(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = saturate((x - e0) / (e1 - e0))
    return t * t * (3 - 2 * t)
}

/// Shortest signed difference between two angles (radians).
@inline(__always) func angleDelta(_ from: Float, _ to: Float) -> Float {
    var d = (to - from).truncatingRemainder(dividingBy: 2 * .pi)
    if d > .pi { d -= 2 * .pi }
    if d < -.pi { d += 2 * .pi }
    return d
}

/// Frame-rate independent exponential smoothing factor.
@inline(__always) func damp(_ rate: Float, _ dt: Float) -> Float { 1 - exp(-rate * dt) }

func luminance(_ c: float3) -> Float { simd_dot(c, float3(0.2126, 0.7152, 0.0722)) }

/// Frustum planes (left, right, bottom, top, near) extracted from a view-projection matrix.
struct Frustum {
    var planes: [float4] = []

    init(viewProj m: float4x4) {
        let r0 = float4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x)
        let r1 = float4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y)
        let r2 = float4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)
        let r3 = float4(m.columns.0.w, m.columns.1.w, m.columns.2.w, m.columns.3.w)
        // Reversed depth: near plane is z_ndc <= w (r3 - r2 >= 0).
        planes = [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r3 - r2].map { p in
            let n = simd_length(float3(p.x, p.y, p.z))
            return p / max(n, 1e-6)
        }
    }

    func intersects(min lo: float3, max hi: float3) -> Bool {
        for p in planes {
            let v = float3(p.x >= 0 ? hi.x : lo.x, p.y >= 0 ? hi.y : lo.y, p.z >= 0 ? hi.z : lo.z)
            if p.x * v.x + p.y * v.y + p.z * v.z + p.w < 0 { return false }
        }
        return true
    }

    func intersects(center: float3, radius: Float) -> Bool {
        for p in planes where p.x * center.x + p.y * center.y + p.z * center.z + p.w < -radius { return false }
        return true
    }
}

/// Small deterministic RNG (SplitMix64) for procedural placement.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func float() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func float(_ a: Float, _ b: Float) -> Float { a + (b - a) * float() }
    mutating func int(_ n: Int) -> Int { n <= 0 ? 0 : Int(next() % UInt64(n)) }
    mutating func chance(_ p: Float) -> Bool { float() < p }
    mutating func pick<T>(_ items: [T]) -> T { items[int(items.count)] }
}

/// Integer hash helpers (CPU side), used for stable per-cell randomness.
@inline(__always) func hash32(_ x: UInt32) -> UInt32 {
    var x = x
    x ^= x >> 16; x &*= 0x7FEB_352D
    x ^= x >> 15; x &*= 0x846C_A68B
    x ^= x >> 16
    return x
}

@inline(__always) func hashCell(_ x: Int, _ y: Int, _ seed: UInt32) -> UInt32 {
    hash32(UInt32(truncatingIfNeeded: x) &* 1_597_334_677 ^ hash32(UInt32(truncatingIfNeeded: y) &* 3_812_015_801 &+ seed))
}

@inline(__always) func hashFloat(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
    Float(hashCell(x, y, seed) >> 8) / Float(1 << 24)
}

/// 2D value noise in [0, 1] (CPU), for gameplay-side variation.
func valueNoise(_ x: Float, _ y: Float, seed: UInt32) -> Float {
    let xi = Int(floor(x)), yi = Int(floor(y))
    let fx = x - floor(x), fy = y - floor(y)
    let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
    let a = hashFloat(xi, yi, seed), b = hashFloat(xi + 1, yi, seed)
    let c = hashFloat(xi, yi + 1, seed), d = hashFloat(xi + 1, yi + 1, seed)
    return mixf(mixf(a, b, ux), mixf(c, d, ux), uy)
}
