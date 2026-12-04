import Metal
import simd

/// GPU billboard (Swift twin of Particle in Particles.metal).
struct ParticleGPU {
    var posSize: float4
    var color: float4
}

struct WeatherParams {
    var a: float4
    var b: float4
}

enum WeatherKind: Int {
    case rain = 0, snow, fireflies, pollen
}

/// CPU-simulated particles (sparks, smoke, embers, magic) plus stateless weather layers.
final class ParticleSystem {
    struct P {
        var position: float3
        var velocity: float3
        var life: Float
        var maxLife: Float
        var size: Float
        var sizeEnd: Float
        var color: float4
        var colorEnd: float4
        var gravity: Float
        var drag: Float
    }

    private let gpu: GPU
    private let pipeline: MTLRenderPipelineState
    private let weatherPipeline: MTLRenderPipelineState
    private let ring: FrameBufferRing
    private(set) var particles: [P] = []
    private var uploaded = 0
    private var buffer: MTLBuffer?
    var maxParticles = 6000
    private var rng = SeededRandom(seed: 42)

    /// Weather layers to draw this frame: (kind, intensity 0..1).
    var weather: [(kind: WeatherKind, intensity: Float)] = []

    init(gpu: GPU) {
        self.gpu = gpu
        pipeline = gpu.renderPipeline("Particles", vertex: "particleVertex", fragment: "particleFragment",
                                      colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                      samples: PostProcessor.sampleCount, blend: .premultiplied)
        weatherPipeline = gpu.renderPipeline("Weather", vertex: "weatherVertex", fragment: "particleFragment",
                                             colors: [PostProcessor.colorFormat], depth: PostProcessor.depthFormat,
                                             samples: PostProcessor.sampleCount, blend: .premultiplied)
        ring = FrameBufferRing(gpu: gpu, initialLength: 6000 * MemoryLayout<ParticleGPU>.stride, label: "Particles")
    }

    /// Emits one particle. Colours are premultiplied HDR radiance; alpha 0 = additive.
    func emit(position: float3, velocity: float3, life: Float, size: Float, sizeEnd: Float? = nil,
              color: float4, colorEnd: float4? = nil, gravity: Float = 0, drag: Float = 0.5) {
        guard particles.count < maxParticles else { return }
        particles.append(P(position: position, velocity: velocity, life: life, maxLife: life, size: size,
                           sizeEnd: sizeEnd ?? size, color: color, colorEnd: colorEnd ?? float4(color.xyz * 0, 0),
                           gravity: gravity, drag: drag))
    }

    /// Spherical burst of sparkles.
    func burst(at p: float3, count: Int, color: float3, speed: Float = 4, size: Float = 0.08,
               life: Float = 1.2, gravity: Float = 3, additive: Bool = true) {
        for _ in 0..<count {
            var d = float3(rng.float(-1, 1), rng.float(-0.2, 1), rng.float(-1, 1))
            if simd_length(d) < 1e-3 { d = float3(0, 1, 0) }
            let v = simd_normalize(d) * speed * rng.float(0.3, 1)
            let c = float4(color * rng.float(0.6, 1.4), additive ? 0 : 1)
            emit(position: p, velocity: v, life: life * rng.float(0.6, 1.2), size: size, sizeEnd: size * 0.2,
                 color: c, gravity: gravity, drag: 1.2)
        }
    }

    /// Rising smoke puff (alpha blended).
    func smoke(at p: float3, color: float3, size: Float = 0.4, life: Float = 4) {
        let v = float3(rng.float(-0.2, 0.2), rng.float(0.6, 1.2), rng.float(-0.2, 0.2))
        emit(position: p + float3(rng.float(-0.15, 0.15), 0, rng.float(-0.15, 0.15)), velocity: v,
             life: life * rng.float(0.7, 1.2), size: size, sizeEnd: size * 4,
             color: float4(color * 0.5, 0.5), colorEnd: float4(color * 0, 0), gravity: -0.1, drag: 0.3)
    }

    /// Fire embers rising from a point.
    func embers(at p: float3, intensity: Float = 1) {
        let v = float3(rng.float(-0.4, 0.4), rng.float(1.2, 2.6), rng.float(-0.4, 0.4))
        emit(position: p + float3(rng.float(-0.2, 0.2), 0.1, rng.float(-0.2, 0.2)), velocity: v,
             life: rng.float(0.6, 1.4), size: 0.035, sizeEnd: 0.01,
             color: float4(float3(9, 3.5, 0.8) * intensity, 0), gravity: -0.4, drag: 0.6)
    }

    /// Flame tongue sprites.
    func flame(at p: float3, scale: Float = 1) {
        let v = float3(rng.float(-0.15, 0.15), rng.float(0.8, 1.5) * scale, rng.float(-0.15, 0.15))
        emit(position: p + float3(rng.float(-0.12, 0.12) * scale, 0, rng.float(-0.12, 0.12) * scale), velocity: v,
             life: rng.float(0.3, 0.6), size: 0.22 * scale, sizeEnd: 0.05 * scale,
             color: float4(5.5, 2.2, 0.5, 0), colorEnd: float4(1.2, 0.2, 0.05, 0), gravity: 0, drag: 0.5)
    }

    func update(dt: Float) {
        var i = 0
        while i < particles.count {
            particles[i].life -= dt
            if particles[i].life <= 0 {
                particles.swapAt(i, particles.count - 1)
                particles.removeLast()
                continue
            }
            particles[i].velocity.y -= particles[i].gravity * dt
            particles[i].velocity *= max(0, 1 - particles[i].drag * dt)
            particles[i].position += particles[i].velocity * dt
            i += 1
        }
    }

    func clear() { particles.removeAll() }

    func upload(frame: Int) {
        uploaded = particles.count
        guard uploaded > 0 else { return }
        let stride = MemoryLayout<ParticleGPU>.stride
        let buf = ring.buffer(frame: frame, minimumLength: uploaded * stride)
        let ptr = buf.contents().bindMemory(to: ParticleGPU.self, capacity: uploaded)
        for (k, p) in particles.enumerated() {
            let t = 1 - p.life / p.maxLife
            let size = p.size + (p.sizeEnd - p.size) * t
            var c = p.color + (p.colorEnd - p.color) * t
            // Soft fade-in at birth.
            c *= min(1, t * 8 + 0.2)
            ptr[k] = ParticleGPU(posSize: float4(p.position, size), color: c)
        }
        buffer = buf
    }

    func draw(_ enc: MTLRenderCommandEncoder, frameUniforms: MTLBuffer, offset: Int, world: WorldData?) {
        enc.setDepthStencilState(gpu.depthState(write: false, compare: .greater))
        enc.setCullMode(.none)
        if let world {
            for (k, layer) in weather.enumerated() where layer.intensity > 0.01 {
                let count: Float, box: Float
                switch layer.kind {
                case .rain: count = 9000; box = 34
                case .snow: count = 7000; box = 30
                case .fireflies: count = 500; box = 60
                case .pollen: count = 1400; box = 26
                }
                var w = WeatherParams(a: float4(Float(layer.kind.rawValue), count, box, layer.intensity),
                                      b: float4(Float(17 + k * 31), 0, 0, 0))
                enc.setRenderPipelineState(weatherPipeline)
                enc.setVertexBuffer(frameUniforms, offset: offset, index: 0)
                enc.setVertexBytes(&w, length: MemoryLayout<WeatherParams>.stride, index: 1)
                enc.setVertexTexture(world.heightTexture, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                   instanceCount: Int(count * min(layer.intensity, 1)) + 1)
            }
        }
        guard uploaded > 0, let buffer else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setVertexBuffer(buffer, offset: 0, index: 0)
        enc.setVertexBuffer(frameUniforms, offset: offset, index: 1)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: uploaded)
    }
}
