import Metal
import simd

/// Two shadow cascades following the camera, stabilised by snapping to shadow-map texels.
final class ShadowRenderer {
    static let format: MTLPixelFormat = .depth32Float
    let size: Int
    let maps: [MTLTexture]
    var radii: [Float] = [55, 480]
    private(set) var viewProj: [float4x4] = [.identity, .identity]
    private(set) var centers: [float2] = [.zero, .zero]

    init(gpu: GPU, size: Int = 2048) {
        self.size = size
        maps = (0..<2).map { i in
            gpu.texture(Self.format, size, size, usage: [.renderTarget, .shaderRead], label: "Shadow cascade \(i)")
        }
    }

    func update(camera: float3, forward: float3, lightDir: float3) {
        let up: float3 = abs(lightDir.y) > 0.99 ? float3(1, 0, 0) : float3(0, 1, 0)
        let rotation = float4x4.lookAt(eye: lightDir, target: .zero, up: up)
        var flat = float3(forward.x, 0, forward.z)
        flat = simd_length(flat) > 1e-3 ? simd_normalize(flat) : .zero
        for c in 0..<2 {
            let r = radii[c]
            let center = camera + flat * r * 0.5
            let lc = rotation * float4(center, 1)
            let texel = 2 * r / Float(size)
            let x = (lc.x / texel).rounded(.down) * texel
            let y = (lc.y / texel).rounded(.down) * texel
            let depth = -lc.z
            let proj = float4x4.orthographic(left: x - r, right: x + r, bottom: y - r, top: y + r,
                                             near: depth - 2500, far: depth + 2500)
            viewProj[c] = proj * rotation
            centers[c] = center.xz
        }
    }

    func pass(_ cascade: Int) -> MTLRenderPassDescriptor {
        let p = MTLRenderPassDescriptor()
        p.depthAttachment.texture = maps[cascade]
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.storeAction = .store
        p.depthAttachment.clearDepth = 1
        return p
    }

    var cascades: [(center: float2, radius: Float)] {
        [(centers[0], radii[0]), (centers[1], radii[1])]
    }
}
