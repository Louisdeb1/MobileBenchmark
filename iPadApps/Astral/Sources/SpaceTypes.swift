import Foundation
import simd

typealias double3 = SIMD3<Double>

/// Swift twin of SpaceUniforms (AstralCommon.h).
struct SpaceUniforms {
    var viewProj = float4x4.identity
    var invViewProj = float4x4.identity
    var starPos = float4.zero
    var starColor = float4.zero
    var ambient = float4.zero
    var nebulaA = float4.zero
    var nebulaB = float4.zero
    var shadow0 = float4.zero
    var shadow1 = float4.zero
    var hole = float4.zero
    var holeDisk = float4.zero
    var cameraFwd = float4.zero
    var dust = float4.zero
    var dustVel = float4.zero
}

/// Swift twin of ObjectInstance (EngineCommon.h): 96 bytes.
struct ObjectInstance {
    var model: float4x4
    var tint: float4
    var extra: float4
}

/// Swift twin of SpriteInstance (AstralCommon.h).
struct SpriteInstance {
    var posSize: float4
    var color: float4
    var axis: float4
}

/// Swift twin of PlanetParams (AstralCommon.h).
struct PlanetParams {
    var model = float4x4.identity
    var rotation = float4x4.identity
    var center = float4.zero
    var atmo = float4.zero
    var glow = float4.zero
    var params = float4.zero
    var ring = float4.zero
    var ringColor = float4.zero
    var detail = float4.zero
    var cloudColor = float4.zero
}

/// Swift twin of BakeParams (AstralCommon.h).
struct BakeParams {
    var c0 = float4.zero
    var c1 = float4.zero
    var c2 = float4.zero
    var c3 = float4.zero
    var p = float4.zero
    var q = float4.zero
}

/// Sprite shapes understood by astralSpriteFragment.
enum SpriteShape: Float {
    case dot = 0, streak = 1, ring = 2, corona = 3, star = 4
}

// MARK: - Conversions

@inline(__always) func f3(_ d: double3) -> float3 { float3(Float(d.x), Float(d.y), Float(d.z)) }
@inline(__always) func d3(_ f: float3) -> double3 { double3(Double(f.x), Double(f.y), Double(f.z)) }

/// Linear colour (alpha 0) from an sRGB hex value, as a float3.
func hex3(_ hex: UInt32) -> float3 { rgb(hex).xyz }

extension simd_quatf {
    static let identityRotation = simd_quatf(angle: 0, axis: float3(0, 1, 0))

    var forward: float3 { act(float3(0, 0, -1)) }
    var up: float3 { act(float3(0, 1, 0)) }
    var right: float3 { act(float3(1, 0, 0)) }

    /// Rotation that looks along `forward` with the given approximate up vector.
    static func looking(_ forward: float3, up: float3 = float3(0, 1, 0)) -> simd_quatf {
        let f = simd_normalize(forward)
        var r = simd_cross(f, up)
        if simd_length_squared(r) < 1e-6 { r = simd_cross(f, float3(1, 0, 0)) }
        r = simd_normalize(r)
        let u = simd_cross(r, f)
        let m = float3x3(columns: (r, u, -f))
        return simd_quatf(m)
    }
}

/// Model matrix from a camera-relative position, a rotation and a scale.
func modelMatrix(_ position: float3, _ rotation: simd_quatf, _ scale: float3) -> float4x4 {
    float4x4(translation: position) * float4x4(rotation) * float4x4(scale: scale)
}

func modelMatrix(_ position: float3, _ rotation: simd_quatf, _ scale: Float) -> float4x4 {
    modelMatrix(position, rotation, float3(repeating: scale))
}

/// Point on a circular orbit in the XZ plane, raised by an elevation angle.
func orbitPoint(radius: Double, angle: Double, elevation: Double = 0) -> double3 {
    double3(cos(angle) * cos(elevation) * radius, sin(elevation) * radius, sin(angle) * cos(elevation) * radius)
}

/// Distances in French: metres, kilometres, then thousands of kilometres.
func formatDistance(_ meters: Double) -> String {
    if meters < 1000 { return "\(Int(meters)) m" }
    if meters < 100_000 { return String(format: "%.1f km", meters / 1000).replacingOccurrences(of: ".", with: ",") }
    if meters < 10_000_000 { return "\(Int(meters / 1000)) km" }
    return String(format: "%.1f Mm", meters / 1_000_000).replacingOccurrences(of: ".", with: ",")
}

func formatSpeed(_ mps: Float) -> String {
    if mps < 1000 { return "\(Int(mps)) m/s" }
    return String(format: "%.1f km/s", mps / 1000).replacingOccurrences(of: ".", with: ",")
}

func formatDuration(_ seconds: Double) -> String {
    if !seconds.isFinite || seconds > 359_999 { return "—" }
    let s = Int(seconds)
    if s < 60 { return "\(s) s" }
    if s < 3600 { return "\(s / 60) min \(s % 60) s" }
    return "\(s / 3600) h \((s % 3600) / 60) min"
}

func formatCredits(_ value: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "fr_FR")
    return (f.string(from: NSNumber(value: value)) ?? "\(value)") + " Cr"
}

/// Distance from a point to a segment (all in doubles), and the parameter of the closest point.
func segmentDistance(_ p: double3, _ a: double3, _ b: double3) -> (distance: Double, t: Double) {
    let ab = b - a
    let len2 = simd_length_squared(ab)
    let t = len2 > 0 ? min(max(simd_dot(p - a, ab) / len2, 0), 1) : 0
    return (simd_length(p - (a + ab * t)), t)
}
