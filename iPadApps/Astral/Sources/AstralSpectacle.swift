import Foundation
import simd

/// Deterministic hash in [0, 1) for the tunnel streaks.
private func warpHash(_ i: Int, _ salt: UInt32) -> Float {
    var h = UInt32(truncatingIfNeeded: i) &* 747_796_405 &+ salt &* 2_891_336_453
    h = ((h >> ((h >> 28) &+ 4)) ^ h) &* 277_803_737
    h = (h >> 22) ^ h
    return Float(h & 0xFF_FFFF) / Float(0x100_0000)
}

/// The hyperspace tunnel (jumps, and a hint of it in cruise and boost) and the screenshot scenes.
extension AstralGame {

    // MARK: Hyperspace tunnel

    /// Eases the tunnel strength: 1 during a jump, a light touch in cruise and boost.
    func updateWarp(dt: Float) {
        var target: Float = 0
        if hud.overlay == .jump {
            target = jumpWarp
        } else if hud.overlay == .none && player.alive && docked == nil && dockingStation == nil {
            if cruiseState == 2 {
                target = 0.16 + 0.22 * min(1, cruiseSpeed / 150_000)
            } else if cruiseState == 1 {
                target = 0.1 * cruiseCharge
            } else if input.isHeld("boost") && boostEnergy > 0.05 {
                target = 0.1
            }
        }
        warp += (target - warp) * damp(hud.overlay == .jump ? 25 : 3.5, dt)
        if warp < 0.002 { warp = 0 }
        warpPhase += dt * (0.35 + 2.2 * warp)
        if warpPhase > 1000 { warpPhase -= 1000 }
        if let r = renderer {
            let jumping: Float = hud.overlay == .jump ? warp : 0
            r.aberration = warp * 0.006 + jumping * 0.012
            r.vignetteBoost = warp * 0.4
        }
    }

    /// Streaks of light rushing past on a cylinder around the camera axis, rings, and the glow at the far end.
    func appendWarpTunnel(r: SpaceRenderer) {
        let s = warp
        guard s > 0.01 else { return }
        let rot = r.camera.orientation
        let fwd = rot.forward, right = rot.right, up = rot.up
        let length: Float = 1500
        let blue = float3(0.55, 0.8, 1.0), white = float3(0.85, 0.92, 1.0), violet = float3(0.72, 0.55, 1.0)
        let count = Int(50 + 230 * s)
        for i in 0..<count {
            let a = warpHash(i, 1) * 2 * .pi
            let spread = warpHash(i, 2)
            let rad = 26 + 190 * spread * spread
            let phase = warpHash(i, 4) + warpPhase * (0.7 + 0.6 * warpHash(i, 3))
            let z = length * (1 - (phase - floor(phase)))
            let fade = smoothstepf(length, length * 0.72, z) * smoothstepf(4, 70, z)
            let intensity = (2.4 + 3.2 * warpHash(i, 7)) * s * fade
            if intensity < 0.02 { continue }
            let pick = warpHash(i, 6)
            let color = pick < 0.14 ? violet : (pick < 0.55 ? white : blue)
            let streakLength = (60 + 170 * warpHash(i, 5)) * (0.35 + 0.65 * s)
            let width = (0.28 + 0.4 * warpHash(i, 8)) * (1 + z / 260)
            let p = fwd * z + right * (cos(a) * rad) + up * (sin(a) * rad)
            r.sprites.append(SpriteInstance(posSize: float4(p, width), color: float4(color, intensity),
                                            axis: float4(-fwd * streakLength, SpriteShape.streak.rawValue)))
        }
        for j in 0..<5 {
            let phase = Float(j) / 5 + warpPhase * 0.55
            let z = length * (1 - (phase - floor(phase)))
            let k = smoothstepf(length, length * 0.6, z) * smoothstepf(30, 220, z)
            if k < 0.01 { continue }
            r.sprites.append(SpriteInstance(posSize: float4(fwd * z, 150), color: float4(blue, 0.7 * s * s * k),
                                            axis: float4(0, 0, 0, SpriteShape.ring.rawValue)))
        }
        r.sprites.append(SpriteInstance(posSize: float4(fwd * 4000, 900 * s), color: float4(white, 1.1 * s * s),
                                        axis: float4(0, 0, 0, SpriteShape.corona.rawValue)))
    }

    // MARK: Screenshot scenes

    /// Shot 4: a battle with Le Léviathan in front of Fanal (HUD shown). Shot 5: inside the hyperspace tunnel.
    func setUpShotScene(_ index: Int, r: SpaceRenderer, sys: StarSystem) {
        let b = sys.def.bodies.firstIndex(where: { $0.ring != nil }) ?? 0
        let c = sys.bodyPos[b]
        let rad = sys.def.bodies[b].radius
        let toStar = simd_normalize(-c + double3(0, 1, 0))
        let a = atan2(toStar.z, toStar.x) + 1.0
        let pos = c + double3(cos(a), 0.2, sin(a)) * rad * 3.3
        let viewDir = simd_normalize(f3(c - pos))
        let side = simd_normalize(simd_cross(viewDir, float3(0, 1, 0)))
        let look = simd_normalize(viewDir - side * 0.32)
        player.position = pos
        player.orientation = simd_quatf.looking(look)
        player.velocity = look * 120
        player.engine = 0.8
        previousPosition = pos
        camOrientation = player.orientation
        lookIdle = -1000
        if index == 5 {
            let gi = sys.def.gates.firstIndex { $0.target == 3 } ?? 0
            let target = sys.def.gates.indices.contains(gi) ? sys.def.gates[gi].target : 3
            jumpTarget = target
            jumpFrom = sys.index
            jumpTimer = 0
            jumpBaked = nil
            jumpInstalledAt = nil
            hud.jumpTarget = Galaxy.systems[target].name
            hud.overlay = .jump
            camZoom = 1.2
            camLook = .zero
            return
        }
        camZoom = 1.5
        camLook = float2(0.16, -0.05)
        let bossPos = pos + d3(look * 720 + float3(0, 70, 0) + side * 40)
        spawnLeviathan(at: bossPos, facing: simd_normalize(-side - look * 0.35), missionID: nil, sys: sys)
        spawnPirateGroup(at: pos + d3(look * 420 - side * 160), wing: 2, leaderName: nil, missionID: nil, sys: sys)
        showToast(Contracts.leviathanName, "Cuirassé pirate. Ses quatre tourelles alimentent un bouclier impénétrable.",
                  symbol: "exclamationmark.shield.fill", tone: .warning)
        updateChaseCamera(dt: 1, look: .zero, zoom: 0, r: r)
    }

    /// Scripted beats of the battle shot, then the scene freezes for the capture.
    func updateShotScene(dt: Float, r: SpaceRenderer, sys: StarSystem) {
        guard ShotMode.index == 4, !shotFrozen else { return }
        shotTime += dt
        player.position += d3(player.velocity * dt)
        fireCooldown = max(0, fireCooldown - dt)
        if fireCooldown <= 0 { fireLaser() }
        let turrets = npcs.filter { $0.alive && $0.role == .turret }
        if shotStep == 0 && shotTime > 0.35 {
            shotStep = 1
            for t in turrets.prefix(2) {
                lockShip = t
                lockProgress = 1
                missileCooldown = 0
                launchPlayerMissile()
            }
        }
        if shotStep == 1 && shotTime > 0.8 {
            shotStep = 2
            if let boss = npcs.first(where: { $0.alive && $0.role == .dreadnought }) { launchBossMissiles(boss) }
        }
        if shotStep == 2 && shotTime > 1.35 {
            shotStep = 3
            if let victim = npcs.first(where: { $0.alive && $0.role == .pirate }) {
                victim.hull = 0
                victim.alive = false
                destroyNPC(victim, byPlayer: true)
            }
        }
        if turrets.count > 2 {
            lockShip = turrets[2]
            lockProgress = 1
        }
        updateChaseCamera(dt: dt, look: .zero, zoom: 0, r: r)
        if shotStep == 3 && shotTime > 1.9 && shotFrames > 40 {
            shotFrozen = true
            ShotMode.markReady()
        }
    }
}
