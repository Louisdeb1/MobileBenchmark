import simd

/// Flat surfaces the player can stand on (docks, floors, decks).
struct Platform {
    var center: float3
    var halfX: Float
    var halfZ: Float
    var yaw: Float
    var top: Float

    func contains(_ p: float3, margin: Float = 0) -> Bool {
        let rel = p.xz - center.xz
        let c = cos(yaw), s = sin(yaw)
        let lx = c * rel.x - s * rel.y
        let lz = s * rel.x + c * rel.y
        return abs(lx) <= halfX + margin && abs(lz) <= halfZ + margin
    }
}

enum MoveMode: String, Codable {
    case ground, air, glide, swim, climb, boat
}

/// Inputs of one frame, already expressed in world space.
struct PlayerInput {
    var move = float2.zero        // world xz direction * magnitude (0..1)
    var run = false
    var jumpPressed = false
}

/// Third-person character controller: walking, running, climbing, swimming and gliding.
final class PlayerController {
    var position: float3
    var velocity = float3.zero
    var yaw: Float
    var mode: MoveMode = .ground
    var stamina: Float = 100
    var maxStamina: Float = 100
    var exhausted = false
    var phase: Float = 0
    var lastSafe: float3
    var hasGlider = true
    var lean: Float = 0
    private(set) var speedXZ: Float = 0
    private(set) var landedImpact: Float = 0
    private(set) var footstep = false
    private var stepAccumulator: Float = 0
    private var airTime: Float = 0
    private var staminaRegenDelay: Float = 0

    // Statistics.
    var distanceWalked: Float = 0
    var distanceGlided: Float = 0
    var distanceSwum: Float = 0

    static let waterLevel: Float = 0
    static let swimDepth: Float = 1.15

    init(position: float3, yaw: Float) {
        self.position = position
        self.yaw = yaw
        lastSafe = position
    }

    var pose: CharacterPose {
        switch mode {
        case .ground: return speedXZ < 0.3 ? .idle : (speedXZ > 6 ? .run : .walk)
        case .air: return airTime > 0.6 ? .fall : (speedXZ > 6 ? .run : .walk)
        case .glide: return .glide
        case .swim: return .swim
        case .climb: return .climb
        case .boat: return .sit
        }
    }

    private func spend(_ amount: Float) {
        stamina = max(0, stamina - amount)
        staminaRegenDelay = 0.8
        if stamina <= 0 { exhausted = true }
    }

    private func groundHeight(world: WorldData, platforms: [Platform]) -> (Float, Bool) {
        var g = world.height(x: position.x, z: position.z)
        var onPlatform = false
        for p in platforms where p.contains(position, margin: 0.1) {
            if position.y >= p.top - 0.6 && p.top > g { g = p.top; onPlatform = true }
        }
        return (g, onPlatform)
    }

    func update(dt: Float, input: PlayerInput, world: WorldData, props: PropSystem, platforms: [Platform],
                extraColliders: (float3) -> float3) {
        footstep = false
        landedImpact = 0
        let moveLen = min(simd_length(input.move), 1)
        let moveDir = moveLen > 0.05 ? input.move / max(simd_length(input.move), 1e-4) : float2.zero
        let before = position

        // Stamina regeneration when resting on solid ground.
        staminaRegenDelay -= dt
        let restful = mode == .ground || mode == .boat
        if restful && staminaRegenDelay <= 0 && !(input.run && moveLen > 0.1) {
            stamina = min(maxStamina, stamina + dt * (exhausted ? 22 : 35))
            if stamina > maxStamina * 0.35 { exhausted = false }
        }

        switch mode {
        case .ground, .air:
            updateWalking(dt: dt, input: input, moveDir: moveDir, moveLen: moveLen, world: world, platforms: platforms)
        case .climb:
            updateClimbing(dt: dt, input: input, moveDir: moveDir, moveLen: moveLen, world: world)
        case .glide:
            updateGliding(dt: dt, input: input, moveDir: moveDir, moveLen: moveLen, world: world, platforms: platforms)
        case .swim:
            updateSwimming(dt: dt, input: input, moveDir: moveDir, moveLen: moveLen, world: world)
        case .boat:
            break
        }

        if mode != .boat {
            // Solid props and landmarks.
            if mode != .glide || position.y - world.height(x: position.x, z: position.z) < 25 {
                position = props.resolveCollisions(position: position, radius: 0.35, height: 1.8)
                position = extraColliders(position)
            }
            // World bounds.
            let m: Float = 20
            position.x = clampf(position.x, m, world.size - m)
            position.z = clampf(position.z, m, world.size - m)
        }

        let moved = simd_length((position - before).xz)
        speedXZ = moved / max(dt, 1e-4)
        switch mode {
        case .ground, .climb: distanceWalked += moved
        case .glide: distanceGlided += moved
        case .swim: distanceSwum += moved
        default: break
        }
        if mode == .ground || mode == .climb || mode == .swim {
            let stride: Float = mode == .swim ? 1.6 : (speedXZ > 6 ? 1.3 : 0.95)
            phase += moved / stride * .pi
            stepAccumulator += moved
            if stepAccumulator > stride && mode == .ground {
                stepAccumulator = 0
                footstep = true
            }
        }
        if mode == .ground && position.y > 0.5 { lastSafe = position }
    }

    private func faceTowards(_ dir: float2, rate: Float, dt: Float) {
        guard simd_length(dir) > 0.01 else { return }
        let target = atan2(-dir.x, -dir.y)
        yaw += angleDelta(yaw, target) * damp(rate, dt)
    }

    private func updateWalking(dt: Float, input: PlayerInput, moveDir: float2, moveLen: Float, world: WorldData, platforms: [Platform]) {
        let (ground, onPlatform) = groundHeight(world: world, platforms: platforms)
        let grounded = position.y <= ground + 0.05 && velocity.y <= 0.01
        let running = input.run && !exhausted && moveLen > 0.3 && grounded
        var speed: Float = running ? 8.2 : 4.4
        speed *= moveLen
        // Slow down uphill on steep terrain.
        let n = world.normal(x: position.x, z: position.z)
        let slope = 1 - n.y
        let downhill = simd_normalize(float2(n.x, n.z) + 1e-5)
        let uphillness = moveLen > 0.05 ? -simd_dot(moveDir, downhill) : 0
        if !onPlatform && slope > 0.25 && uphillness > 0 { speed *= 1 - min((slope - 0.25) * 1.6, 0.6) * uphillness }
        if running { spend(13 * dt) }

        let desired = moveDir * speed
        let control: Float = grounded ? 12 : 2.5
        let k = damp(control, dt)
        velocity.x += (desired.x - velocity.x) * k
        velocity.z += (desired.y - velocity.z) * k
        if moveLen > 0.05 { faceTowards(moveDir, rate: grounded ? 12 : 4, dt: dt) }

        if grounded {
            mode = .ground
            airTime = 0
            if input.jumpPressed {
                velocity.y = 7.6
                mode = .air
            } else {
                velocity.y = 0
            }
            // Steep wall ahead: start climbing.
            if !onPlatform && slope > 0.62 && uphillness > 0.5 && moveLen > 0.4 && stamina > 1 && !exhausted {
                mode = .climb
                velocity = .zero
                return
            }
            // Too steep to stand: slide.
            if !onPlatform && slope > 0.72 {
                velocity.x += downhill.x * 9 * dt * 4
                velocity.z += downhill.y * 9 * dt * 4
            }
        } else {
            airTime += dt
            mode = .air
            velocity.y -= 22 * dt
            if input.jumpPressed && hasGlider && stamina > 2 && !exhausted && airTime > 0.12 {
                mode = .glide
                velocity.y = max(velocity.y, -2)
                return
            }
        }

        let prevY = position.y
        position += velocity * dt
        let (g2, _) = groundHeight(world: world, platforms: platforms)
        // Follow slopes downwards while walking instead of bouncing.
        if mode == .ground && position.y > g2 && position.y - g2 < 0.6 && velocity.y <= 0 {
            position.y = g2
        }
        if position.y < g2 {
            if mode == .air && prevY - g2 > 0.3 { landedImpact = min(-velocity.y / 20, 1) }
            position.y = g2
            if velocity.y < 0 { velocity.y = 0 }
            mode = .ground
        }
        // Water.
        let terrain = world.height(x: position.x, z: position.z)
        if !onPlatform && terrain < Self.waterLevel - Self.swimDepth && position.y < Self.waterLevel - Self.swimDepth + 0.3 {
            mode = .swim
            velocity.y = 0
        }
    }

    private func updateClimbing(dt: Float, input: PlayerInput, moveDir: float2, moveLen: Float, world: WorldData) {
        let n = world.normal(x: position.x, z: position.z)
        let slope = 1 - n.y
        let downhill = simd_normalize(float2(n.x, n.z) + 1e-5)
        let uphill = -downhill
        let side = float2(-uphill.y, uphill.x)
        faceTowards(uphill, rate: 10, dt: dt)
        // Decompose the stick into "up the wall" and "along the wall".
        let up = simd_dot(moveDir, uphill) * moveLen
        let along = simd_dot(moveDir, side) * moveLen
        var d = uphill * up * 1.9 + side * along * 1.5
        if input.jumpPressed && stamina > 15 {
            d += uphill * 7
            spend(18)
        }
        spend((moveLen > 0.1 ? 9 : 3) * dt)
        position.x += d.x * dt
        position.z += d.y * dt
        position.y = world.height(x: position.x, z: position.z)
        velocity = .zero
        if stamina <= 0 {
            mode = .air
            velocity = float3(downhill.x * 2, 0, downhill.y * 2)
            return
        }
        if slope < 0.5 || (up < -0.5 && slope < 0.66) {
            mode = .ground
        }
        if input.jumpPressed && up < -0.3 {
            // Jump away from the wall.
            mode = .air
            velocity = float3(downhill.x * 4, 5, downhill.y * 4)
        }
        if position.y < Self.waterLevel - 0.6 { mode = .swim }
    }

    private func updateGliding(dt: Float, input: PlayerInput, moveDir: float2, moveLen: Float, world: WorldData, platforms: [Platform]) {
        spend(3.2 * dt)
        let forward = float2(-sin(yaw), -cos(yaw))
        // Steering: turn towards the stick direction.
        var turn: Float = 0
        if moveLen > 0.1 {
            let target = atan2(-moveDir.x, -moveDir.y)
            turn = clampf(angleDelta(yaw, target), -1.2, 1.2)
            yaw += turn * 1.7 * dt
        }
        lean += (-turn * 0.5 - lean) * damp(5, dt)
        let diving = simd_dot(moveDir, forward) * moveLen
        var hSpeed: Float = 11.5 + max(diving, 0) * 6
        if input.run && !exhausted { hSpeed += 5; spend(5 * dt) }
        let sink: Float = 1.7 + max(diving, 0) * 3.5 - min(diving, 0) * 0.4
        let targetV = float3(forward.x * hSpeed, -sink, forward.y * hSpeed)
        velocity += (targetV - velocity) * damp(2.2, dt)
        position += velocity * dt
        let (g, _) = groundHeight(world: world, platforms: platforms)
        if position.y <= g {
            position.y = g
            mode = .ground
            lean = 0
            velocity.y = 0
            return
        }
        if position.y < Self.waterLevel - 0.4 {
            mode = .swim
            lean = 0
            velocity.y = 0
            return
        }
        if input.jumpPressed || stamina <= 0 {
            mode = .air
            lean = 0
            airTime = 0.7
        }
    }

    private func updateSwimming(dt: Float, input: PlayerInput, moveDir: float2, moveLen: Float, world: WorldData) {
        let sprint = input.run && !exhausted && moveLen > 0.3
        var speed: Float = sprint ? 4.2 : 2.4
        if exhausted { speed = 1.3 }
        if sprint { spend(14 * dt) } else if stamina < maxStamina { stamina = min(maxStamina, stamina + dt * 4) }
        let desired = moveDir * speed * moveLen
        let k = damp(4, dt)
        velocity.x += (desired.x - velocity.x) * k
        velocity.z += (desired.y - velocity.z) * k
        if moveLen > 0.05 { faceTowards(moveDir, rate: 6, dt: dt) }
        position.x += velocity.x * dt
        position.z += velocity.z * dt
        let bob = sin(phase * 0.5) * 0.05
        position.y += (Self.waterLevel - Self.swimDepth + bob - position.y) * damp(6, dt)
        let terrain = world.height(x: position.x, z: position.z)
        if terrain > Self.waterLevel - Self.swimDepth + 0.05 {
            mode = .ground
            position.y = terrain
        }
    }
}

/// Orbit camera following the player, kept above the ground and the sea.
final class OrbitCamera {
    var yaw: Float = 0
    var pitch: Float = -0.25
    var distance: Float = 6
    var targetDistance: Float = 6
    private var smoothedTarget = float3.zero
    private var initialized = false
    var autoRecenter = true
    private var idle: Float = 0

    func update(dt: Float, look: float2, zoom: Float, target: float3, mode: MoveMode, world: WorldData, camera: inout Camera,
                follow: Float? = nil) {
        if autoRecenter, let follow, look == .zero {
            idle += dt
            if idle > 2.5 { yaw += angleDelta(yaw, follow) * damp(0.7, dt) }
        } else {
            idle = 0
        }
        yaw -= look.x * 0.0055
        pitch = clampf(pitch - look.y * 0.0045, -1.25, 0.9)
        targetDistance = clampf(targetDistance * (1 - zoom * 0.9), 2.5, 22)
        var want = targetDistance
        if mode == .glide { want = max(want, 8.5) }
        if mode == .boat { want = max(want, 11) }
        distance += (want - distance) * damp(4, dt)
        if !initialized { smoothedTarget = target; initialized = true }
        smoothedTarget += (target - smoothedTarget) * damp(mode == .glide ? 9 : 14, dt)
        let focus = smoothedTarget + float3(0, mode == .boat ? 2.4 : 1.55, 0)
        let dir = float3(sin(yaw) * cos(pitch), -sin(pitch), cos(yaw) * cos(pitch))
        var pos = focus + dir * distance
        // Pull in when the terrain is between the camera and the player.
        var t: Float = 0.6
        while t < distance {
            let q = focus + dir * t
            if world.height(x: q.x, z: q.z) + 0.4 > q.y {
                pos = focus + dir * max(t - 0.4, 0.6)
                break
            }
            t += 0.5
        }
        let floorH = max(world.height(x: pos.x, z: pos.z), PlayerController.waterLevel) + 0.45
        if pos.y < floorH { pos.y = floorH }
        camera.position = pos
        camera.look(at: focus)
    }
}
