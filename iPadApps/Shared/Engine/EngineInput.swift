import GameController
import SwiftUI
import simd

/// Input shared by touch controls, a hardware keyboard, a mouse/trackpad and game controllers.
/// Touch views write into it; the game reads it once per frame on the main thread.
final class InputState {
    /// Virtual joystick, x = right, y = forward, length <= 1.
    var stick = float2.zero
    /// Accumulated look delta in points since the last frame.
    var lookDelta = float2.zero
    /// Pinch / scroll zoom accumulated since the last frame (positive = zoom in).
    var zoomDelta: Float = 0
    private(set) var held: Set<String> = []
    private var tapped: Set<String> = []

    /// Keyboard keys mapped to actions, per game.
    var keyBindings: [String: [GCKeyCode]] = [:]
    /// Gamepad buttons mapped to actions: "a", "b", "x", "y", "lb", "rb", "lt", "rt", "menu", "l3", "r3", "up", "down", "left", "right".
    var padBindings: [String: [String]] = [:]
    private var previousHardware: Set<String> = []
    private var mouseDelta = float2.zero
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCMouseDidConnect, object: nil, queue: .main) { [weak self] note in
            self?.attachMouse(note.object as? GCMouse)
        })
        attachMouse(GCMouse.current)
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func attachMouse(_ mouse: GCMouse?) {
        mouse?.mouseInput?.mouseMovedHandler = { [weak self] _, dx, dy in
            DispatchQueue.main.async { self?.mouseDelta += float2(dx, -dy) }
        }
        mouse?.mouseInput?.scroll.valueChangedHandler = { [weak self] _, _, y in
            DispatchQueue.main.async { self?.zoomDelta += y * 0.05 }
        }
    }

    func press(_ action: String) {
        held.insert(action)
        tapped.insert(action)
    }

    func release(_ action: String) { held.remove(action) }

    func isHeld(_ action: String) -> Bool { held.contains(action) || hardwareHeld.contains(action) }

    /// True once per press (touch or hardware).
    func consume(_ action: String) -> Bool { tapped.remove(action) != nil }

    private var hardwareHeld: Set<String> = []

    struct Frame {
        var move: float2
        var look: float2
        var zoom: Float
    }

    /// Reads hardware devices and returns this frame's combined movement and look input.
    func poll() -> Frame {
        var move = stick
        var look = lookDelta + mouseDelta * 1.2
        var zoom = zoomDelta
        lookDelta = .zero
        mouseDelta = .zero
        zoomDelta = 0

        var hw: Set<String> = []
        if let kb = GCKeyboard.coalesced?.keyboardInput {
            func down(_ k: GCKeyCode) -> Bool { kb.button(forKeyCode: k)?.isPressed ?? false }
            var k = float2.zero
            if down(.keyW) || down(.upArrow) { k.y += 1 }
            if down(.keyS) || down(.downArrow) { k.y -= 1 }
            if down(.keyD) || down(.rightArrow) { k.x += 1 }
            if down(.keyA) || down(.leftArrow) { k.x -= 1 }
            if k != .zero { move = simd_normalize(k) }
            for (action, keys) in keyBindings where keys.contains(where: down) { hw.insert(action) }
        }
        if let pad = GCController.current?.extendedGamepad {
            let l = float2(pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value)
            if simd_length(l) > 0.15 { move = l }
            let r = float2(pad.rightThumbstick.xAxis.value, pad.rightThumbstick.yAxis.value)
            if simd_length(r) > 0.12 { look += r * 9 }
            zoom += (pad.dpad.up.isPressed ? 0.03 : 0) - (pad.dpad.down.isPressed ? 0.03 : 0)
            let buttons: [String: Bool] = [
                "a": pad.buttonA.isPressed, "b": pad.buttonB.isPressed, "x": pad.buttonX.isPressed, "y": pad.buttonY.isPressed,
                "lb": pad.leftShoulder.isPressed, "rb": pad.rightShoulder.isPressed,
                "lt": pad.leftTrigger.isPressed, "rt": pad.rightTrigger.isPressed,
                "menu": pad.buttonMenu.isPressed,
                "l3": pad.leftThumbstickButton?.isPressed ?? false, "r3": pad.rightThumbstickButton?.isPressed ?? false,
                "up": pad.dpad.up.isPressed, "down": pad.dpad.down.isPressed,
                "left": pad.dpad.left.isPressed, "right": pad.dpad.right.isPressed,
            ]
            for (action, names) in padBindings where names.contains(where: { buttons[$0] == true }) { hw.insert(action) }
        }
        for action in hw.subtracting(previousHardware) { tapped.insert(action) }
        previousHardware = hw
        hardwareHeld = hw
        if simd_length(move) > 1 { move = simd_normalize(move) }
        return Frame(move: move, look: look, zoom: zoom)
    }

    /// Clears taps nobody consumed this frame (avoids stale presses).
    func endFrame() { tapped.removeAll() }

    var hasHardwareController: Bool { GCController.current != nil }
}

// MARK: - Touch controls (SwiftUI)

/// Left-thumb virtual joystick that appears where the finger lands.
struct VirtualJoystick: View {
    let input: InputState
    var radius: CGFloat = 64
    @State private var origin: CGPoint?
    @State private var knob: CGPoint = .zero

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.clear.contentShape(Rectangle())
                let center = origin ?? CGPoint(x: radius + 40, y: geo.size.height - radius - 50)
                Circle()
                    .fill(.white.opacity(origin == nil ? 0.08 : 0.14))
                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 2))
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center)
                Circle()
                    .fill(.white.opacity(origin == nil ? 0.25 : 0.55))
                    .frame(width: radius * 0.9, height: radius * 0.9)
                    .position(x: center.x + knob.x, y: center.y + knob.y)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if origin == nil { origin = value.startLocation }
                        guard let o = origin else { return }
                        var d = CGPoint(x: value.location.x - o.x, y: value.location.y - o.y)
                        let len = sqrt(d.x * d.x + d.y * d.y)
                        if len > radius { d = CGPoint(x: d.x / len * radius, y: d.y / len * radius) }
                        knob = d
                        input.stick = float2(Float(d.x / radius), Float(-d.y / radius))
                    }
                    .onEnded { _ in
                        origin = nil
                        knob = .zero
                        input.stick = .zero
                    }
            )
        }
    }
}

/// Area that turns finger drags into camera look deltas (and pinches into zoom).
struct LookPad: View {
    let input: InputState
    @State private var last: CGSize = .zero
    @State private var lastScale: CGFloat = 1

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let dx = value.translation.width - last.width
                        let dy = value.translation.height - last.height
                        last = value.translation
                        input.lookDelta += float2(Float(dx), Float(-dy))
                    }
                    .onEnded { _ in last = .zero }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        input.zoomDelta += Float(value.magnification - lastScale)
                        lastScale = value.magnification
                    }
                    .onEnded { _ in lastScale = 1 }
            )
    }
}

/// Round on-screen button that reports press and release (hold-capable).
struct ActionButton: View {
    let input: InputState
    let action: String
    var symbol: String
    var label: String? = nil
    var size: CGFloat = 72
    var tint: Color = .white
    @State private var pressed = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(Circle().fill(.black.opacity(pressed ? 0.45 : 0.28)))
                .overlay(Circle().stroke(tint.opacity(pressed ? 0.9 : 0.45), lineWidth: 2))
                .scaleEffect(pressed ? 0.92 : 1)
            if let label {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 2)
            }
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressed {
                        pressed = true
                        input.press(action)
                    }
                }
                .onEnded { _ in
                    pressed = false
                    input.release(action)
                }
        )
        .accessibilityLabel(label ?? action)
    }
}
