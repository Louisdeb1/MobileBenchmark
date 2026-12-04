import Metal
import simd

/// Swift twin of GrassParams (Grass.metal).
struct GrassParams {
    var grid: float4
    var params: float4
}

final class GrassRenderer {
    private let gpu: GPU
    private let world: WorldData
    private let pipeline: MTLRenderPipelineState
    var bladesPerSide = 190
    var spacing: Float = 0.27
    var heightScale: Float = 1
    var density: Float = 0.9
    var flowerAmount: Float = 0.05
    var enabled = true

    init(gpu: GPU, world: WorldData) {
        self.gpu = gpu
        self.world = world
        pipeline = gpu.renderPipeline("Grass", vertex: "grassVertex", fragment: "litFragment",
                                      colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                      samples: PostProcessor.sampleCount)
    }

    func draw(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int, camera: float3,
              style: TerrainStyle, skyLUT: MTLTexture, shadow0: MTLTexture, shadow1: MTLTexture) {
        guard enabled else { return }
        // Skip when the camera is far above the ground (grass would be sub-pixel).
        let ground = world.height(x: camera.x, z: camera.z)
        if camera.y - ground > 60 { return }
        let half = Float(bladesPerSide) * spacing * 0.5
        let originCell = float2(((camera.x - half) / spacing).rounded(.down), ((camera.z - half) / spacing).rounded(.down))
        var params = GrassParams(grid: float4(originCell.x, originCell.y, spacing, Float(bladesPerSide)),
                                 params: float4(half * 0.98, heightScale, density, flowerAmount))
        var s = style
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(gpu.depthState(write: true, compare: .greater))
        enc.setCullMode(.none)
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 0)
        enc.setVertexBytes(&params, length: MemoryLayout<GrassParams>.stride, index: 1)
        enc.setVertexBytes(&s, length: MemoryLayout<TerrainStyle>.stride, index: 2)
        enc.setVertexTexture(world.heightTexture, index: 0)
        enc.setVertexTexture(world.biomeTexture, index: 1)
        enc.setVertexTexture(world.normalTexture, index: 2)
        enc.setFragmentBuffer(frameUniforms, offset: offset, index: 0)
        enc.setFragmentTexture(skyLUT, index: 0)
        enc.setFragmentTexture(shadow0, index: 1)
        enc.setFragmentTexture(shadow1, index: 2)
        enc.setFragmentTexture(world.horizonShadow, index: 3)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 15 * bladesPerSide * bladesPerSide)
    }
}
