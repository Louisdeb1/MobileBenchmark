import CoreMotion
import MetalKit
import QuartzCore
import UIKit

// MARK: - GPU layouts (must match Shaders.metal)

struct SimUniforms {
    var resolution: SIMD2<Float>
    var dt: Float
    var time: Float
    var gravity: SIMD2<Float>
    var damping: Float
    var strength: Float
    var touchCount: UInt32
    var mode: UInt32
    var particleCount: UInt32
    var edgeMode: UInt32
}

struct RenderUniforms {
    var resolution: SIMD2<Float>
    var pointSize: Float
    var intensity: Float
    var color0: SIMD4<Float>
    var color1: SIMD4<Float>
    var color2: SIMD4<Float>
    var paletteMode: UInt32
    var speedScale: Float
    var padding: SIMD2<Float> = .zero
}

struct InitUniforms {
    var resolution: SIMD2<Float>
    var count: UInt32
    var seed: UInt32
    var shape: UInt32
    var padding: UInt32 = 0
}

struct GPUTouch {
    var position: SIMD4<Float>
    var velocity: SIMD4<Float>
}

// MARK: - Renderer

final class ParticleRenderer: NSObject, MTKViewDelegate {
    private enum Blend { case none, additive }

    private static let particleStride = 16
    private static let maxTouches = 16

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let settings: SimulationSettings

    private let initPipeline: MTLComputePipelineState
    private let updatePipeline: MTLComputePipelineState
    private let decayPipeline: MTLRenderPipelineState
    private let pointsPipeline: MTLRenderPipelineState
    private let presentPipeline: MTLRenderPipelineState

    private var particleBuffer: MTLBuffer?
    private var allocatedCount = 0
    private var accumTextures: [MTLTexture] = []
    private var currentAccum = 0
    private var accumNeedsClear = true

    private var needsInit = true
    private var lastResetToken: Int
    private var lastShape: StartShape
    private var seed: UInt32 = 1

    private var lastTimestamp: CFTimeInterval = 0
    private var simTime: Float = 0
    private var fpsFrames = 0
    private var fpsStart: CFTimeInterval = 0

    private let motion = CMMotionManager()

    init?(view: MTKView, settings: SimulationSettings) {
        guard let device = view.device,
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let initFunction = library.makeFunction(name: "initParticles"),
              let updateFunction = library.makeFunction(name: "updateParticles")
        else { return nil }

        do {
            initPipeline = try device.makeComputePipelineState(function: initFunction)
            updatePipeline = try device.makeComputePipelineState(function: updateFunction)
            decayPipeline = try ParticleRenderer.makeRenderPipeline(device: device, library: library,
                                                        vertex: "fullscreenVertex", fragment: "decayFragment",
                                                        format: .rgba16Float, blend: .none)
            pointsPipeline = try ParticleRenderer.makeRenderPipeline(device: device, library: library,
                                                         vertex: "particleVertex", fragment: "particleFragment",
                                                         format: .rgba16Float, blend: .additive)
            presentPipeline = try ParticleRenderer.makeRenderPipeline(device: device, library: library,
                                                          vertex: "fullscreenVertex", fragment: "presentFragment",
                                                          format: view.colorPixelFormat, blend: .none)
        } catch {
            print("Pipeline error: \(error)")
            return nil
        }

        self.device = device
        self.queue = queue
        self.settings = settings
        self.lastResetToken = settings.resetToken
        self.lastShape = settings.shape
        super.init()
    }

    private static func makeRenderPipeline(device: MTLDevice, library: MTLLibrary,
                                           vertex: String, fragment: String,
                                           format: MTLPixelFormat, blend: Blend) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: vertex)
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = format
        if blend == .additive {
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .one
        }
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        accumTextures = []
    }

    func draw(in view: MTKView) {
        let size = view.drawableSize
        guard size.width >= 1, size.height >= 1 else { return }

        let now = CACurrentMediaTime()
        var dt = lastTimestamp == 0 ? 1.0 / 120.0 : now - lastTimestamp
        lastTimestamp = now
        dt = min(max(dt, 1.0 / 240.0), 1.0 / 30.0)
        updateFPS(now)

        let resolution = SIMD2<Float>(Float(size.width), Float(size.height))
        let count = settings.particleCount

        if particleBuffer == nil || allocatedCount != count {
            particleBuffer = device.makeBuffer(length: count * Self.particleStride, options: .storageModePrivate)
            allocatedCount = count
            needsInit = true
        }
        if settings.resetToken != lastResetToken || settings.shape != lastShape {
            lastResetToken = settings.resetToken
            lastShape = settings.shape
            needsInit = true
        }
        ensureAccumTextures(width: Int(size.width), height: Int(size.height))

        guard let particles = particleBuffer,
              accumTextures.count == 2,
              let commandBuffer = queue.makeCommandBuffer()
        else { return }

        if needsInit {
            needsInit = false
            seed &+= 7919
            var uniforms = InitUniforms(resolution: resolution, count: UInt32(count), seed: seed,
                                        shape: UInt32(settings.shape.rawValue))
            if let encoder = commandBuffer.makeComputeCommandEncoder() {
                encoder.setComputePipelineState(initPipeline)
                encoder.setBuffer(particles, offset: 0, index: 0)
                encoder.setBytes(&uniforms, length: MemoryLayout<InitUniforms>.stride, index: 1)
                dispatch(encoder, pipeline: initPipeline, count: count)
                encoder.endEncoding()
            }
            accumNeedsClear = true
        }

        if !settings.paused {
            simTime += Float(dt)
            encodeSimulation(commandBuffer: commandBuffer, view: view, particles: particles,
                             resolution: resolution, count: count, dt: Float(dt))
        }

        // 1) Fade previous frame into the new one, 2) add particles.
        let previous = accumTextures[currentAccum]
        currentAccum = 1 - currentAccum
        let target = accumTextures[currentAccum]

        let fade = settings.fadeAmount
        let trails = settings.trails
        var keep: Float = (trails && !accumNeedsClear) ? 1 - fade : 0
        accumNeedsClear = false

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            encoder.setRenderPipelineState(decayPipeline)
            encoder.setFragmentTexture(previous, index: 0)
            encoder.setFragmentBytes(&keep, length: MemoryLayout<Float>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

            var uniforms = renderUniforms(resolution: resolution, count: count, fade: fade, trails: trails)
            encoder.setRenderPipelineState(pointsPipeline)
            encoder.setVertexBuffer(particles, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<RenderUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
            encoder.endEncoding()
        }

        // 3) Tone-map to the screen.
        if let drawable = view.currentDrawable, let screenPass = view.currentRenderPassDescriptor {
            screenPass.colorAttachments[0].loadAction = .dontCare
            if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: screenPass) {
                var exposure: Float = 1.0
                encoder.setRenderPipelineState(presentPipeline)
                encoder.setFragmentTexture(target, index: 0)
                encoder.setFragmentBytes(&exposure, length: MemoryLayout<Float>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                encoder.endEncoding()
            }
            commandBuffer.present(drawable)
        }
        commandBuffer.commit()
    }

    // MARK: Helpers

    private func encodeSimulation(commandBuffer: MTLCommandBuffer, view: MTKView, particles: MTLBuffer,
                                  resolution: SIMD2<Float>, count: Int, dt: Float) {
        let touchView = view as? ParticleMTKView
        touchView?.decayVelocities()
        var touches: [GPUTouch] = (touchView?.touchSamples.values.map { sample in
            GPUTouch(position: SIMD4<Float>(sample.position.x, sample.position.y, sample.pressure, 0),
                     velocity: SIMD4<Float>(sample.velocity.x, sample.velocity.y, 0, 0))
        }) ?? []
        if touches.count > Self.maxTouches { touches = Array(touches.prefix(Self.maxTouches)) }
        let touchCount = touches.count
        if touches.isEmpty { touches.append(GPUTouch(position: .zero, velocity: .zero)) }

        var uniforms = SimUniforms(
            resolution: resolution,
            dt: dt,
            time: simTime,
            gravity: currentGravity(view: view),
            damping: Float(settings.damping),
            strength: Float(settings.strength),
            touchCount: UInt32(touchCount),
            mode: UInt32(settings.tool.rawValue),
            particleCount: UInt32(count),
            edgeMode: UInt32(settings.edgeMode.rawValue)
        )

        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(updatePipeline)
        encoder.setBuffer(particles, offset: 0, index: 0)
        encoder.setBytes(&uniforms, length: MemoryLayout<SimUniforms>.stride, index: 1)
        touches.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                encoder.setBytes(base, length: raw.count, index: 2)
            }
        }
        dispatch(encoder, pipeline: updatePipeline, count: count)
        encoder.endEncoding()
    }

    private func renderUniforms(resolution: SIMD2<Float>, count: Int, fade: Float, trails: Bool) -> RenderUniforms {
        let colors = settings.palette.colors
        let base = 0.35 * sqrtf(1_000_000 / Float(max(count, 1))) * Float(settings.brightness)
        let intensity = trails ? base * min(1, fade * 4) : base
        return RenderUniforms(
            resolution: resolution,
            pointSize: Float(settings.pointSize),
            intensity: intensity,
            color0: colors.0,
            color1: colors.1,
            color2: colors.2,
            paletteMode: settings.palette.isRainbow ? 1 : 0,
            speedScale: 1.0 / 1500.0
        )
    }

    private func ensureAccumTextures(width: Int, height: Int) {
        if accumTextures.count == 2, accumTextures[0].width == width, accumTextures[0].height == height { return }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
                                                                  width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        accumTextures = (0..<2).compactMap { _ in device.makeTexture(descriptor: descriptor) }
        currentAccum = 0
        accumNeedsClear = true
    }

    private func dispatch(_ encoder: MTLComputeCommandEncoder, pipeline: MTLComputePipelineState, count: Int) {
        let width = min(256, pipeline.maxTotalThreadsPerThreadgroup)
        encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1))
    }

    private func updateFPS(_ now: CFTimeInterval) {
        if fpsStart == 0 { fpsStart = now }
        fpsFrames += 1
        let elapsed = now - fpsStart
        if elapsed >= 0.5 {
            settings.fps = Double(fpsFrames) / elapsed
            fpsFrames = 0
            fpsStart = now
        }
    }

    /// Gravity from the accelerometer, expressed in screen pixels / s².
    private func currentGravity(view: MTKView) -> SIMD2<Float> {
        guard settings.gravityEnabled else {
            if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
            return .zero
        }
        if !motion.isDeviceMotionActive, motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 60.0
            motion.startDeviceMotionUpdates()
        }
        guard let gravity = motion.deviceMotion?.gravity else { return .zero }
        let gx = Float(gravity.x)
        let gy = Float(gravity.y)
        let screen: SIMD2<Float>
        switch view.window?.windowScene?.effectiveGeometry.interfaceOrientation ?? .portrait {
        case .portraitUpsideDown: screen = SIMD2<Float>(-gx, gy)
        case .landscapeLeft: screen = SIMD2<Float>(gy, gx)
        case .landscapeRight: screen = SIMD2<Float>(-gy, -gx)
        default: screen = SIMD2<Float>(gx, -gy)
        }
        return screen * 2200
    }
}
