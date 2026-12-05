import Metal
import MetalKit
import simd

/// Free-flying camera; rendering is camera-relative (the camera is the origin of the GPU scene).
struct SpaceCamera {
    var position = double3.zero
    var orientation = simd_quatf.identityRotation
    var fovY: Float = 1.05
    var near: Float = 0.5

    var forward: float3 { orientation.forward }
    var up: float3 { orientation.up }
    var right: float3 { orientation.right }

    /// Position of a world point relative to the camera.
    func relative(_ p: double3) -> float3 { f3(p - position) }
}

/// Baked cube maps of one body: albedo + height, and clouds + glow.
final class PlanetTextures {
    let surface: MTLTexture
    let aux: MTLTexture
    let size: Int

    init(surface: MTLTexture, aux: MTLTexture, size: Int) {
        self.surface = surface
        self.aux = aux
        self.size = size
    }
}

/// One body to draw this frame.
struct PlanetDraw {
    enum Kind { case planet, star, belt }
    var kind: Kind
    var params: PlanetParams
    var textures: PlanetTextures?
    var atmosphere: PlanetParams?
    var ring: PlanetParams?
}

/// Per-frame instanced meshes: lit (ships, stations, rocks) and additive glows.
final class SpaceBatch {
    private let gpu: GPU
    private(set) var meshes: [GPUMesh] = []
    private var lit: [[ObjectInstance]] = []
    private var glow: [[ObjectInstance]] = []
    private var ranges: [(mesh: Int, glow: Bool, offset: Int, count: Int)] = []
    private let ring: FrameBufferRing
    private var buffer: MTLBuffer?

    init(gpu: GPU) {
        self.gpu = gpu
        ring = FrameBufferRing(gpu: gpu, initialLength: 512 * 1024, label: "Astral instances")
    }

    func register(_ mesh: GPUMesh) -> Int {
        meshes.append(mesh)
        lit.append([])
        glow.append([])
        return meshes.count - 1
    }

    func clear() {
        for i in lit.indices {
            lit[i].removeAll(keepingCapacity: true)
            glow[i].removeAll(keepingCapacity: true)
        }
    }

    /// Lit instance. mode: 0 plain, 1 hull panels (panel = panels per mesh unit), 2 rock.
    func add(_ mesh: Int, _ model: float4x4, tint: float4 = float4(1, 1, 1, 0), mode: Float = 0, panel: Float = 0) {
        guard mesh >= 0 && mesh < lit.count else { return }
        lit[mesh].append(ObjectInstance(model: model, tint: tint, extra: float4(mode, panel, 1, 0)))
    }

    /// Additive glow. mode 3 draws the jump-gate spiral.
    func addGlow(_ mesh: Int, _ model: float4x4, color: float4, alpha: Float = 1, mode: Float = 0) {
        guard mesh >= 0 && mesh < glow.count else { return }
        glow[mesh].append(ObjectInstance(model: model, tint: color, extra: float4(mode, 0, max(alpha, 0.001), 0)))
    }

    func upload(frame: Int) {
        let stride = MemoryLayout<ObjectInstance>.stride
        var total = 0
        for i in lit.indices { total += lit[i].count + glow[i].count }
        let buf = ring.buffer(frame: frame, minimumLength: max(total, 1) * stride)
        var cursor = 0
        ranges.removeAll(keepingCapacity: true)
        for (isGlow, lists) in [(false, lit), (true, glow)] {
            for (m, list) in lists.enumerated() where !list.isEmpty {
                list.withUnsafeBytes { src in
                    (buf.contents() + cursor * stride).copyMemory(from: src.baseAddress!, byteCount: src.count)
                }
                ranges.append((m, isGlow, cursor * stride, list.count))
                cursor += list.count
            }
        }
        buffer = buf
    }

    func draw(_ enc: MTLRenderCommandEncoder, glow wantGlow: Bool) {
        guard let buffer else { return }
        for r in ranges where r.glow == wantGlow {
            let mesh = meshes[r.mesh]
            enc.setVertexBuffer(mesh.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBuffer(buffer, offset: r.offset, index: 1)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: .uint32,
                                      indexBuffer: mesh.indexBuffer, indexBufferOffset: 0, instanceCount: r.count)
        }
    }
}

/// Graphics options from the settings.
struct SpaceGraphics {
    var bloom: Float = 1
    var lightShafts: Float = 1
    var lensFlare: Float = 1
    var grain: Float = 0.012
    var dust = true
}

final class SpaceRenderer {
    let gpu: GPU
    let post: PostProcessor
    let batch: SpaceBatch
    var camera = SpaceCamera()
    var cameraVelocity = float3.zero
    var graphics = SpaceGraphics()
    var sprites: [SpriteInstance] = []
    var planets: [PlanetDraw] = []
    var nebula: MTLTexture?
    var time: Float = 0
    var fade: Float = 0
    var flash = float3.zero
    var exposure: Float = 1
    /// Extra chromatic aberration and vignette (jumps, boost).
    var aberration: Float = 0
    var vignetteBoost: Float = 0

    // Lighting of the current system.
    var starPosition = double3.zero
    var starRadius: Float = 0
    var starLight = float3(3, 3, 3)
    var ambient = float3(0.02, 0.022, 0.03)
    var holeRadius: Float = 0
    var holeDisk = float4(0, 1, 0, 12)
    var shadowSpheres: [float4] = []

    private(set) var uniforms = SpaceUniforms()
    private(set) var viewProj = float4x4.identity
    private let sphere: GPUMesh
    private let ringMesh: GPUMesh
    private let skyPipeline: MTLRenderPipelineState
    private let planetPipeline: MTLRenderPipelineState
    private let starPipeline: MTLRenderPipelineState
    private let atmoPipeline: MTLRenderPipelineState
    private let ringPipeline: MTLRenderPipelineState
    private let litPipeline: MTLRenderPipelineState
    private let glowPipeline: MTLRenderPipelineState
    private let spritePipeline: MTLRenderPipelineState
    private let dustPipeline: MTLRenderPipelineState
    private let uniformRing: FrameBufferRing
    private let spriteRing: FrameBufferRing
    private let inflight = DispatchSemaphore(value: 3)
    private var frameIndex = 0

    init(gpu: GPU, outputFormat: MTLPixelFormat) {
        self.gpu = gpu
        post = PostProcessor(gpu: gpu, outputFormat: outputFormat)
        post.bloomThreshold = 1.0
        batch = SpaceBatch(gpu: gpu)
        let color = [PostProcessor.colorFormat]
        let depth = PostProcessor.depthFormat
        let samples = PostProcessor.sampleCount
        skyPipeline = gpu.renderPipeline("Sky", vertex: "astralSkyVertex", fragment: "astralSkyFragment",
                                         colors: color, depth: depth, samples: samples)
        planetPipeline = gpu.renderPipeline("Planet", vertex: "astralPlanetVertex", fragment: "astralPlanetFragment",
                                            colors: color, depth: depth, samples: samples)
        starPipeline = gpu.renderPipeline("Star", vertex: "astralPlanetVertex", fragment: "astralStarFragment",
                                          colors: color, depth: depth, samples: samples)
        atmoPipeline = gpu.renderPipeline("Atmosphere", vertex: "astralPlanetVertex", fragment: "astralAtmosphereFragment",
                                          colors: color, depth: depth, samples: samples, blend: .additive)
        ringPipeline = gpu.renderPipeline("Ring", vertex: "astralPlanetVertex", fragment: "astralRingFragment",
                                          colors: color, depth: depth, samples: samples, blend: .premultiplied)
        litPipeline = gpu.renderPipeline("Objects", vertex: "astralObjectVertex", fragment: "astralLitFragment",
                                         colors: color, depth: depth, samples: samples)
        glowPipeline = gpu.renderPipeline("Glow", vertex: "astralObjectVertex", fragment: "astralGlowFragment",
                                          colors: color, depth: depth, samples: samples, blend: .additive)
        spritePipeline = gpu.renderPipeline("Sprites", vertex: "astralSpriteVertex", fragment: "astralSpriteFragment",
                                            colors: color, depth: depth, samples: samples, blend: .additive)
        dustPipeline = gpu.renderPipeline("Dust", vertex: "astralDustVertex", fragment: "astralSpriteFragment",
                                          colors: color, depth: depth, samples: samples, blend: .additive)
        var sb = MeshBuilder()
        sb.addSphere(center: .zero, radius: 1, rings: 112, segments: 224, color: float4(1, 1, 1, 0))
        sphere = GPUMesh(gpu: gpu, builder: sb, label: "Sphere")
        var rb = MeshBuilder()
        let segments = 256
        for i in 0..<segments {
            let a0 = Float(i) / Float(segments) * 2 * .pi
            let a1 = Float(i + 1) / Float(segments) * 2 * .pi
            let d0 = float3(cos(a0), 0, sin(a0)), d1 = float3(cos(a1), 0, sin(a1))
            rb.addQuad(d0 * 0.3, d1 * 0.3, d1, d0, normal: float3(0, 1, 0), color: float4(1, 1, 1, 0))
        }
        ringMesh = GPUMesh(gpu: gpu, builder: rb, label: "Ring")
        uniformRing = FrameBufferRing(gpu: gpu, initialLength: MemoryLayout<SpaceUniforms>.stride, label: "Astral uniforms")
        spriteRing = FrameBufferRing(gpu: gpu, initialLength: 256 * 1024, label: "Sprites")
    }

    // MARK: Baking

    private func makeCube(_ format: MTLPixelFormat, size: Int, label: String) -> MTLTexture {
        let d = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: format, size: size, mipmapped: true)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .private
        let t = gpu.device.makeTexture(descriptor: d)!
        t.label = label
        return t
    }

    private func dispatchCube(_ enc: MTLComputeCommandEncoder, size: Int) {
        enc.dispatchThreadgroups(MTLSize(width: (size + 7) / 8, height: (size + 7) / 8, depth: 6),
                                 threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    }

    /// Bakes the nebula and galaxy sky of a system (blocks until done; call off the main thread).
    func bakeSky(_ def: SystemDef, seed: Int, size: Int = 512) -> MTLTexture {
        let tex = makeCube(.rgba16Float, size: size, label: "Nebula")
        var p = BakeParams()
        p.c0 = rgb(def.nebulaA)
        p.c1 = rgb(def.nebulaB)
        p.c2 = rgb(def.galaxy) * 0.35
        p.c3 = float4(simd_normalize(def.galaxyNormal), 0)
        p.p = float4(0, Float(seed * 131 + 7), def.nebulaStrength, def.galaxyStrength)
        p.q = float4(Float(size), 0, 0, 0)
        if let cb = gpu.queue.makeCommandBuffer() {
            if let enc = cb.makeComputeCommandEncoder() {
                enc.setComputePipelineState(gpu.compute("astralBakeSky"))
                enc.setTexture(tex, index: 0)
                enc.setBytes(&p, length: MemoryLayout<BakeParams>.stride, index: 0)
                dispatchCube(enc, size: size)
                enc.endEncoding()
            }
            if let blit = cb.makeBlitCommandEncoder() {
                blit.generateMipmaps(for: tex)
                blit.endEncoding()
            }
            cb.commit()
            cb.waitUntilCompleted()
        }
        return tex
    }

    /// Bakes the surface, clouds and glow of a body (blocks until done; call off the main thread).
    func bakePlanet(_ b: BodyDef) -> PlanetTextures {
        let size = b.radius < 25_000 ? 256 : 512
        let surface = makeCube(.rgba8Unorm, size: size, label: b.name + " surface")
        let aux = makeCube(.rg8Unorm, size: size, label: b.name + " clouds")
        var p = BakeParams()
        var pal = b.palette
        while pal.count < 4 { pal.append(pal.last ?? 0x808080) }
        p.c0 = rgb(pal[0])
        p.c1 = rgb(pal[1])
        p.c2 = rgb(pal[2])
        p.c3 = rgb(pal[3])
        let glowDensity: Float = b.cities > 0 ? b.cities : 0
        p.p = float4(Float(b.kind.rawValue), Float((b.seed &* 97) % 10_000), b.seaLevel, b.clouds)
        p.q = float4(Float(size), b.polarIce, glowDensity, b.craters)
        if let cb = gpu.queue.makeCommandBuffer() {
            if let enc = cb.makeComputeCommandEncoder() {
                enc.setComputePipelineState(gpu.compute("astralBakePlanet"))
                enc.setTexture(surface, index: 0)
                enc.setTexture(aux, index: 1)
                enc.setBytes(&p, length: MemoryLayout<BakeParams>.stride, index: 0)
                dispatchCube(enc, size: size)
                enc.endEncoding()
            }
            if let blit = cb.makeBlitCommandEncoder() {
                blit.generateMipmaps(for: surface)
                blit.generateMipmaps(for: aux)
                blit.endEncoding()
            }
            cb.commit()
            cb.waitUntilCompleted()
        }
        return PlanetTextures(surface: surface, aux: aux, size: size)
    }

    // MARK: Per-frame body parameters

    /// Draw data of a planet or moon at a camera-relative centre.
    func planetDraw(_ b: BodyDef, center: float3, textures: PlanetTextures?, time: Float) -> PlanetDraw {
        let radius = Float(b.radius)
        let tilt = simd_quatf(angle: b.tilt, axis: simd_normalize(float3(1, 0, 0.3)))
        let rot = tilt * simd_quatf(angle: b.spin * time, axis: float3(0, 1, 0))
        var p = PlanetParams()
        p.model = modelMatrix(center, rot, radius)
        p.rotation = float4x4(rot)
        p.center = float4(center, radius)
        if let a = b.atmosphere { p.atmo = float4(hex3(a), b.atmoThickness) }
        if let g = b.glow { p.glow = float4(hex3(g), b.glowStrength) }
        p.params = float4(b.seaLevel, b.spin * time * 0.6 + time * 0.0007, Float(b.kind.rawValue), b.seaLevel > 0 ? 1 : 0)
        let relief: Float = b.kind == .gas ? 0 : b.relief
        p.detail = float4(relief, b.kind == .gas ? 0 : 160, b.clouds > 0 ? 1 : 0, Float(textures?.size ?? 512))
        p.cloudColor = float4(hex3(b.cloudColor), 0)
        var draw = PlanetDraw(kind: .planet, params: p, textures: textures, atmosphere: nil, ring: nil)
        if b.atmosphere != nil {
            var a = p
            a.model = modelMatrix(center, rot, radius * (1 + b.atmoThickness) * 1.03)
            draw.atmosphere = a
        }
        if let r = b.ring {
            var q = p
            q.model = modelMatrix(center, tilt, radius * r.outer)
            q.ring = float4(r.inner, r.outer, r.opacity, Float(b.seed))
            q.ringColor = float4(hex3(r.color), 0)
            draw.ring = q
        }
        return draw
    }

    func starDraw(center: float3, radius: Float, color: float3) -> PlanetDraw {
        var p = PlanetParams()
        p.model = modelMatrix(center, .identityRotation, radius)
        p.center = float4(center, radius)
        let m = max(color.x, max(color.y, color.z))
        p.glow = float4(color / max(m, 1e-3), 16)
        return PlanetDraw(kind: .star, params: p, textures: nil, atmosphere: nil, ring: nil)
    }

    /// A flat dust annulus around the star for an asteroid belt.
    func beltDraw(_ belt: BeltDef, center: float3) -> PlanetDraw {
        var p = PlanetParams()
        let r = Float(belt.radius)
        let w = Float(belt.width)
        p.model = modelMatrix(center, .identityRotation, r + w)
        p.center = float4(center, r)
        p.ring = float4((r - w) / r, (r + w) / r, 0.32 * belt.density, 7)
        p.ringColor = float4(hex3(belt.color) * 0.7, 1)
        return PlanetDraw(kind: .belt, params: p, textures: nil, atmosphere: nil, ring: p)
    }

    // MARK: Projection

    /// Screen position (points) of a camera-relative point, or nil if behind or far off screen.
    func project(_ rel: float3, size: CGSize) -> CGPoint? {
        let c = viewProj * float4(rel, 1)
        guard c.w > 0.01 else { return nil }
        let ndc = float2(c.x, c.y) / c.w
        guard abs(ndc.x) < 1.15, abs(ndc.y) < 1.15 else { return nil }
        return CGPoint(x: CGFloat(ndc.x * 0.5 + 0.5) * size.width, y: CGFloat(0.5 - ndc.y * 0.5) * size.height)
    }

    /// Direction of a point on the screen plane (x right, y down), for off-screen arrows.
    func screenDirection(_ rel: float3) -> float2 {
        let local = camera.orientation.inverse.act(rel)
        let v = float2(local.x, -local.y)
        let l = simd_length(v)
        return l > 1e-5 ? v / l : float2(0, -1)
    }

    // MARK: Frame

    private func buildUniforms(width: Int, height: Int) {
        let aspect = Float(width) / Float(max(height, 1))
        let view = float4x4(camera.orientation.inverse)
        let proj = float4x4.perspectiveReversedInfinite(fovY: camera.fovY, aspect: aspect, near: camera.near)
        viewProj = proj * view
        var u = SpaceUniforms()
        u.viewProj = viewProj
        u.invViewProj = viewProj.inverse
        let star = camera.relative(starPosition)
        u.starPos = float4(star, starRadius)
        u.starColor = float4(starLight, time)
        u.ambient = float4(ambient, camera.fovY / Float(max(height, 1)))
        if shadowSpheres.count > 0 { u.shadow0 = shadowSpheres[0] }
        if shadowSpheres.count > 1 { u.shadow1 = shadowSpheres[1] }
        if holeRadius > 0 {
            u.hole = float4(star, holeRadius)
            u.holeDisk = holeDisk
        }
        u.cameraFwd = float4(camera.forward, 0)
        let cell = 260.0
        let p = camera.position
        let m = double3(p.x - floor(p.x / cell) * cell, p.y - floor(p.y / cell) * cell, p.z - floor(p.z / cell) * cell)
        u.dust = float4(f3(m), 0.06)
        let speed = simd_length(cameraVelocity)
        u.dustVel = float4(cameraVelocity, graphics.dust ? min(1, 0.25 + speed / 400) : 0)
        uniforms = u
    }

    func render(in view: MTKView) {
        let size = view.drawableSize
        let width = Int(size.width), height = Int(size.height)
        guard width > 0, height > 0, let nebula else { return }
        inflight.wait()
        frameIndex += 1
        let frame = frameIndex
        post.resize(width: width, height: height)
        buildUniforms(width: width, height: height)

        let ubuf = uniformRing.buffer(frame: frame, minimumLength: MemoryLayout<SpaceUniforms>.stride)
        ubuf.contents().storeBytes(of: uniforms, as: SpaceUniforms.self)
        batch.upload(frame: frame)
        let spriteStride = MemoryLayout<SpriteInstance>.stride
        let sbuf = spriteRing.buffer(frame: frame, minimumLength: max(sprites.count, 1) * spriteStride)
        if !sprites.isEmpty {
            sprites.withUnsafeBytes { src in sbuf.contents().copyMemory(from: src.baseAddress!, byteCount: src.count) }
        }
        let paramStride = MemoryLayout<PlanetParams>.stride

        guard let cb = gpu.queue.makeCommandBuffer() else { inflight.signal(); return }
        cb.label = "Astral frame"
        if let enc = cb.makeRenderCommandEncoder(descriptor: post.makeScenePass()) {
            enc.label = "HDR scene"
            enc.setCullMode(.none)
            enc.setVertexBuffer(ubuf, offset: 0, index: 2)
            enc.setFragmentBuffer(ubuf, offset: 0, index: 0)

            // Sky (no depth).
            enc.setRenderPipelineState(skyPipeline)
            enc.setDepthStencilState(gpu.depthState(write: false, compare: .always))
            enc.setFragmentTexture(nebula, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

            // Opaque planets and objects.
            enc.setDepthStencilState(gpu.depthState(write: true, compare: .greater))
            enc.setRenderPipelineState(planetPipeline)
            for p in planets where p.kind == .planet {
                guard let tex = p.textures else { continue }
                var params = p.params
                enc.setVertexBytes(&params, length: paramStride, index: 3)
                enc.setFragmentBytes(&params, length: paramStride, index: 1)
                enc.setFragmentTexture(tex.surface, index: 0)
                enc.setFragmentTexture(tex.aux, index: 1)
                sphere.draw(enc)
            }
            enc.setRenderPipelineState(litPipeline)
            batch.draw(enc, glow: false)

            // Star surface (keeps depth clear so light shafts see it as sky).
            enc.setDepthStencilState(gpu.depthState(write: false, compare: .greater))
            enc.setRenderPipelineState(starPipeline)
            for p in planets where p.kind == .star {
                var params = p.params
                enc.setVertexBytes(&params, length: paramStride, index: 3)
                enc.setFragmentBytes(&params, length: paramStride, index: 1)
                sphere.draw(enc)
            }

            // Rings and belts.
            enc.setRenderPipelineState(ringPipeline)
            for p in planets {
                guard var params = p.ring else { continue }
                enc.setVertexBytes(&params, length: paramStride, index: 3)
                enc.setFragmentBytes(&params, length: paramStride, index: 1)
                ringMesh.draw(enc)
            }

            // Atmospheres.
            enc.setRenderPipelineState(atmoPipeline)
            for p in planets {
                guard var params = p.atmosphere else { continue }
                enc.setVertexBytes(&params, length: paramStride, index: 3)
                enc.setFragmentBytes(&params, length: paramStride, index: 1)
                sphere.draw(enc)
            }

            // Glows, sprites, dust.
            enc.setRenderPipelineState(glowPipeline)
            batch.draw(enc, glow: true)
            if !sprites.isEmpty {
                enc.setRenderPipelineState(spritePipeline)
                enc.setVertexBuffer(sbuf, offset: 0, index: 1)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: sprites.count)
            }
            if graphics.dust {
                enc.setRenderPipelineState(dustPipeline)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 900)
            }
            enc.endEncoding()
        }

        if let drawable = view.currentDrawable {
            var pu = PostUniforms()
            pu.exposure = exposure
            pu.params.y = 0.085 * graphics.bloom
            pu.params.z = 0.42 + vignetteBoost
            pu.params.w = 1.06
            pu.misc = float4(time, graphics.grain, 1.05, 0)
            pu.grade = float4(0.25, 0.3, 0.0015 + aberration, 0.35)
            pu.rays.w = Float(width) / Float(max(height, 1))
            pu.fade = fade
            pu.flash = float4(flash, 0)
            applyLightShafts(&pu)
            post.finish(commandBuffer: cb, output: drawable.texture, uniforms: pu)
            cb.present(drawable)
        }
        let sem = inflight
        cb.addCompletedHandler { _ in sem.signal() }
        cb.commit()
    }

    private func applyLightShafts(_ pu: inout PostUniforms) {
        pu.rays.z = 0
        pu.rayColor.w = 0
        guard starRadius > 0 else { return }
        let rel = camera.relative(starPosition)
        let dist = simd_length(rel)
        guard dist > 1 else { return }
        let dir = rel / dist
        let c = viewProj * float4(dir * 1000, 1)
        guard c.w > 0.001 else { return }
        let ndc = float2(c.x, c.y) / c.w
        pu.rays.x = ndc.x * 0.5 + 0.5
        pu.rays.y = 0.5 - ndc.y * 0.5
        let edge = max(abs(ndc.x), abs(ndc.y))
        let facing = saturate(simd_dot(camera.forward, dir))
        pu.rays.z = 0.3 * graphics.lightShafts * facing * saturate((1.9 - edge) / 0.9)
        let m = max(starLight.x, max(starLight.y, starLight.z))
        pu.rayColor = float4(starLight / max(m, 1e-3), 0.8 * graphics.lensFlare * saturate((1.08 - edge) / 0.15))
    }
}
