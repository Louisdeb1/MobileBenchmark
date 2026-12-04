import Metal
import simd

struct PostUniforms {
    var params = float4(1, 0.06, 0.35, 1.08)  // exposure, bloom strength, vignette, saturation
    var tint = float4(1, 1, 1, 0)               // rgb multiply, w fade to black
    var flash = float4(0, 0, 0, 0)
    var misc = float4(0, 0.012, 1.04, 0)        // time, grain, contrast, underwater
    var rays = float4(0.5, 0.5, 0, 1)           // light uv, shafts strength, aspect
    var rayColor = float4(1, 0.9, 0.7, 0)       // light colour, lens flare strength
    var grade = float4(0.3, 0.35, 0, 0.5)       // vibrance, sharpen, chromatic aberration, split toning

    var exposure: Float { get { params.x } set { params.x = newValue } }
    var bloomStrength: Float { get { params.y } set { params.y = newValue } }
    var fade: Float { get { tint.w } set { tint.w = newValue } }
}

/// Owns the HDR scene targets (4x MSAA resolved to RGBA16F) and the bloom + tone-mapping chain.
final class PostProcessor {
    static let colorFormat: MTLPixelFormat = .rgba16Float
    static let depthFormat: MTLPixelFormat = .depth32Float
    static let sampleCount = 4

    private let gpu: GPU
    private(set) var width = 0
    private(set) var height = 0
    private var msaaColor: MTLTexture?
    private var msaaDepth: MTLTexture?
    private(set) var hdr: MTLTexture?
    private var down: [MTLTexture] = []
    private var up: [MTLTexture] = []
    private var rayA: MTLTexture?
    private var rayB: MTLTexture?
    /// Resolved scene depth (sample 0), used to find the sky for light shafts.
    private(set) var depth: MTLTexture?
    let supportsDepthResolve: Bool
    private let composite: MTLRenderPipelineState
    var bloomThreshold: Float = 1.1
    var bloomKnee: Float = 0.6

    init(gpu: GPU, outputFormat: MTLPixelFormat) {
        self.gpu = gpu
        composite = gpu.renderPipeline("Composite", vertex: "postVertex", fragment: "compositeFragment", colors: [outputFormat])
        supportsDepthResolve = gpu.device.supportsFamily(.apple3)
    }

    func resize(width w: Int, height h: Int) {
        guard w > 0, h > 0, w != width || h != height else { return }
        width = w
        height = h
        msaaColor = gpu.texture(Self.colorFormat, w, h, usage: .renderTarget, storage: gpu.transientStorage, samples: Self.sampleCount, label: "MSAA color")
        msaaDepth = gpu.texture(Self.depthFormat, w, h, usage: .renderTarget, storage: gpu.transientStorage, samples: Self.sampleCount, label: "MSAA depth")
        hdr = gpu.texture(Self.colorFormat, w, h, usage: [.renderTarget, .shaderRead], label: "HDR")
        depth = supportsDepthResolve
            ? gpu.texture(Self.depthFormat, w, h, usage: [.renderTarget, .shaderRead], label: "Resolved depth") : nil
        rayA = gpu.texture(Self.colorFormat, max(w / 4, 1), max(h / 4, 1), usage: [.shaderRead, .shaderWrite], label: "Rays A")
        rayB = gpu.texture(Self.colorFormat, max(w / 4, 1), max(h / 4, 1), usage: [.shaderRead, .shaderWrite], label: "Rays B")
        down = []
        up = []
        var lw = w / 2, lh = h / 2
        for i in 0..<6 {
            down.append(gpu.texture(Self.colorFormat, lw, lh, usage: [.shaderRead, .shaderWrite], label: "Bloom down \(i)"))
            up.append(gpu.texture(Self.colorFormat, lw, lh, usage: [.shaderRead, .shaderWrite], label: "Bloom up \(i)"))
            lw = max(lw / 2, 1)
            lh = max(lh / 2, 1)
        }
    }

    /// Main HDR scene pass (reversed depth: cleared to 0).
    func makeScenePass(clearColor: float3 = .zero) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = msaaColor
        pass.colorAttachments[0].resolveTexture = hdr
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColor(red: Double(clearColor.x), green: Double(clearColor.y), blue: Double(clearColor.z), alpha: 1)
        pass.depthAttachment.texture = msaaDepth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 0
        if let depth {
            pass.depthAttachment.resolveTexture = depth
            pass.depthAttachment.depthResolveFilter = .sample0
            pass.depthAttachment.storeAction = .multisampleResolve
        } else {
            pass.depthAttachment.storeAction = .dontCare
        }
        return pass
    }

    func finish(commandBuffer: MTLCommandBuffer, output: MTLTexture, uniforms: PostUniforms) {
        guard let hdr, !down.isEmpty else { return }
        if let enc = commandBuffer.makeComputeCommandEncoder() {
            enc.label = "Bloom"
            var bp = float4(bloomThreshold, bloomKnee, uniforms.exposure, 0)
            enc.setTexture(hdr, index: 0)
            enc.setTexture(down[0], index: 1)
            enc.setBytes(&bp, length: MemoryLayout<float4>.stride, index: 0)
            gpu.dispatch2D(enc, gpu.compute("bloomPrefilter"), down[0].width, down[0].height)
            for i in 1..<down.count {
                enc.setTexture(down[i - 1], index: 0)
                enc.setTexture(down[i], index: 1)
                gpu.dispatch2D(enc, gpu.compute("bloomDownsample"), down[i].width, down[i].height)
            }
            let last = down.count - 1
            var lower = down[last]
            for i in stride(from: last - 1, through: 0, by: -1) {
                enc.setTexture(lower, index: 0)
                enc.setTexture(down[i], index: 1)
                enc.setTexture(up[i], index: 2)
                gpu.dispatch2D(enc, gpu.compute("bloomUpsample"), up[i].width, up[i].height)
                lower = up[i]
            }
            if uniforms.rays.z > 0 || uniforms.rayColor.w > 0, let rayA, let rayB {
                var u = uniforms
                var opts = float4(depth != nil ? 1 : 0, 0, 0, 0)
                enc.setTexture(hdr, index: 0)
                enc.setTexture(depth, index: 1)
                enc.setTexture(rayA, index: 2)
                enc.setBytes(&u, length: MemoryLayout<PostUniforms>.stride, index: 0)
                enc.setBytes(&opts, length: MemoryLayout<float4>.stride, index: 1)
                gpu.dispatch2D(enc, gpu.compute("godRayMask"), rayA.width, rayA.height)
                // Fine pass (gaps between coarse taps), then coarse pass with decay.
                var fine = float4(0.92 / 576, 1, 0, 0)
                enc.setTexture(rayA, index: 0)
                enc.setTexture(rayB, index: 1)
                enc.setBytes(&fine, length: MemoryLayout<float4>.stride, index: 1)
                gpu.dispatch2D(enc, gpu.compute("godRayBlur"), rayB.width, rayB.height)
                var coarse = float4(0.92 / 24, 0.955, 0, 0)
                enc.setTexture(rayB, index: 0)
                enc.setTexture(rayA, index: 1)
                enc.setBytes(&coarse, length: MemoryLayout<float4>.stride, index: 1)
                gpu.dispatch2D(enc, gpu.compute("godRayBlur"), rayA.width, rayA.height)
            }
            enc.endEncoding()
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = output
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            enc.label = "Composite"
            var u = uniforms
            enc.setRenderPipelineState(composite)
            enc.setFragmentTexture(hdr, index: 0)
            enc.setFragmentTexture(up[0], index: 1)
            enc.setFragmentTexture(rayA, index: 2)
            enc.setFragmentBytes(&u, length: MemoryLayout<PostUniforms>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
    }
}
