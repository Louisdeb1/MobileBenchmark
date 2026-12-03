import MetalKit
import UIKit

/// A finger or Apple Pencil currently on the screen.
struct TouchSample {
    var position: SIMD2<Float>   // pixels
    var velocity: SIMD2<Float>   // pixels / second
    var pressure: Float          // 0...1 (0.5 for fingers)
    var lastUpdate: TimeInterval
}

/// MTKView that keeps track of every touch, with velocity and Pencil pressure.
final class ParticleMTKView: MTKView {
    private(set) var touchSamples: [ObjectIdentifier: TouchSample] = [:]

    override init(frame frameRect: CGRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device)
        isMultipleTouchEnabled = true
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        isMultipleTouchEnabled = true
    }

    private func pixel(_ point: CGPoint) -> SIMD2<Float> {
        SIMD2<Float>(Float(point.x * contentScaleFactor), Float(point.y * contentScaleFactor))
    }

    private func pressure(of touch: UITouch) -> Float {
        if touch.type == .pencil, touch.maximumPossibleForce > 0 {
            return Float(min(1, touch.force / touch.maximumPossibleForce))
        }
        return 0.5
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            touchSamples[ObjectIdentifier(touch)] = TouchSample(
                position: pixel(touch.location(in: self)),
                velocity: .zero,
                pressure: pressure(of: touch),
                lastUpdate: touch.timestamp
            )
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            let position = pixel(touch.location(in: self))
            guard var sample = touchSamples[id] else {
                touchSamples[id] = TouchSample(position: position, velocity: .zero, pressure: pressure(of: touch), lastUpdate: touch.timestamp)
                continue
            }
            let dt = Float(max(touch.timestamp - sample.lastUpdate, 1.0 / 240.0))
            let instant = (position - sample.position) / dt
            sample.velocity = sample.velocity * 0.5 + instant * 0.5
            sample.position = position
            sample.pressure = pressure(of: touch)
            sample.lastUpdate = touch.timestamp
            touchSamples[id] = sample
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { touchSamples[ObjectIdentifier(touch)] = nil }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { touchSamples[ObjectIdentifier(touch)] = nil }
    }

    /// A finger that stays still stops "stirring".
    func decayVelocities() {
        let now = ProcessInfo.processInfo.systemUptime
        for (id, sample) in touchSamples where now - sample.lastUpdate > 0.03 {
            var updated = sample
            updated.velocity *= 0.85
            touchSamples[id] = updated
        }
    }
}
