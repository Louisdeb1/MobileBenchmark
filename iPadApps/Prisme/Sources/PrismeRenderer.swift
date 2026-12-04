import Metal
import MetalKit
import simd

/// Swift twin of ArenaUniforms (PrismeCommon.h).
struct ArenaUniforms {
    var view: float4
    var params: float4
}

/// Swift twin of LineInstance (PrismeCommon.h): 48 bytes.
struct LineInstance {
    var ab: float4
    var color: float4
    var style: float4
}

/// Draws the arena as glowing segments into the shared HDR pipeline.
final class PrismeRenderer {
    let gpu: GPU
    let post: PostProcessor
    private let linePipeline: MTLRenderPipelineState
    private let backPipeline: MTLRenderPipelineState
    private let lineRing: FrameBufferRing
    private let inflight = DispatchSemaphore(value: 3)
    private var frameIndex = 0

    private(set) var lines: [LineInstance] = []
    var camera = float2.zero
    var halfHeight: Float = 26
    var aspect: Float = 1.4
    var time: Float = 0
    var flash: Float = 0
    var bloom: Float = 1
    var aberration: Float = 0
    var fade: Float = 0

    init(gpu: GPU, outputFormat: MTLPixelFormat) {
        self.gpu = gpu
        post = PostProcessor(gpu: gpu, outputFormat: outputFormat)
        post.bloomThreshold = 0.7
        post.bloomKnee = 0.5
        let color = [PostProcessor.colorFormat]
        let depth = PostProcessor.depthFormat
        let samples = PostProcessor.sampleCount
        linePipeline = gpu.renderPipeline("Lines", vertex: "prismeLineVertex", fragment: "prismeLineFragment",
                                          colors: color, depth: depth, samples: samples, blend: .additive)
        backPipeline = gpu.renderPipeline("Backdrop", vertex: "prismeBackVertex", fragment: "prismeBackFragment",
                                          colors: color, depth: depth, samples: samples)
        lineRing = FrameBufferRing(gpu: gpu, initialLength: 12_000 * MemoryLayout<LineInstance>.stride, label: "Prisme lines")
        lines.reserveCapacity(12_000)
    }

    var halfWidth: Float { halfHeight * aspect }

    // MARK: Building

    func begin() { lines.removeAll(keepingCapacity: true) }

    func line(_ a: float2, _ b: float2, color: float3, intensity: Float, width: Float, glow: Float, halo: Float = 0.5) {
        lines.append(LineInstance(ab: float4(a.x, a.y, b.x, b.y), color: float4(color.x, color.y, color.z, intensity),
                                  style: float4(width, glow, halo, 0)))
    }

    /// Draws segments given in local coordinates, rotated by `angle`, scaled and moved to `center`.
    func shape(_ segs: [Seg], at center: float2, angle: Float, scale: Float, color: float3, intensity: Float,
               width: Float, glow: Float, halo: Float = 0.55) {
        let c = cos(angle) * scale, s = sin(angle) * scale
        for seg in segs {
            let a = center + float2(seg.a.x * c - seg.a.y * s, seg.a.x * s + seg.a.y * c)
            let b = center + float2(seg.b.x * c - seg.b.y * s, seg.b.x * s + seg.b.y * c)
            line(a, b, color: color, intensity: intensity, width: width, glow: glow, halo: halo)
        }
    }

    func circle(at center: float2, radius: Float, segments: Int, color: float3, intensity: Float, width: Float,
                glow: Float, phase: Float = 0, dashed: Bool = false) {
        let step = 2 * Float.pi / Float(segments)
        for k in 0..<segments {
            if dashed && k % 2 == 1 { continue }
            let a0 = phase + Float(k) * step, a1 = a0 + step
            line(center + float2(cos(a0), sin(a0)) * radius, center + float2(cos(a1), sin(a1)) * radius,
                 color: color, intensity: intensity, width: width, glow: glow)
        }
    }

    // MARK: Frame

    func render(in view: MTKView) {
        let size = view.drawableSize
        let width = Int(size.width), height = Int(size.height)
        guard width > 0, height > 0 else { return }
        inflight.wait()
        frameIndex += 1
        post.resize(width: width, height: height)
        aspect = Float(width) / Float(height)

        var u = ArenaUniforms(view: float4(camera.x, camera.y, halfWidth, halfHeight),
                              params: float4(time, 2 * halfHeight / Float(height), flash, 0))
        let stride = MemoryLayout<LineInstance>.stride
        let count = lines.count
        let buf = lineRing.buffer(frame: frameIndex, minimumLength: max(count, 1) * stride)
        if count > 0 {
            lines.withUnsafeBytes { src in buf.contents().copyMemory(from: src.baseAddress!, byteCount: src.count) }
        }

        guard let cb = gpu.queue.makeCommandBuffer() else { inflight.signal(); return }
        cb.label = "Prisme frame"
        if let enc = cb.makeRenderCommandEncoder(descriptor: post.makeScenePass()) {
            enc.label = "Arena"
            enc.setCullMode(.none)
            enc.setDepthStencilState(gpu.depthState(write: false, compare: .always))
            enc.setRenderPipelineState(backPipeline)
            enc.setVertexBytes(&u, length: MemoryLayout<ArenaUniforms>.stride, index: 1)
            enc.setFragmentBytes(&u, length: MemoryLayout<ArenaUniforms>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if count > 0 {
                enc.setRenderPipelineState(linePipeline)
                enc.setVertexBuffer(buf, offset: 0, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            }
            enc.endEncoding()
        }

        if let drawable = view.currentDrawable {
            var pu = PostUniforms()
            pu.exposure = 1.0
            pu.params.y = 0.16 * bloom
            pu.params.z = 0.55
            pu.params.w = 1.12
            pu.misc = float4(time, 0.014, 1.06, 0)
            pu.grade = float4(0.2, 0.25, 0.0012 + aberration, 0.2)
            pu.rays = float4(0.5, 0.5, 0, aspect)
            pu.rayColor.w = 0
            pu.fade = fade
            pu.flash = float4(0.85 * flash * 0.22, 0.8 * flash * 0.22, flash * 0.25, 0)
            post.finish(commandBuffer: cb, output: drawable.texture, uniforms: pu)
            cb.present(drawable)
        }
        let sem = inflight
        cb.addCompletedHandler { _ in sem.signal() }
        cb.commit()
    }
}

/// A segment in a shape's local space (unit radius).
struct Seg {
    var a: float2
    var b: float2
}

/// Outlines of everything in the arena, in local units.
enum Shapes {
    static func loop(_ points: [float2], scale: Float = 1, rotate: Float = 0) -> [Seg] {
        let c = cos(rotate), s = sin(rotate)
        let p = points.map { float2($0.x * c - $0.y * s, $0.x * s + $0.y * c) * scale }
        return p.indices.map { Seg(a: p[$0], b: p[($0 + 1) % p.count]) }
    }

    static func pinwheel(blades: Int) -> [Seg] {
        var out: [Seg] = []
        for k in 0..<blades {
            let a = Float(k) / Float(blades) * 2 * .pi
            let tip = float2(cos(a), sin(a))
            let back = float2(cos(a + 1.0), sin(a + 1.0)) * 0.55
            out.append(Seg(a: .zero, b: tip))
            out.append(Seg(a: tip, b: back))
            out.append(Seg(a: back, b: .zero))
        }
        return out
    }

    static let ship: [Seg] = loop([float2(1.15, 0), float2(-0.75, 0.85), float2(-0.35, 0), float2(-0.75, -0.85)])
        + loop([float2(0.45, 0), float2(-0.2, 0.3), float2(-0.05, 0), float2(-0.2, -0.3)])
    static let shard: [Seg] = loop([float2(1, 0), float2(0, 0.7), float2(-1, 0), float2(0, -0.7)])
        + loop([float2(1, 0), float2(0, 0.7), float2(-1, 0), float2(0, -0.7)], scale: 0.42)
    static let spindle: [Seg] = loop([float2(1, 0), float2(0.35, 0.5), float2(-0.35, 0.5), float2(-1, 0),
                                      float2(-0.35, -0.5), float2(0.35, -0.5)])
        + [Seg(a: float2(-0.6, 0), b: float2(0.6, 0))]
    static let bramble: [Seg] = pinwheel(blades: 4)
    static let sprig: [Seg] = pinwheel(blades: 3)
    static let prism: [Seg] = loop([float2(1, 0), float2(-0.55, 0.87), float2(-0.55, -0.87)])
    static let prismCore: [Seg] = loop([float2(1, 0), float2(-0.55, 0.87), float2(-0.55, -0.87)], scale: 0.4, rotate: .pi)
    static let swarm: [Seg] = loop([float2(0.7, 0.7), float2(-0.7, 0.7), float2(-0.7, -0.7), float2(0.7, -0.7)])
    static let geom: [Seg] = loop([float2(1, 0), float2(0, 0.6), float2(-1, 0), float2(0, -0.6)])

    static func of(_ kind: EnemyKind) -> [Seg] {
        switch kind {
        case .shard: return shard
        case .spindle: return spindle
        case .bramble: return bramble
        case .sprig: return sprig
        case .prism: return prism
        case .well: return []
        case .swarm: return swarm
        }
    }
}
