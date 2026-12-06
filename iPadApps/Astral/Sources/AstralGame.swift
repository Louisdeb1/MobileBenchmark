import MetalKit
import QuartzCore
import SwiftUI
import simd

/// Baked textures of one system.
struct BakedSystem {
    let index: Int
    let nebula: MTLTexture
    let planets: [PlanetTextures]
}

/// The whole game: loading, the frame loop, cameras and scene building.
/// Flight and combat live in AstralFlight.swift, stations and the map in AstralCommerce.swift.
final class AstralGame {
    let hud = AstralHUDState()
    let input = InputState()
    let audio = AstralAudio()
    let settings = AstralSettings.shared

    var renderer: SpaceRenderer?
    var meshes = AstralMeshes()
    var save = AstralSave()
    var system: StarSystem?
    var planetTextures: [PlanetTextures] = []
    let player = Ship(role: .player, faction: .player, name: "Alcyon", position: .zero, orientation: .identityRotation)
    var stats = ShipStats(levels: [:])
    var npcs: [Ship] = []
    var bolts: [Bolt] = []
    let particles = ParticleSystem()
    var loot: [Loot] = []
    let field = AsteroidField()
    let world = AstralWorld()

    // Flight.
    var throttleSet: Float = 0
    var cruiseState = 0
    var cruiseCharge: Float = 0
    var cruiseSpeed: Float = 0
    var autopilot = false
    var navKind = -1
    var navIndex = 0
    var docked: Int?
    var dockingStation: Int?
    var dockTimer: Float = 0
    var dockFrom = double3.zero
    var dockFromRotation = simd_quatf.identityRotation
    var scanProgress: Float = 0
    var fireCooldown: Float = 0
    var previousPosition = double3.zero
    var hostileNear = 0
    var lowHullWarned = false
    var gateCooldown: Float = 0
    var heatWarned: Float = 0
    var boostEnergy: Float = 1
    var autoThrottle: Float = 0
    var cruiseBlockReason: String?
    var hurt: Float = 0
    var currentPrompt: PromptInfo?
    var stationOffers: [Mission] = []
    var stationRumor: (text: String, title: String)?

    // Jump.
    var jumpTarget: Int?
    var jumpFrom = 0
    var jumpTimer: Float = 0
    var jumpBaked: BakedSystem?
    var jumpInstalledAt: Float?

    // Camera.
    var camLook = float2.zero
    var lookIdle: Float = 0
    var camZoom: Float = 1
    var camOrientation = simd_quatf.identityRotation
    var shake: Float = 0
    var titleAngle: Float = 0
    var deadTimer: Float = 0
    var deathPoint = double3.zero

    // Timers and bookkeeping.
    var time: Float = 0
    var lastTime: CFTimeInterval = 0
    var frameCount = 0
    var hudTimer: Float = 0
    var toastQueue: [AstralToast] = []
    var toastTimer: Float = 0
    var ambushTimer: Float = 90
    var trafficTimer: Float = 3
    var saveTimer: Float = 30
    var cargoFullTimer: Float = 0
    var viewSize = CGSize(width: 1194, height: 834)
    var fpsFrames = 0
    var fpsTime: CFTimeInterval = 0
    var shotFrames = 0
    var nextNPCName = 0

    // Missiles, debris and combat feedback (AstralWeapons.swift, AstralBoss.swift).
    var missiles: [Missile] = []
    var debris: [Debris] = []
    var wrecks: [Wreck] = []
    weak var lockShip: Ship?
    var lockProgress: Float = 0
    var missileCooldown: Float = 0
    var missileSide: Float = 1
    var missileBeep: Float = 0
    var missileWarningActive = false
    var hitMarker: Float = 0
    var killMarker: Float = 0
    var streak = 0
    var streakTimer: Float = 0
    var calloutSerial = 0
    var calloutTimer: Float = 0
    var bossHintShown = false
    var slowMo: Float = 0
    var trailTimer: Float = 0

    // Hyperspace tunnel and screenshot scenes (AstralSpectacle.swift).
    var warp: Float = 0
    var jumpWarp: Float = 0
    var warpPhase: Float = 0
    var shotTime: Float = 0
    var shotStep = 0
    var shotFrozen = false
    var shotWarmup = 0
    var shotMark: Float = 0

    // MARK: Loading

    func load() {
        ShotMode.reset()
        let saved = AstralSave.load()
        hud.hasSave = saved?.started ?? false
        var start = Galaxy.startSystem
        if let saved, saved.started { start = min(max(saved.system, 0), Galaxy.systems.count - 1) }
        if ShotMode.index == 3 { start = Galaxy.heart }
        if ShotMode.index == 2 { start = 3 }
        if ShotMode.index == 4 || ShotMode.index == 5 { start = Galaxy.lanterne }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let gpu = GPU() else {
                DispatchQueue.main.async { self.hud.loadingText = "Metal est indisponible sur cet appareil." }
                return
            }
            let renderer = SpaceRenderer(gpu: gpu, outputFormat: .bgra8Unorm_srgb)
            let meshes = AstralMeshFactory.make(gpu: gpu, batch: renderer.batch)
            DispatchQueue.main.async { self.hud.loadingText = "Formation des nébuleuses et des planètes…" }
            let baked = Self.bake(system: start, renderer: renderer)
            DispatchQueue.main.async {
                self.renderer = renderer
                self.meshes = meshes
                if let saved { self.save = saved }
                self.stats = ShipStats(levels: self.save.levels, hull: self.currentHull)
                self.install(baked)
                self.applyGraphicsSettings()
                self.audio.start()
                self.applyAudioSettings()
                if ShotMode.isActive {
                    self.hud.overlay = .none
                    self.applyShotPreset()
                } else {
                    self.hud.overlay = .title
                }
            }
        }
    }

    static func bake(system i: Int, renderer: SpaceRenderer) -> BakedSystem {
        let def = Galaxy.systems[i]
        let nebula = renderer.bakeSky(def, seed: i)
        let planets = def.bodies.map { renderer.bakePlanet($0) }
        return BakedSystem(index: i, nebula: nebula, planets: planets)
    }

    /// Makes a baked system the current one.
    func install(_ baked: BakedSystem) {
        guard let r = renderer else { return }
        let sys = StarSystem(index: baked.index)
        system = sys
        planetTextures = baked.planets
        r.nebula = baked.nebula
        field.configure(belts: sys.def.belts, seed: UInt32(baked.index * 7 + 3))
        npcs.removeAll()
        bolts.removeAll()
        loot.removeAll()
        particles.clear()
        clearWeapons()
        r.starPosition = .zero
        if let s = sys.def.star {
            r.starRadius = Float(s.radius)
            r.starLight = s.light
            r.holeRadius = 0
        } else if let h = sys.def.hole {
            r.starRadius = 0
            r.starLight = h.light
            r.holeRadius = Float(h.rs)
            r.holeDisk = float4(h.diskNormal, h.diskOuter)
        }
        r.ambient = hex3(sys.def.nebulaA) * 0.05 + float3(0.012, 0.013, 0.018)
        hud.systemName = sys.def.name
        if !save.visited.contains(baked.index) { save.visited.append(baked.index) }
        ambushTimer = Float.random(in: 60...120)
        trafficTimer = 2
        setUpWorld(sys: sys)
    }

    func applyGraphicsSettings() {
        guard let r = renderer else { return }
        r.graphics.bloom = Float(settings.bloom)
        r.graphics.lensFlare = settings.lensFlare ? 1 : 0
        r.graphics.dust = settings.spaceDust
    }

    func applyAudioSettings() {
        audio.musicVolume = Float(settings.music)
        audio.effectsVolume = Float(settings.effects)
    }

    // MARK: Frame

    func frame(view: MTKView) {
        guard let r = renderer, let sys = system else { return }
        let now = CACurrentMediaTime()
        var dt = Float(now - lastTime)
        lastTime = now
        dt = min(max(dt, 1.0 / 240), 1.0 / 15)
        if slowMo > 0 {
            // The final blast of a capital ship plays in slow motion.
            slowMo -= dt
            dt *= 0.3
        }
        frameCount += 1
        time += dt
        r.time = time
        viewSize = view.bounds.size
        let f = input.poll()
        if frameCount % 30 == 0 {
            applyGraphicsSettings()
            applyAudioSettings()
        }
        let overlay = hud.overlay
        let flying = overlay == .none && !ShotMode.isActive && docked == nil && dockingStation == nil

        if flying {
            if input.consume("pause") { hud.overlay = .pause }
            if input.consume("map") { openMap() }
        } else if overlay == .map || overlay == .pause {
            if input.consume("pause") || input.consume("map") { hud.overlay = .none }
        }

        let paused = overlay == .pause || overlay == .map || overlay == .loading
        let simDt: Float = paused || shotHolding ? 0 : dt
        if !paused && overlay != .title { save.playTime += Double(dt) }

        switch hud.overlay {
        case .title:
            updateTitleCamera(dt: dt, r: r, sys: sys)
        case .none:
            if ShotMode.isActive {
                updateShotScene(dt: dt, r: r, sys: sys)
            } else if dockingStation != nil {
                updateDocking(dt: dt, r: r, sys: sys)
            } else {
                updateFlight(dt: dt, frame: f, r: r, sys: sys)
                updateChaseCamera(dt: dt, look: f.look, zoom: f.zoom, r: r)
            }
        case .station, .ending:
            updateDockedCamera(dt: dt, r: r, sys: sys)
        case .dead:
            deadTimer += dt
            updateDeathCamera(dt: dt, r: r)
        case .jump:
            updateJump(dt: dt, r: r)
            updateChaseCamera(dt: dt, look: .zero, zoom: 0, r: r)
        default:
            break
        }

        if hud.overlay != .jump && simd_length(r.flash) > 0.001 {
            r.flash *= 1 - damp(2.5, dt)
            if simd_length(r.flash) < 0.01 { r.flash = .zero }
        }

        if simDt > 0 {
            updateNPCs(dt: simDt, sys: sys)
            updateBolts(dt: simDt, sys: sys)
            updateMissiles(dt: simDt, sys: sys)
            updateLoot(dt: simDt)
            updateDebris(dt: simDt)
            updateWrecks(dt: simDt)
            emitEngineTrails(dt: simDt)
            particles.update(dt: simDt)
            updateWorld(dt: simDt, sys: sys)
            if hud.overlay == .none && docked == nil { updateSpawns(dt: simDt, sys: sys) }
        }
        field.update(camera: r.camera.position)
        updateAudioLevels(dt: dt)
        updateWarp(dt: dt)

        buildScene(r: r, sys: sys)
        r.render(in: view)
        input.endFrame()

        // A frozen screenshot keeps its toasts and callouts on screen.
        tickMessages(dt: shotFrozen ? 0 : dt)
        tickCombatFeedback(dt: shotFrozen ? 0 : dt)
        hudTimer -= dt
        if hudTimer <= 0 {
            hudTimer = 0.05
            publishHUD(r: r, sys: sys)
        }
        saveTimer -= dt
        if saveTimer <= 0 {
            saveTimer = 45
            if save.started && hud.overlay == .none { storeSave() }
        }
        fpsFrames += 1
        if now - fpsTime > 1 {
            let fps = Int(Double(fpsFrames) / (now - fpsTime))
            if hud.fps != fps { hud.fps = fps }
            fpsFrames = 0
            fpsTime = now
        }
        if ShotMode.isActive {
            shotFrames += 1
            switch ShotMode.index ?? 1 {
            case 4:
                break   // updateShotScene marks the battle ready once its beats have played
            case 5:
                if hud.overlay == .jump && jumpTimer > 2.0 && shotFrames > 40 { ShotMode.markReady() }
            default:
                if shotFrames > 90 { ShotMode.markReady() }
            }
        }
    }

    // MARK: Cameras

    func updateChaseCamera(dt: Float, look: float2, zoom: Float, r: SpaceRenderer) {
        let sens = Float(settings.lookSensitivity)
        if simd_length(look) > 0.01 {
            camLook += float2(-look.x, look.y) * 0.004 * sens
            lookIdle = 0
        } else {
            lookIdle += dt
            if lookIdle > 1.2 { camLook *= 1 - damp(3, dt) }
        }
        camLook.y = clampf(camLook.y, -1.3, 1.3)
        if camLook.x > .pi { camLook.x -= 2 * .pi }
        if camLook.x < -.pi { camLook.x += 2 * .pi }
        camZoom = clampf(camZoom * (1 - zoom * 1.5), 0.55, 3)
        camOrientation = simd_slerp(camOrientation, player.orientation, damp(cruiseState == 2 ? 12 : 7, dt))
        let lookRot = camOrientation * simd_quatf(angle: camLook.x, axis: float3(0, 1, 0)) * simd_quatf(angle: camLook.y, axis: float3(1, 0, 0))
        let hullScale = currentHull.cameraScale
        let offset = lookRot.act(float3(0, 6.5, 30) * camZoom * hullScale)
        var pos = player.position + d3(offset)
        if shake > 0 {
            shake = max(0, shake - dt * 2.5)
            let j = float3(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1)) * shake * 0.8
            pos += d3(j)
        }
        let aim = player.position + d3(lookRot.act(float3(0, 3 * hullScale, -45)))
        r.camera.position = pos
        r.camera.orientation = simd_quatf.looking(f3(aim - pos), up: lookRot.up)
        var targetFov: Float = cruiseState == 2 ? 1.2 : (player.engine > 1.2 ? 1.1 : 1.0)
        if hud.overlay == .jump { targetFov = 1.0 + 0.6 * warp }
        r.camera.fovY += (targetFov - r.camera.fovY) * damp(hud.overlay == .jump ? 6 : 3, dt)
        r.cameraVelocity = player.velocity
    }

    func updateTitleCamera(dt: Float, r: SpaceRenderer, sys: StarSystem) {
        titleAngle += dt * 0.012
        var center = double3.zero
        var radius = 400_000.0
        if let i = sys.def.bodies.firstIndex(where: { $0.atmosphere != nil && $0.parent == nil }) ?? sys.def.bodies.indices.first {
            center = sys.bodyPos[i]
            radius = sys.def.bodies[i].radius
        }
        let toStar = simd_normalize(-center + double3(0, 1, 0))
        let base = atan2(toStar.z, toStar.x) + 0.9
        let a = base + Double(titleAngle)
        let pos = center + double3(cos(a), 0.22, sin(a)) * radius * 2.7
        let fwd = simd_normalize(f3(center - pos))
        let right = simd_normalize(simd_cross(fwd, float3(0, 1, 0)))
        let target = center - d3(right) * radius * 0.75
        r.camera.position = pos
        r.camera.orientation = simd_quatf.looking(f3(target - pos))
        r.camera.fovY = 0.9
        r.cameraVelocity = .zero
    }

    func updateDockedCamera(dt: Float, r: SpaceRenderer, sys: StarSystem) {
        guard let i = docked ?? dockingStation, sys.stationPos.indices.contains(i) else { return }
        titleAngle += dt * 0.03
        let c = sys.stationPos[i]
        let kind = sys.def.stations[i].kind
        let dist: Double = kind == .ancient ? 4200 : 2300
        let axis = d3(sys.stationAxis[i])
        var side = simd_cross(axis, double3(0, 1, 0))
        if simd_length(side) < 0.1 { side = double3(1, 0, 0) }
        side = simd_normalize(side)
        let up = simd_normalize(simd_cross(side, axis))
        let a = Double(titleAngle)
        let sideOffset: double3 = side * cos(a)
        let upOffset: double3 = up * (sin(a) * 0.4)
        let axisOffset: double3 = axis * 0.55
        let pos: double3 = c + (sideOffset + upOffset + axisOffset) * dist
        let fwd = simd_normalize(f3(c - pos))
        let right = simd_normalize(simd_cross(fwd, float3(0, 1, 0)))
        let target = c + d3(right) * dist * 0.28
        r.camera.position = pos
        r.camera.orientation = simd_quatf.looking(f3(target - pos))
        r.camera.fovY += (0.95 - r.camera.fovY) * damp(2, dt)
        r.cameraVelocity = .zero
    }

    func updateDeathCamera(dt: Float, r: SpaceRenderer) {
        titleAngle += dt * 0.15
        let a = Double(titleAngle)
        let pos = deathPoint + double3(cos(a), 0.3, sin(a)) * 90
        r.camera.position = pos
        r.camera.orientation = simd_quatf.looking(f3(deathPoint - pos))
        r.cameraVelocity = .zero
    }

    // MARK: Scene

    func buildScene(r: SpaceRenderer, sys: StarSystem) {
        let cam = r.camera.position
        let b = r.batch
        b.clear()
        r.sprites.removeAll(keepingCapacity: true)
        var draws: [PlanetDraw] = []
        // Star and bodies.
        if let s = sys.def.star {
            let rel = f3(-cam)
            draws.append(r.starDraw(center: rel, radius: Float(s.radius), color: hex3(s.color)))
            let c = hex3(s.color)
            r.sprites.append(SpriteInstance(posSize: float4(rel, Float(s.radius) * 7), color: float4(c, 1.6),
                                            axis: float4(0, 0, 0, SpriteShape.corona.rawValue)))
        }
        for (i, body) in sys.def.bodies.enumerated() where i < planetTextures.count {
            draws.append(r.planetDraw(body, center: f3(sys.bodyPos[i] - cam), textures: planetTextures[i], time: time))
        }
        for belt in sys.def.belts {
            draws.append(r.beltDraw(belt, center: f3(-cam)))
        }
        r.planets = draws
        // Bodies that can shadow the ship and nearby stations.
        let nearest = sys.def.bodies.indices.sorted {
            simd_length(sys.bodyPos[$0] - cam) - sys.def.bodies[$0].radius < simd_length(sys.bodyPos[$1] - cam) - sys.def.bodies[$1].radius
        }
        r.shadowSpheres = nearest.prefix(2).map { float4(f3(sys.bodyPos[$0] - cam), Float(sys.def.bodies[$0].radius)) }

        // Stations.
        for (i, st) in sys.def.stations.enumerated() {
            let rel = f3(sys.stationPos[i] - cam)
            let dist = simd_length(rel)
            let accent = hex3(st.kind.accent)
            if dist > 25_000 {
                r.sprites.append(SpriteInstance(posSize: float4(rel, dist * 0.0035), color: float4(accent, 1.4),
                                                axis: float4(0, 0, 0, SpriteShape.star.rawValue)))
            }
            if dist > 400_000 { continue }
            let rot = simd_quatf(from: float3(0, 1, 0), to: sys.stationAxis[i])
            if st.kind == .ancient {
                let spin = rot * simd_quatf(angle: time * 0.02, axis: float3(0, 1, 0))
                b.add(meshes.vigie, modelMatrix(rel, spin, 1))
                continue
            }
            b.add(meshes.station, modelMatrix(rel, rot, 1), mode: 1, panel: 0.04)
            let spin = rot * simd_quatf(angle: time * 0.04 + Float(i), axis: float3(0, 1, 0))
            b.add(meshes.stationRing, modelMatrix(rel, spin, 1), mode: 1, panel: 0.05)
            let blink: Float = sin(time * 2.2 + Float(i)) > 0.2 ? 1 : 0.25
            b.addGlow(meshes.stationLights, modelMatrix(rel, rot, 1), color: float4(accent * 2.5, 0), alpha: blink)
        }

        // Gates.
        for (i, g) in sys.def.gates.enumerated() {
            let rel = f3(sys.gatePos[i] - cam)
            let dist = simd_length(rel)
            let locked = isLocked(gate: i, sys: sys)
            let tint = locked ? float3(1.0, 0.3, 0.25) : float3(0.35, 0.8, 1.0)
            if dist > 25_000 {
                r.sprites.append(SpriteInstance(posSize: float4(rel, dist * 0.0035), color: float4(tint, 1.4),
                                                axis: float4(0, 0, 0, SpriteShape.star.rawValue)))
            }
            if dist > 300_000 { continue }
            let rot = simd_quatf(from: float3(0, 0, 1), to: sys.gateAxis[i]) * simd_quatf(angle: time * 0.05, axis: float3(0, 0, 1))
            b.add(meshes.gate, modelMatrix(rel, rot, 1), mode: 1, panel: 0.06)
            b.addGlow(meshes.gateField, modelMatrix(rel, rot, GateGeometry.radius * 0.97), color: float4(tint * 1.3, 0.3),
                      alpha: 0.85, mode: 3)
            _ = g
        }

        // Relic.
        if let p = sys.relicPos {
            let rel = f3(p - cam)
            if simd_length(rel) < 300_000 {
                let rot = simd_quatf(angle: 0.7, axis: simd_normalize(float3(0.3, 1, 0.2))) * simd_quatf(angle: time * 0.01, axis: float3(0, 0, 1))
                b.add(meshes.relic, modelMatrix(rel, rot, 1), mode: 2)
                let pulse = 0.6 + 0.4 * sin(time * 1.3)
                let scanned = save.fragments.contains(sys.index)
                b.addGlow(meshes.relicGlow, modelMatrix(rel, rot, 1),
                          color: float4(scanned ? float3(0.4, 0.5, 0.6) : float3(0.3, 1.0, 0.9) * 2, 0), alpha: scanned ? 0.3 : pulse)
            }
        }

        // Asteroids.
        for a in field.asteroids {
            let rel = f3(a.position - cam)
            let d = simd_length(rel)
            if d > 12_000 + a.radius * 10 { continue }
            let rot = simd_quatf(angle: a.phase + a.spin * time, axis: a.axis)
            let tint: float4 = a.crystal ? float4(0.75, 0.88, 1.05, 0) : float4(1, 1, 1, 0)
            b.add(meshes.asteroids[a.variant % meshes.asteroids.count], modelMatrix(rel, rot, a.radius), tint: tint, mode: 2)
            if a.crystal {
                let tip = rot.act(simd_normalize(a.axis + float3(0, 0.6, 0)))
                b.add(meshes.crystal, modelMatrix(rel + tip * a.radius * 0.75, rot, a.radius * 0.35))
            }
        }

        // Ships.
        let showPlayer = player.alive && docked == nil && hud.overlay != .title && hud.overlay != .station
            && hud.overlay != .ending
        if showPlayer { drawShip(player, r: r, cam: cam) }
        for s in npcs where s.alive { drawShip(s, r: r, cam: cam) }

        // Loot.
        for l in loot {
            let rel = f3(l.position - cam)
            let rot = simd_quatf(angle: l.spin * time, axis: simd_normalize(float3(0.3, 1, 0.5)))
            if l.canister {
                b.add(meshes.canister, modelMatrix(rel, rot, 1.4))
                r.sprites.append(SpriteInstance(posSize: float4(rel, 6), color: float4(1.0, 0.7, 0.3, 1.2),
                                                axis: float4(0, 0, 0, SpriteShape.star.rawValue)))
            } else if l.good == .crystals {
                b.add(meshes.crystal, modelMatrix(rel, rot, 2.2))
                r.sprites.append(SpriteInstance(posSize: float4(rel, 5), color: float4(0.5, 0.9, 1.0, 1.0),
                                                axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
            } else {
                b.add(meshes.ore, modelMatrix(rel, rot, 2.4), mode: 2)
                r.sprites.append(SpriteInstance(posSize: float4(rel, 4), color: float4(1.0, 0.8, 0.5, 0.5),
                                                axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
            }
        }

        // Bolts.
        for bolt in bolts {
            let rel = f3(bolt.position - cam)
            r.sprites.append(SpriteInstance(posSize: float4(rel, 0.7), color: float4(bolt.color, 7),
                                            axis: float4(-bolt.velocity * 0.014, SpriteShape.streak.rawValue)))
        }

        // Missiles: body, flame and a hot core.
        for m in missiles {
            let rel = f3(m.position - cam)
            let speed = simd_length(m.velocity)
            let dir = speed > 1 ? m.velocity / speed : float3(0, 0, -1)
            b.add(meshes.missile, modelMatrix(rel, simd_quatf.looking(dir), 1.4))
            let flame = m.targetsPlayer ? float3(1.0, 0.4, 0.25) : float3(1.0, 0.8, 0.5)
            r.sprites.append(SpriteInstance(posSize: float4(rel - dir * 3.4, 1.1), color: float4(flame, 4),
                                            axis: float4(-dir * 6, SpriteShape.streak.rawValue)))
            r.sprites.append(SpriteInstance(posSize: float4(rel - dir * 3.2, 3.2), color: float4(flame, 1.5),
                                            axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
        }

        // Tumbling debris.
        if !meshes.debris.isEmpty {
            for d in debris {
                let rel = f3(d.position - cam)
                if simd_length(rel) > 20_000 { continue }
                let size = d.scale * min(1, d.life / 0.6)
                b.add(meshes.debris[d.variant % meshes.debris.count], modelMatrix(rel, simd_quatf(angle: d.angle, axis: d.axis), size),
                      tint: float4(0.62, 0.56, 0.52, 0), mode: 1, panel: 0.3)
            }
        }

        // Dying capital ships, burning.
        for w in wrecks {
            let rel = f3(w.position - cam)
            b.add(meshes.leviathan, modelMatrix(rel, w.orientation, 1), tint: float4(0.42, 0.36, 0.33, 0), mode: 1, panel: 0.3)
            for (k, socket) in LeviathanGeometry.turrets.enumerated() {
                let flicker = 0.6 + 0.4 * sin(time * 17 + Float(k) * 2.1)
                r.sprites.append(SpriteInstance(posSize: float4(rel + w.orientation.act(socket), 9 + 4 * flicker),
                                                color: float4(1.0, 0.5, 0.2, 2.2 * flicker),
                                                axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
            }
        }

        drawWorld(r: r, cam: cam)
        particles.appendSprites(to: &r.sprites, camera: cam)
        appendWarpTunnel(r: r)
    }

    func drawShip(_ s: Ship, r: SpaceRenderer, cam: double3) {
        let b = r.batch
        let rel = f3(s.position - cam)
        if simd_length(rel) > 60_000 { return }
        let model = modelMatrix(rel, s.orientation, 1)
        switch s.role {
        case .player:
            let k = currentHull.rawValue
            if meshes.hulls.indices.contains(k) {
                let h = meshes.hulls[k]
                let livery = currentLivery
                b.add(h.bare, model, mode: 1, panel: 0.9)
                b.add(h.main, model, tint: livery.mainTint, mode: 1, panel: 0.9)
                b.add(h.accent, model, tint: livery.accentTint, mode: 1, panel: 0.9)
                b.add(h.glass, model)
            }
        case .pirate:
            b.add(meshes.pirate, model, tint: s.leader ? float4(1.15, 0.9, 0.85, 0) : float4(1, 1, 1, 0), mode: 1, panel: 0.8)
        case .police:
            b.add(meshes.police, model, mode: 1, panel: 0.8)
        case .trader:
            b.add(meshes.trader, model, mode: 1, panel: 0.5)
        case .dreadnought:
            b.add(meshes.leviathan, model, mode: 1, panel: 0.35)
        case .turret:
            b.add(meshes.turret, model, mode: 1, panel: 0.6)
        }
        let power = max(s.engine, 0.15)
        let color = s.flameColor
        let fs = s.flameScale
        // Hulls with three or four nozzles share out the glow, so they shine no brighter than a twin-engine fighter.
        let share = min(1, 2 / Float(max(s.engines.count, 1)))
        for e in s.engines {
            let p = rel + s.orientation.act(e)
            let len = (1.5 + power * 5.5) * fs
            let flame = modelMatrix(p, s.orientation * simd_quatf(angle: .pi / 2, axis: float3(1, 0, 0)), float3(0.9 * fs, len, 0.9 * fs))
            b.addGlow(meshes.flame, flame, color: float4(color * (1.1 + power * 1.3) * (0.5 + 0.5 * share), 0), alpha: 0.9)
            r.sprites.append(SpriteInstance(posSize: float4(p, (1.5 + power * 1.0) * fs), color: float4(color, (1.0 + power * 0.7) * share),
                                            axis: float4(0, 0, 0, SpriteShape.dot.rawValue)))
        }
        if s.role == .dreadnought {
            // The turret-fed shield: a faint film that flares under fire.
            let film: Float = s.invulnerable ? 0.12 + 0.04 * sin(time * 2.3) + s.hitFlash * 0.35 : (s.shield > 0 ? s.hitFlash * 0.2 : 0)
            if film > 0.005 {
                b.addGlow(meshes.bubble, modelMatrix(rel + s.orientation.act(float3(0, 6, -4)), s.orientation, float3(52, 44, 136)),
                          color: float4(0.35, 0.65, 1.0, 0), alpha: film, mode: 4)
            }
        } else if s.hitFlash > 0.02 && s.shield > 0 {
            b.addGlow(meshes.glowBall, modelMatrix(rel, s.orientation, s.radius * 1.3),
                      color: float4(0.3, 0.6, 1.0, 0), alpha: s.hitFlash * 0.35)
        }
    }

    // MARK: Messages

    func showToast(_ title: String, _ subtitle: String? = nil, symbol: String = "info.circle.fill", tone: AstralToast.Tone = .info) {
        let t = AstralToast(title: title.frenchSpacing, subtitle: subtitle?.frenchSpacing, symbol: symbol, tone: tone)
        if toastQueue.last == t || hud.toast == t { return }
        toastQueue.append(t)
    }

    func tickMessages(dt: Float) {
        if toastTimer > 0 {
            toastTimer -= dt
            if toastTimer <= 0 { hud.toast = nil }
        } else if !toastQueue.isEmpty && hud.overlay == .none {
            let t = toastQueue.removeFirst()
            hud.toast = t
            toastTimer = t.tone == .lore ? 9 : (t.subtitle == nil ? 2.8 : 4.5)
        }
    }

    // MARK: Audio

    func updateAudioLevels(dt: Float) {
        let flying = hud.overlay == .none && docked == nil && player.alive
        audio.engine = flying ? min(1.5, player.engine) : 0.05
        audio.cruise = flying && cruiseState == 2 ? min(1, cruiseSpeed / 60_000 + 0.3) : 0
        audio.alarm = flying && player.hull / max(player.maxHull, 1) < 0.25
        // Drums and bass come in under fire, in a fleet battle, and softer during a race.
        let battle = world.event?.kind == .battle
        var combat: Float = 0
        if flying && (hostileNear > 0 || battle) {
            combat = hud.boss != nil ? 1 : 0.8
        } else if flying && world.run != nil {
            combat = 0.5
        }
        audio.combat = combat
        audio.music = hud.overlay == .title || hud.overlay == .station ? 0.9 : (combat > 0 ? 0.3 : 0.6)
    }

    // MARK: Screenshots

    func applyShotPreset() {
        guard let r = renderer, let sys = system else { return }
        let i = ShotMode.index ?? 1
        if i == 4 || i == 5 {
            setUpShotScene(i, r: r, sys: sys)
        } else if i == 6 || i == 7 {
            setUpWorldShot(i, r: r, sys: sys)
        } else if i == 8 || i == 9 {
            setUpHangarShot()
        } else if i == 3 {
            r.camera.position = double3(2_300_000, 380_000, 900_000)
            r.camera.orientation = simd_quatf.looking(f3(-r.camera.position) + float3(0, -20_000, 0))
            r.camera.fovY = 1.0
        } else if i == 2, let b = sys.def.bodies.firstIndex(where: { $0.ring != nil }) {
            let c = sys.bodyPos[b]
            let rad = sys.def.bodies[b].radius
            let pos = c + simd_normalize(double3(-c.x, 0, -c.z)) * rad * 3.2 + double3(0, rad * 0.5, 0)
            r.camera.position = pos
            r.camera.orientation = simd_quatf.looking(f3(c - pos))
            r.camera.fovY = 1.0
        } else {
            updateTitleCamera(dt: 0, r: r, sys: sys)
            if let st = sys.stationPos.first {
                player.position = st + double3(0, 0, 900)
            }
        }
    }
}
