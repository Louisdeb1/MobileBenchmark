import Metal
import MetalKit
import simd

/// Swift twin of FrameUniforms (EngineCommon.h). Field order and types must match.
struct FrameUniforms {
    var viewProj = float4x4.identity
    var view = float4x4.identity
    var proj = float4x4.identity
    var invViewProj = float4x4.identity
    var shadowViewProj0 = float4x4.identity
    var shadowViewProj1 = float4x4.identity
    var cameraPos = float4.zero
    var sunDir = float4.zero
    var moonDir = float4.zero
    var lightDir = float4.zero
    var lightColor = float4.zero
    var ambientTop = float4.zero
    var ambientBottom = float4.zero
    var fogParams = float4.zero
    var viewport = float4.zero
    var wind = float4.zero
    var playerPos = float4.zero
    var shadowParams = float4.zero
    var cameraForward = float4.zero
}

/// Free camera: yaw 0 looks towards -Z, positive pitch looks up.
struct Camera {
    var position = float3(0, 10, 0)
    var yaw: Float = 0
    var pitch: Float = 0
    var fovY: Float = 1.05
    var near: Float = 0.12

    var forward: float3 { float3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) }
    var flatForward: float3 { float3(-sin(yaw), 0, -cos(yaw)) }
    var right: float3 { float3(cos(yaw), 0, -sin(yaw)) }
    var viewMatrix: float4x4 { .lookAt(eye: position, target: position + forward, up: float3(0, 1, 0)) }

    /// Points the camera at a target.
    mutating func look(at target: float3) {
        let d = target - position
        yaw = atan2(-d.x, -d.z)
        pitch = atan2(d.y, max(simd_length(d.xz), 1e-4))
    }
}

/// Weather, time and atmosphere of an open world.
struct WorldEnvironment {
    var timeOfDay: Float = 0.36
    var cloudCover: Float = 0.35
    var rain: Float = 0
    var snowCover: Float = 0
    var windDirection = simd_normalize(float2(0.8, 0.6))
    var windStrength: Float = 1
    var fogDensity: Float = 0.00009
    var fogFalloff: Float = 0.004
    var grassPushRadius: Float = 0.9
    var fireflies: Float = 0
    var pollen: Float = 0.5
}

/// Image settings chosen by the player (Paramètres › Graphismes / Couleurs).
struct GraphicsOptions: Equatable {
    var godRays: Float = 1
    var lensFlare: Float = 0.7
    var bloom: Float = 1.15
    var saturation: Float = 1.12
    var vibrance: Float = 0.35
    var contrast: Float = 1.07
    var sharpen: Float = 0.4
    var chromatic: Float = 0.0012
    var vignette: Float = 0.32
    var grain: Float = 0.01
    var splitTone: Float = 0.55
}

/// Owns every renderer of an open world and encodes a frame in the right order:
/// sky LUT + terrain shadows → shadow cascades → HDR scene → bloom / tonemap.
final class WorldRenderer {
    let gpu: GPU
    let world: WorldData
    let post: PostProcessor
    let sky: SkyRenderer
    let terrain: TerrainRenderer
    let water: WaterRenderer
    let grass: GrassRenderer
    let shadows: ShadowRenderer
    let props: PropSystem
    let objects: ObjectBatch
    let particles: ParticleSystem

    var camera = Camera()
    var env = WorldEnvironment()
    var playerPosition = float3.zero
    var postUniforms = PostUniforms()
    var exposureBias: Float = 1
    var graphics = GraphicsOptions()
    private(set) var skyState = SkyState()
    private(set) var uniforms = FrameUniforms()
    private(set) var frustum = Frustum(viewProj: .identity)
    private(set) var frameIndex = 0
    private(set) var time: Float = 0
    var shadowsEnabled = true

    /// Game-specific opaque drawing inside the HDR pass (after the world, before the sky and water).
    var customOpaque: ((MTLRenderCommandEncoder, MTLBuffer, Int) -> Void)?
    /// Game-specific transparent drawing (after water and particles).
    var customTransparent: ((MTLRenderCommandEncoder, MTLBuffer, Int) -> Void)?
    /// Called once the GPU finished a frame (used for the screenshot "ready" flag).
    var onFrameCompleted: (() -> Void)?

    private let uniformRing: FrameBufferRing
    private let inflight = DispatchSemaphore(value: 3)

    init(gpu: GPU, world: WorldData, terrainStyle: TerrainStyle, waterStyle: WaterStyle,
         propKinds: [PropKind], outputFormat: MTLPixelFormat) {
        self.gpu = gpu
        self.world = world
        post = PostProcessor(gpu: gpu, outputFormat: outputFormat)
        sky = SkyRenderer(gpu: gpu)
        terrain = TerrainRenderer(gpu: gpu, world: world, style: terrainStyle)
        water = WaterRenderer(gpu: gpu, world: world, style: waterStyle)
        grass = GrassRenderer(gpu: gpu, world: world)
        shadows = ShadowRenderer(gpu: gpu, size: gpu.isSimulator ? 1024 : 2048)
        props = PropSystem(gpu: gpu, world: world, kinds: propKinds)
        objects = ObjectBatch(gpu: gpu)
        particles = ParticleSystem(gpu: gpu)
        uniformRing = FrameBufferRing(gpu: gpu, initialLength: MemoryLayout<FrameUniforms>.stride, label: "Frame uniforms")
    }

    /// Updates simulation-side state (sky, streaming, particles). Call once per frame before `render`.
    func update(dt: Float) {
        time += dt
        skyState = sky.update(timeOfDay: env.timeOfDay, cloudCover: env.cloudCover, rain: env.rain,
                              cameraAltitude: camera.position.y, dt: dt)
        props.update(camera: camera.position)
        particles.update(dt: dt)
        var layers: [(kind: WeatherKind, intensity: Float)] = []
        if env.rain > 0.01 { layers.append((env.snowCover > 0.5 ? .snow : .rain, env.rain)) }
        let night = skyState.night
        if env.fireflies > 0 && night > 0.3 && env.rain < 0.3 { layers.append((.fireflies, env.fireflies * night)) }
        if env.pollen > 0 && night < 0.5 && env.rain < 0.1 { layers.append((.pollen, env.pollen * (1 - night))) }
        particles.weather = layers
    }

    private func buildUniforms(width: Int, height: Int) {
        let aspect = Float(width) / Float(max(height, 1))
        let view = camera.viewMatrix
        let proj = float4x4.perspectiveReversedInfinite(fovY: camera.fovY, aspect: aspect, near: camera.near)
        let viewProj = proj * view
        frustum = Frustum(viewProj: viewProj)
        let s = skyState
        let lightOn = shadowsEnabled && s.shadowsEnabled
        shadows.update(camera: camera.position, forward: camera.forward, lightDir: s.lightDir)
        var u = FrameUniforms()
        u.viewProj = viewProj
        u.view = view
        u.proj = proj
        u.invViewProj = viewProj.inverse
        u.shadowViewProj0 = shadows.viewProj[0]
        u.shadowViewProj1 = shadows.viewProj[1]
        u.cameraPos = float4(camera.position, time)
        u.sunDir = float4(s.sunDir, s.night)
        u.moonDir = float4(s.moonDir, s.night)
        u.lightDir = float4(s.lightDir, lightOn ? 1 : 0)
        u.lightColor = float4(s.lightColor, s.exposure)
        u.ambientTop = float4(s.ambientTop, env.cloudCover)
        u.ambientBottom = float4(s.ambientBottom, env.rain)
        u.fogParams = float4(env.fogDensity, env.fogFalloff, 0, world.size)
        u.viewport = float4(Float(width), Float(height), 1 / Float(max(width, 1)), 1 / Float(max(height, 1)))
        u.wind = float4(env.windDirection.x, env.windDirection.y, env.windStrength, env.timeOfDay)
        u.playerPos = float4(playerPosition, env.grassPushRadius)
        u.shadowParams = float4(shadows.radii[0], shadows.radii[1], 0, env.snowCover)
        u.cameraForward = float4(camera.forward, 0)
        uniforms = u
    }

    func render(in view: MTKView) {
        let size = view.drawableSize
        let width = Int(size.width), height = Int(size.height)
        guard width > 0, height > 0 else { return }
        inflight.wait()
        frameIndex += 1
        let frame = frameIndex
        post.resize(width: width, height: height)
        buildUniforms(width: width, height: height)

        let ubuf = uniformRing.buffer(frame: frame, minimumLength: MemoryLayout<FrameUniforms>.stride)
        ubuf.contents().storeBytes(of: uniforms, as: FrameUniforms.self)
        let uo = 0

        terrain.prepare(frustum: frustum, camera: camera.position, frame: frame)
        props.prepare(frustum: frustum, camera: camera.position, frame: frame, cascades: shadows.cascades)
        objects.upload(frame: frame)
        particles.upload(frame: frame)

        guard let cb = gpu.queue.makeCommandBuffer() else { inflight.signal(); return }
        cb.label = "World frame"
        sky.computeLUT(commandBuffer: cb)
        world.updateHorizonShadow(commandBuffer: cb, sunDir: skyState.sunDir.y > -0.05 ? skyState.sunDir : skyState.moonDir)

        if uniforms.lightDir.w > 0.5 {
            for c in 0..<2 {
                guard let enc = cb.makeRenderCommandEncoder(descriptor: shadows.pass(c)) else { continue }
                enc.label = "Shadow cascade \(c)"
                enc.setDepthStencilState(gpu.depthState(write: true, compare: .lessEqual))
                enc.setCullMode(.none)
                enc.setDepthBias(0.0002, slopeScale: 1.6, clamp: 0.01)
                props.drawShadows(enc, cascade: c, frameUniforms: ubuf, offset: uo, lightVP: shadows.viewProj[c])
                objects.drawShadows(enc, frameUniforms: ubuf, offset: uo, lightVP: shadows.viewProj[c])
                enc.endEncoding()
            }
        }

        let sm0 = shadows.maps[0], sm1 = shadows.maps[1]
        if let enc = cb.makeRenderCommandEncoder(descriptor: post.makeScenePass()) {
            enc.label = "HDR scene"
            terrain.draw(enc, frameUniforms: ubuf, offset: uo, skyLUT: sky.lut, shadow0: sm0, shadow1: sm1)
            props.draw(enc, frameUniforms: ubuf, offset: uo, skyLUT: sky.lut, shadow0: sm0, shadow1: sm1)
            grass.draw(enc, frameUniforms: ubuf, offset: uo, camera: camera.position, style: terrain.style,
                       skyLUT: sky.lut, shadow0: sm0, shadow1: sm1)
            objects.draw(enc, frameUniforms: ubuf, offset: uo, skyLUT: sky.lut, shadow0: sm0, shadow1: sm1,
                         horizon: world.horizonShadow)
            customOpaque?(enc, ubuf, uo)
            sky.draw(enc, frameUniforms: ubuf, offset: uo)
            water.draw(enc, frameUniforms: ubuf, offset: uo, skyLUT: sky.lut, shadow0: sm0, shadow1: sm1)
            objects.drawGlow(enc, frameUniforms: ubuf, offset: uo)
            particles.draw(enc, frameUniforms: ubuf, offset: uo, world: world)
            customTransparent?(enc, ubuf, uo)
            enc.endEncoding()
        }

        if let drawable = view.currentDrawable {
            var pu = postUniforms
            pu.exposure = skyState.exposure * exposureBias
            pu.misc.x = time
            let underwater = camera.position.y < -0.05
            pu.misc.w = underwater ? 1 : 0
            applyGraphics(&pu, width: width, height: height, underwater: underwater)
            post.finish(commandBuffer: cb, output: drawable.texture, uniforms: pu)
            cb.present(drawable)
        }
        let sem = inflight
        let done = onFrameCompleted
        cb.addCompletedHandler { _ in
            sem.signal()
            done?()
        }
        cb.commit()
    }

    /// Grading, light shafts and lens flare from the player's graphics options.
    private func applyGraphics(_ pu: inout PostUniforms, width: Int, height: Int, underwater: Bool) {
        let g = graphics
        pu.params.y *= g.bloom
        pu.params.z = g.vignette
        pu.params.w = g.saturation
        pu.misc.y = g.grain
        pu.misc.z = g.contrast
        pu.grade = float4(g.vibrance, g.sharpen, g.chromatic, g.splitTone)
        pu.rays.w = Float(width) / Float(max(height, 1))
        pu.rays.z = 0
        pu.rayColor.w = 0
        guard !underwater, g.godRays > 0 || g.lensFlare > 0 else { return }
        let s = skyState
        let useSun = s.sunDir.y > -0.03
        let L = useSun ? s.sunDir : s.moonDir
        guard L.y > -0.05 else { return }
        let clip = uniforms.viewProj * float4(camera.position + L * 5000, 1)
        guard clip.w > 0.001 else { return }
        let ndc = float2(clip.x, clip.y) / clip.w
        pu.rays.x = ndc.x * 0.5 + 0.5
        pu.rays.y = 0.5 - ndc.y * 0.5
        let edge = max(abs(ndc.x), abs(ndc.y))
        let facing = saturate(simd_dot(camera.forward, L))
        let weather = (1 - env.cloudCover * 0.65) * (1 - env.rain)
        let horizon = smoothstepf(-0.05, 0.06, L.y)
        pu.rays.z = g.godRays * facing * weather * horizon * (useSun ? 0.45 : 0.15) * saturate((1.9 - edge) / 0.9)
        let lc = s.lightColor
        let m = max(lc.x, max(lc.y, lc.z), 1e-3)
        pu.rayColor = float4(lc / m * float3(1, 0.93, 0.82),
                             g.lensFlare * weather * horizon * (useSun ? 1 : 0.2) * saturate((1.08 - edge) / 0.15))
    }

    /// Projects a world position to view coordinates (points), or nil when behind the camera.
    func project(_ p: float3, viewSize: CGSize) -> CGPoint? {
        let c = uniforms.viewProj * float4(p, 1)
        guard c.w > 0.01 else { return nil }
        let ndc = float2(c.x, c.y) / c.w
        guard abs(ndc.x) < 1.2, abs(ndc.y) < 1.2 else { return nil }
        return CGPoint(x: CGFloat(ndc.x * 0.5 + 0.5) * viewSize.width, y: CGFloat(0.5 - ndc.y * 0.5) * viewSize.height)
    }
}
