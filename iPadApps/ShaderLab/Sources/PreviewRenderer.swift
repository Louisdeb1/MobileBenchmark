import MetalKit
import QuartzCore
import UIKit

/// Must match `struct Uniforms` in Resources/Shaders/header.txt.
struct ShaderUniforms {
    var resolution: SIMD2<Float>
    var time: Float
    var frame: Float
    var touch: SIMD2<Float>
    var touchDown: Float
    var pressure: Float
}

final class PreviewRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let queue: MTLCommandQueue

    var pipeline: MTLRenderPipelineState?
    var paused = false
    var onFPS: ((Double) -> Void)?

    var touch = SIMD2<Float>(0.5, 0.5)
    var touchDown: Float = 0
    var pressure: Float = 0

    private var time: Double = 0
    private var frame: Float = 0
    private var lastTimestamp: CFTimeInterval = 0
    private var fpsFrames = 0
    private var fpsStart: CFTimeInterval = 0

    init?(device: MTLDevice) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        super.init()
    }

    func resetTime() {
        time = 0
        frame = 0
    }

    var currentTime: Double { time }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastTimestamp == 0 ? 0 : min(now - lastTimestamp, 0.1)
        lastTimestamp = now
        if !paused {
            time += dt
            frame += 1
        }
        countFrame(now)

        guard let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = queue.makeCommandBuffer()
        else { return }

        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1)

        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            if let pipeline {
                let size = view.drawableSize
                var uniforms = ShaderUniforms(
                    resolution: SIMD2<Float>(Float(size.width), Float(size.height)),
                    time: Float(time),
                    frame: frame,
                    touch: touch,
                    touchDown: touchDown,
                    pressure: pressure
                )
                encoder.setRenderPipelineState(pipeline)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encoder.endEncoding()
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func countFrame(_ now: CFTimeInterval) {
        if fpsStart == 0 { fpsStart = now }
        fpsFrames += 1
        let elapsed = now - fpsStart
        if elapsed >= 0.5 {
            onFPS?(Double(fpsFrames) / elapsed)
            fpsFrames = 0
            fpsStart = now
        }
    }
}

/// MTKView forwarding touches (finger or Pencil) to the renderer in 0…1 coordinates.
final class PreviewMTKView: MTKView {
    weak var renderer: PreviewRenderer?

    private func update(with touch: UITouch, down: Bool) {
        guard let renderer, bounds.width > 0, bounds.height > 0 else { return }
        let location = touch.location(in: self)
        renderer.touch = SIMD2<Float>(Float(location.x / bounds.width), Float(1 - location.y / bounds.height))
        renderer.touchDown = down ? 1 : 0
        if touch.type == .pencil, touch.maximumPossibleForce > 0 {
            renderer.pressure = Float(min(1, touch.force / touch.maximumPossibleForce))
        } else {
            renderer.pressure = down ? 0.5 : 0
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { update(with: touch, down: true) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { update(with: touch, down: true) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { update(with: touch, down: false) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { update(with: touch, down: false) }
    }
}
