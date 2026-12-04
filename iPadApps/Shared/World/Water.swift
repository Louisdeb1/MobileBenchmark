import Metal
import simd

/// Swift twin of WaterStyle (Water.metal).
struct WaterStyle {
    var shallow: float4
    var deep: float4
    var params: float4   // wave strength, clarity, foam, ice

    static let tropical = WaterStyle(shallow: rgb(0x34D6C8), deep: rgb(0x0A3C78), params: float4(1, 0.28, 1, 0))
    static let northern = WaterStyle(shallow: rgb(0x4E9C9A), deep: rgb(0x0E2C40), params: float4(0.9, 0.22, 0.8, 0))
}

final class WaterRenderer {
    private let gpu: GPU
    private let world: WorldData
    private let pipeline: MTLRenderPipelineState
    var style: WaterStyle

    init(gpu: GPU, world: WorldData, style: WaterStyle) {
        self.gpu = gpu
        self.world = world
        self.style = style
        pipeline = gpu.renderPipeline("Water", vertex: "waterVertex", fragment: "waterFragment",
                                      colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                      samples: PostProcessor.sampleCount, blend: .alpha)
    }

    func draw(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int, skyLUT: MTLTexture,
              shadow0: MTLTexture, shadow1: MTLTexture) {
        var s = style
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(gpu.depthState(write: true, compare: .greater))
        enc.setCullMode(.none)
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 0)
        enc.setFragmentBuffer(frameUniforms, offset: offset, index: 0)
        enc.setFragmentBytes(&s, length: MemoryLayout<WaterStyle>.stride, index: 1)
        enc.setFragmentTexture(skyLUT, index: 0)
        enc.setFragmentTexture(world.heightTexture, index: 1)
        enc.setFragmentTexture(shadow0, index: 2)
        enc.setFragmentTexture(shadow1, index: 3)
        enc.setFragmentTexture(world.horizonShadow, index: 4)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
    }
}
