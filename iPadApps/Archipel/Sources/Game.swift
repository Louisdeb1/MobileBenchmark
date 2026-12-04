import MetalKit
import QuartzCore
import SwiftUI
import simd

struct CompassMarker: Identifiable, Equatable {
    var id: String
    var angle: Float        // relative to the camera heading, radians
    var symbol: String
    var color: Color
    var distance: Float
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var subtitle: String?
    var symbol: String
}

struct DialogLine: Identifiable, Equatable {
    let id = UUID()
    var speaker: String
    var text: String
}

enum Overlay: Equatable {
    case none, map, journal, pause, title, settings
}

/// State shown by the SwiftUI interface, refreshed ~12 times per second.
final class HUDState: ObservableObject {
    @Published var loaded = false
    @Published var loadingText = "Génération de l'archipel…"
    @Published var overlay: Overlay = .title
    @Published var stamina: Float = 1
    @Published var maxStamina: Float = 100
    @Published var staminaVisible = false
    @Published var exhausted = false
    @Published var prompt: String?
    @Published var heading: Float = 0
    @Published var markers: [CompassMarker] = []
    @Published var lit = 0
    @Published var shards = 0
    @Published var shrines = 0
    @Published var toast: Toast?
    @Published var dialog: DialogLine?
    @Published var regionTitle: String?
    @Published var clock = ""
    @Published var mode: MoveMode = .ground
    @Published var hasSave = false
    @Published var hideHUD = false
    @Published var mapVersion = 0
    @Published var settingsReturn: Overlay = .pause
    @Published var fps = 0
}

/// Ties together the world, the player, the content and the interface.
final class ArchipelGame {
    let hud = HUDState()
    let input = InputState()
    let sound = SoundScape()

    private(set) var gpu: GPU?
    private(set) var world: WorldData?
    private(set) var renderer: WorldRenderer?
    private(set) var landmarks: Landmarks?
    private var placer: ArchipelPlacer?
    private(set) var player: PlayerController?
    private let orbit = OrbitCamera()
    private var playerRig: CharacterRig?
    private var wildlife: Wildlife?
    private var villagers: Villagers?
    private(set) var fauna: FaunaSystem?
    private var sightTimer: Float = 0
    private(set) var save = SaveData()
    private(set) var fog = FogOfWar()

    // Object meshes.
    private var mLighthouse = 0, mLighthouseFar = 0, mLantern = 0, mBeam = 0, mChest = 0, mLid = 0
    private var mShard = 0, mOrb = 0, mPillar = 0, mBoat = 0, mSails = 0
    private var gliderRigs: [CharacterRig] = []

    // Dynamic state.
    private var lastTime: CFTimeInterval = 0
    private var lastHUD: CFTimeInterval = 0
    private var lastSave: CFTimeInterval = 0
    private var boats: [(position: float3, yaw: Float)] = []
    private var activeBoat: Int?
    private var boatSpeed: Float = 0
    private var chestOpen: [Float] = []
    private var lightAnim: [Float] = []
    private var weatherTimer: Float = 60
    private var weatherTarget = (cloud: Float(0.3), rain: Float(0))
    var timeScale: Float = 1
    var autoWeather = true
    private var toastQueue: [Toast] = []
    private var toastTimer: Float = 0
    private var dialogTimer: Float = 0
    private var regionTimer: Float = 0
    private var currentRegion = ""
    private var frameCount = 0
    private var shotFrames = 0
    private var titleAngle: Float = 0
    private var interaction: Interaction?
    private var footSurface = 0
    var lookSensitivity: Float = 1
    var faunaDensity: Float = 1
    var invertY = false
    var invertX = false
    var infiniteStamina = false
    var fieldOfView: Float = 1.08
    private var fpsFrames = 0
    private var fpsTime: CFTimeInterval = 0

    enum Interaction {
        case lighthouse(Int), shrine(Int), chest(Int), npc(Int), boardBoat(Int), leaveBoat
    }

    // MARK: Loading

    func load() {
        ShotMode.reset()
        hud.hasSave = SaveData.load()?.started ?? false
        DispatchQueue.global(qos: .userInitiated).async {
            guard let gpu = GPU() else { return }
            let seed: UInt32 = 1789
            let world = WorldData(gpu: gpu, params: .archipelago(seed: seed))
            DispatchQueue.main.async { self.hud.loadingText = "Placement des villages et des phares…" }
            let landmarks = Landmarks(world: world, seed: UInt64(seed))
            DispatchQueue.main.async { self.hud.loadingText = "Pousse des forêts…" }
            let kinds = ArchipelAssets.makeKinds(gpu: gpu)
            DispatchQueue.main.async {
                self.finishLoading(gpu: gpu, world: world, landmarks: landmarks, kinds: kinds, seed: seed)
            }
        }
    }

    private func finishLoading(gpu: GPU, world: WorldData, landmarks: Landmarks, kinds: [PropKind], seed: UInt32) {
        self.gpu = gpu
        self.world = world
        self.landmarks = landmarks
        let r = WorldRenderer(gpu: gpu, world: world, terrainStyle: .temperate, waterStyle: .tropical,
                              propKinds: kinds, outputFormat: .bgra8Unorm_srgb)
        let placer = ArchipelPlacer(landmarks: landmarks, seed: seed)
        self.placer = placer
        r.props.placer = placer
        r.env.fireflies = 1
        r.env.pollen = 0.6
        renderer = r

        func make(_ name: String, _ build: (inout MeshBuilder) -> Void) -> Int {
            var b = MeshBuilder()
            build(&b)
            return r.objects.register(GPUMesh(gpu: gpu, builder: b, label: name))
        }
        mLighthouse = make("Lighthouse") { ArchipelAssets.lighthouse(&$0, detail: 1) }
        mLighthouseFar = make("Lighthouse far") { ArchipelAssets.lighthouse(&$0, detail: 0) }
        mLantern = make("Lantern") { ArchipelAssets.lanternGlow(&$0) }
        mBeam = make("Beam") { ArchipelAssets.beam(&$0) }
        mChest = make("Chest") { ArchipelAssets.chest(&$0) }
        mLid = make("Chest lid") { ArchipelAssets.chestLid(&$0) }
        mShard = make("Shard") { ArchipelAssets.shard(&$0) }
        mOrb = make("Orb") { ArchipelAssets.orb(&$0) }
        mPillar = make("Pillar") { ArchipelAssets.pillar(&$0) }
        mBoat = make("Boat") { ArchipelAssets.boat(&$0) }
        mSails = make("Sails") { ArchipelAssets.windmillSails(&$0) }

        gliderRigs = Lore.gliderColors.map { c in
            var look = CharacterLook()
            look.shirt = rgb(0x2E6FA8)
            look.accent = rgb(c.color)
            look.backpack = true
            return CharacterRig(gpu: gpu, batch: r.objects, look: look, withGlider: true)
        }
        playerRig = gliderRigs.first
        wildlife = Wildlife(gpu: gpu, batch: r.objects)
        wildlife?.splash = { [weak self] p in
            self?.renderer?.particles.burst(at: p, count: 14, color: float3(0.8, 0.9, 1.0), speed: 3, size: 0.12, life: 0.8,
                                            gravity: 9, additive: false)
        }
        villagers = Villagers(gpu: gpu, batch: r.objects, villages: landmarks.villages, world: world,
                              lighthouses: landmarks.lighthouses, shrines: landmarks.shrines, ruins: landmarks.ruins)
        let fauna = FaunaSystem(gpu: gpu, batch: r.objects)
        for v in landmarks.villages {
            fauna.populateVillage(center: v.center, seaDirection: v.seaDirection, world: world, seed: UInt64(v.id * 977 + 13))
        }
        fauna.onCall = { [weak self] call, p in
            guard let self, let cam = self.renderer?.camera.position else { return }
            let d = simd_distance(cam, p)
            let reach: Float = call == .whale ? 450 : (call == .howl ? 260 : 90)
            let v = max(0, 1 - d / reach)
            if v > 0.02 { self.sound.animal(call, volume: v * v) }
        }
        fauna.onSighted = { [weak self] id in self?.discoverSpecies(id) }
        fauna.onSplash = { [weak self] p, size in
            self?.renderer?.particles.burst(at: p, count: Int(18 * size) + 6, color: float3(0.85, 0.92, 1.0), speed: 2.5 + size * 2,
                                            size: 0.1 + size * 0.08, life: 0.9, gravity: 9, additive: false)
            if size > 1.5 { self?.sound.splash() }
        }
        fauna.onSpout = { [weak self] p in
            self?.renderer?.particles.burst(at: p, count: 60, color: float3(0.9, 0.95, 1.0), speed: 5, size: 0.35, life: 2.2,
                                            gravity: 2.5, additive: false)
        }
        self.fauna = fauna
        boats = landmarks.villages.compactMap { v -> (position: float3, yaw: Float)? in
            guard let spot = v.boatSpot else { return nil }
            return (position: spot, yaw: atan2(-v.seaDirection.x, -v.seaDirection.y) + .pi / 2)
        }
        chestOpen = Array(repeating: 0, count: landmarks.ruins.count)
        lightAnim = Array(repeating: 0, count: landmarks.lighthouses.count)

        let existing = SaveData.load()
        if ShotMode.isActive {
            startNewGame(resetSave: false)
            hud.overlay = .none
            applyShotPreset(ShotMode.index ?? 1)
        } else if let existing, existing.started {
            apply(save: existing)
            hud.overlay = .title
        } else {
            startNewGame(resetSave: false)
            save.started = false
            hud.overlay = .title
        }
        hud.loaded = true
        let settings = SettingsStore.shared
        settings.onChange = { [weak self] s in self?.apply(settings: s) }
        apply(settings: settings.value)
        sound.start()
        lastTime = CACurrentMediaTime()
    }

    private func apply(save s: SaveData) {
        guard let landmarks else { return }
        save = s
        fog = FogOfWar(data: s.explored)
        let pos = s.position.count == 3 ? float3(s.position[0], s.position[1], s.position[2]) : landmarks.spawn
        player = PlayerController(position: pos, yaw: s.yaw)
        player?.distanceWalked = s.distanceWalked
        player?.distanceGlided = s.distanceGlided
        player?.distanceSwum = s.distanceSwum
        updateMaxStamina()
        player?.stamina = player?.maxStamina ?? 100
        renderer?.env.timeOfDay = s.timeOfDay
        selectGlider(s.gliderColor)
        for i in s.lit where i < lightAnim.count { lightAnim[i] = 1 }
        for i in s.chests where i < chestOpen.count { chestOpen[i] = 1 }
        orbit.yaw = s.yaw + .pi
        hud.mapVersion += 1
    }

    func startNewGame(resetSave: Bool) {
        guard let landmarks else { return }
        var s = SaveData()
        s.position = [landmarks.spawn.x, landmarks.spawn.y, landmarks.spawn.z]
        s.yaw = landmarks.spawnYaw
        s.timeOfDay = 0.29
        s.started = true
        for i in lightAnim.indices { lightAnim[i] = 0 }
        for i in chestOpen.indices { chestOpen[i] = 0 }
        apply(save: s)
        renderer?.env.cloudCover = 0.3
        renderer?.env.rain = 0
        if resetSave { save.store() }
    }

    func continueGame() {
        hud.overlay = .none
        save.started = true
        if save.lit.isEmpty && save.shards.isEmpty && save.playTime < 5 {
            showToast(Toast(title: "Bienvenue dans l'archipel", subtitle: "Rallume les sept phares éteints", symbol: "light.beacon.max"))
            queueTutorial()
        }
    }

    /// Deletes the save file and returns to the title screen with a fresh world state.
    func eraseSave() {
        try? FileManager.default.removeItem(at: SaveData.url)
        startNewGame(resetSave: false)
        save.started = false
        hud.hasSave = false
        hud.overlay = .title
    }

    func newGame() {
        startNewGame(resetSave: true)
        continueGame()
    }

    private func queueTutorial() {
        toastQueue.append(Toast(title: "Se déplacer", subtitle: "Joystick à gauche, glisse à droite pour regarder", symbol: "hand.draw"))
        toastQueue.append(Toast(title: "Planer", subtitle: "Saute puis appuie de nouveau sur Saut en l'air", symbol: "paperplane"))
        toastQueue.append(Toast(title: "Les barques", subtitle: "Embarque au ponton du village pour rejoindre les îles", symbol: "sailboat"))
    }

    private func updateMaxStamina() {
        guard let player else { return }
        player.maxStamina = 100 + Float(save.shards.count / 5) * 10 + Float(save.shrines.count) * 15
    }

    func selectGlider(_ i: Int) {
        guard i < gliderRigs.count, save.gliderColors.contains(i) else { return }
        save.gliderColor = i
        playerRig = gliderRigs[i]
    }

    // MARK: Frame

    func frame(view: MTKView) {
        guard let r = renderer, let world, let landmarks, let player else { return }
        let now = CACurrentMediaTime()
        var dt = Float(now - lastTime)
        lastTime = now
        dt = min(max(dt, 1.0 / 240), 1.0 / 15)
        frameCount += 1
        let f = input.poll()
        let playing = hud.overlay == .none && !ShotMode.isActive
        let paused = hud.overlay == .pause || hud.overlay == .map || hud.overlay == .journal

        if playing {
            if input.consume("map") { hud.overlay = .map; hud.mapVersion += 1 }
            if input.consume("journal") { hud.overlay = .journal }
            if input.consume("pause") { hud.overlay = .pause }
        } else if hud.overlay == .map || hud.overlay == .journal || hud.overlay == .pause {
            if input.consume("pause") || input.consume("map") && hud.overlay == .map { hud.overlay = .none }
        }

        let simDt: Float = paused ? 0 : dt
        if !paused { save.playTime += Double(dt) }

        // Time of day: 24 game hours in 24 minutes (nights a little faster).
        if !ShotMode.isActive && hud.overlay != .title {
            let night = r.skyState.night
            r.env.timeOfDay += simDt / 1440 * timeScale * (1 + night * 0.6)
            if r.env.timeOfDay >= 1 { r.env.timeOfDay -= 1 }
        }
        if autoWeather && !ShotMode.isActive { updateWeather(simDt, r: r) }

        if hud.overlay == .title {
            // Slow cinematic orbit around the spawn village.
            titleAngle += dt * 0.03
            let c = landmarks.villages.first?.center ?? player.position
            var cam = r.camera
            cam.position = c + float3(cos(titleAngle) * 140, 55, sin(titleAngle) * 140)
            cam.position.y = max(cam.position.y, world.height(x: cam.position.x, z: cam.position.z) + 30)
            cam.look(at: c + float3(0, 8, 0))
            r.camera = cam
            r.playerPosition = player.position
        } else if !ShotMode.isActive {
            if playing {
                updatePlayer(dt: simDt, frame: f, r: r, world: world, landmarks: landmarks, player: player)
            } else {
                // Keep the camera alive under menus.
                var cam = r.camera
                orbit.update(dt: dt, look: .zero, zoom: 0, target: player.position, mode: player.mode, world: world, camera: &cam)
                r.camera = cam
            }
        }

        // World simulation.
        wildlife?.update(dt: simDt, player: player.position, world: world, time: r.time, night: r.skyState.night, rain: r.env.rain)
        villagers?.update(dt: simDt, player: player.position, villages: landmarks.villages, world: world, props: r.props,
                          timeOfDay: r.env.timeOfDay, rain: r.env.rain)
        fauna?.density = faunaDensity
        fauna?.update(dt: simDt, player: player.position, playerRunning: player.speedXZ > 6, camera: r.camera.position,
                      cameraForward: r.camera.forward, world: world, time: r.time, timeOfDay: r.env.timeOfDay, night: r.skyState.night)
        sightTimer -= simDt
        if sightTimer <= 0, let wildlife {
            sightTimer = 1
            for id in wildlife.sightings(near: player.position) { discoverSpecies(id) }
            if r.env.fireflies > 0 && r.skyState.night > 0.5 && r.env.rain < 0.3 { discoverSpecies("firefly") }
        }
        for i in chestOpen.indices where save.chests.contains(i) { chestOpen[i] = min(1, chestOpen[i] + simDt * 1.5) }
        for i in lightAnim.indices where save.lit.contains(i) { lightAnim[i] = min(1, lightAnim[i] + simDt * 0.5) }
        emitAmbientParticles(r: r, landmarks: landmarks, dt: simDt)

        if infiniteStamina, let p = self.player {
            p.stamina = p.maxStamina
            p.exhausted = false
        }
        orbit.autoRecenter = SettingsStore.shared.value.autoCamera
        r.camera.fovY = fieldOfView
        fpsFrames += 1
        if now - fpsTime > 1 {
            hud.fps = Int(Double(fpsFrames) / (now - fpsTime))
            fpsFrames = 0
            fpsTime = now
        }
        r.update(dt: paused ? 0.0001 : dt)
        buildObjects(r: r, landmarks: landmarks, player: player, world: world)
        r.render(in: view)
        input.endFrame()

        updateAudio(r: r, world: world, player: player)
        if now - lastHUD > 1.0 / 12 {
            lastHUD = now
            publishHUD(dt: Float(now - lastHUD), r: r, landmarks: landmarks, player: player)
        }
        tickMessages(dt)
        if now - lastSave > 30 && hud.overlay == .none && !ShotMode.isActive {
            lastSave = now
            storeSave()
        }
        if ShotMode.isActive {
            shotFrames += 1
            if shotFrames > 240 && r.props.isIdle { ShotMode.markReady() }
        }
    }

    private func updateWeather(_ dt: Float, r: WorldRenderer) {
        weatherTimer -= dt
        if weatherTimer <= 0 {
            weatherTimer = Float.random(in: 180...420)
            let roll = Float.random(in: 0...1)
            if roll < 0.45 { weatherTarget = (0.2, 0) }
            else if roll < 0.7 { weatherTarget = (0.5, 0) }
            else if roll < 0.85 { weatherTarget = (0.75, 0) }
            else { weatherTarget = (0.85, Float.random(in: 0.5...1)) }
        }
        let k = damp(0.02, dt)
        r.env.cloudCover += (weatherTarget.cloud - r.env.cloudCover) * k
        r.env.rain += (weatherTarget.rain - r.env.rain) * k
        r.env.windStrength = 0.8 + r.env.cloudCover * 0.8 + r.env.rain * 0.8
    }

    private func updatePlayer(dt: Float, frame f: InputState.Frame, r: WorldRenderer, world: WorldData, landmarks: Landmarks, player: PlayerController) {
        var look = f.look * lookSensitivity
        if invertY { look.y = -look.y }
        if invertX { look.x = -look.x }
        // Camera-relative movement.
        let cam = r.camera
        let fwd = cam.flatForward, right = cam.right
        let move3 = right * f.move.x + fwd * f.move.y
        var pin = PlayerInput()
        pin.move = float2(move3.x, move3.z)
        pin.run = input.isHeld("run")
        pin.jumpPressed = input.consume("jump")
        let interactPressed = input.consume("interact")

        if player.mode == .boat, let b = activeBoat {
            updateBoat(dt: dt, index: b, input: pin, world: world, player: player)
        } else {
            let wasMode = player.mode
            player.update(dt: dt, input: pin, world: world, props: r.props, platforms: landmarks.platforms) { [weak self] p in
                self?.landmarkCollisions(p) ?? p
            }
            if player.mode == .glide && wasMode != .glide { sound.whoosh() }
            if player.mode == .swim && wasMode != .swim && wasMode != .boat {
                sound.splash()
                r.particles.burst(at: player.position + float3(0, 1, 0), count: 24, color: float3(0.85, 0.92, 1), speed: 4, size: 0.12,
                                  life: 0.9, gravity: 9, additive: false)
            }
            if player.footstep {
                let h = player.position.y
                let surface: Int = landmarks.platforms.contains(where: { $0.contains(player.position) }) ? 2
                    : (h < 3 ? 1 : (world.slope(x: player.position.x, z: player.position.z) > 0.45 ? 2 : 0))
                sound.footstep(surface: surface)
            }
            if player.landedImpact > 0.3 {
                r.particles.burst(at: player.position + float3(0, 0.1, 0), count: 10, color: float3(0.6, 0.55, 0.45) * 0.6,
                                  speed: 2, size: 0.15, life: 0.7, gravity: 1, additive: false)
            }
        }
        var c = r.camera
        let moving = player.speedXZ > 1 && player.mode != .climb
        orbit.update(dt: dt, look: look, zoom: f.zoom, target: player.position, mode: player.mode, world: world, camera: &c,
                     follow: moving ? player.yaw : nil)
        r.camera = c
        r.playerPosition = player.position

        // Fog of war.
        if frameCount % 10 == 0 {
            let radius: Float = 140 + max(0, player.position.y) * 0.6
            if fog.reveal(x: player.position.x, z: player.position.z, radius: radius, worldSize: world.size) && frameCount % 120 == 0 {
                hud.mapVersion += 1
            }
        }
        // Discoveries.
        if frameCount % 15 == 0 { checkDiscoveries(landmarks: landmarks, player: player) }

        // Shards are collected by touching them.
        for s in landmarks.shards where !save.shards.contains(s.id) {
            if simd_distance(s.position, player.position + float3(0, 1, 0)) < 1.7 {
                collectShard(s, r: r)
            }
        }
        interaction = findInteraction(landmarks: landmarks, player: player)
        if interactPressed, let it = interaction { perform(it, r: r, landmarks: landmarks, player: player) }
    }

    private func landmarkCollisions(_ p: float3) -> float3 {
        guard let landmarks else { return p }
        var q = p
        for lh in landmarks.lighthouses {
            let d = q.xz - lh.position.xz
            let len = simd_length(d)
            if len < 3.0 + 0.35 && q.y < lh.position.y + 27 {
                let n = len > 1e-3 ? d / len : float2(1, 0)
                let r = lh.position.xz + n * 3.35
                q.x = r.x
                q.z = r.y
            }
            // Keeper's cottage (box 4.5 x 4, offset 5.5 m on local +X).
            let c = cos(lh.yaw), s = sin(lh.yaw)
            let center = lh.position.xz + float2(c * 5.5, -s * 5.5)
            let rel = q.xz - center
            var lx = c * rel.x - s * rel.y
            var lz = s * rel.x + c * rel.y
            let ex: Float = 2.25 + 0.35, ez: Float = 2.0 + 0.35
            if abs(lx) < ex && abs(lz) < ez && q.y < lh.position.y + 4.5 {
                if ex - abs(lx) < ez - abs(lz) { lx = lx < 0 ? -ex : ex } else { lz = lz < 0 ? -ez : ez }
                q.x = center.x + c * lx + s * lz
                q.z = center.y - s * lx + c * lz
            }
        }
        return q
    }

    private func updateBoat(dt: Float, index b: Int, input: PlayerInput, world: WorldData, player: PlayerController) {
        guard let r = renderer else { return }
        var boat = boats[b]
        // Stick forward = sail along the camera; the boat turns towards the stick direction.
        let moveLen = min(simd_length(input.move), 1)
        if moveLen > 0.1 {
            let dir = input.move / max(simd_length(input.move), 1e-4)
            let target = atan2(-dir.x, -dir.y)
            boat.yaw += clampf(angleDelta(boat.yaw, target), -1, 1) * 1.1 * dt
        }
        let windDir = r.env.windDirection
        let fwd = float2(-sin(boat.yaw), -cos(boat.yaw))
        let windBoost = 0.75 + 0.35 * simd_dot(fwd, windDir)
        let targetSpeed = moveLen * (input.run ? 14 : 9) * windBoost
        boatSpeed += (targetSpeed - boatSpeed) * damp(0.8, dt)
        var next = boat.position.xz + fwd * boatSpeed * dt
        // Run aground: stop at shallow water.
        if world.height(x: next.x, z: next.y) > -0.6 {
            boatSpeed *= 0.2
            next = boat.position.xz
        }
        next.x = clampf(next.x, 30, world.size - 30)
        next.y = clampf(next.y, 30, world.size - 30)
        let moved = simd_distance(next, boat.position.xz)
        save.distanceSailed += moved
        boat.position = float3(next.x, 0, next.y)
        boats[b] = boat
        player.position = boat.position + float3(0, 0.55, 0) + float3(fwd.x, 0, fwd.y) * 0.9
        player.yaw = boat.yaw
        if boatSpeed > 3 && frameCount % 3 == 0 {
            let side = float2(-fwd.y, fwd.x)
            for s in [-1, 1] as [Float] {
                let p = boat.position + float3(fwd.x * 2.8 + side.x * s * 0.8, 0.2, fwd.y * 2.8 + side.y * s * 0.8)
                r.particles.emit(position: p, velocity: float3(side.x * s * 1.5, 1.2, side.y * s * 1.5), life: 0.8, size: 0.12,
                                 sizeEnd: 0.4, color: float4(0.5, 0.55, 0.6, 0.6), gravity: 4, drag: 1)
            }
        }
    }

    private func checkDiscoveries(landmarks: Landmarks, player: PlayerController) {
        let p = player.position
        var region = ""
        for v in landmarks.villages where simd_distance(v.center.xz, p.xz) < 90 {
            region = v.name
            if !save.discoveredVillages.contains(v.id) {
                save.discoveredVillages.insert(v.id)
                hud.mapVersion += 1
            }
        }
        for ruin in landmarks.ruins where simd_distance(ruin.center.xz, p.xz) < 45 {
            region = ruin.name
            if !save.discoveredRuins.contains(ruin.id) {
                save.discoveredRuins.insert(ruin.id)
                hud.mapVersion += 1
            }
        }
        for lh in landmarks.lighthouses where simd_distance(lh.position.xz, p.xz) < 60 {
            region = lh.name
        }
        if region != currentRegion {
            currentRegion = region
            if !region.isEmpty {
                hud.regionTitle = region
                regionTimer = 4
            }
        }
    }

    private func findInteraction(landmarks: Landmarks, player: PlayerController) -> Interaction? {
        let p = player.position
        if player.mode == .boat {
            if let b = activeBoat {
                let bp = boats[b].position
                for i in 0..<16 {
                    let a = Float(i) / 16 * 2 * .pi
                    if let world, world.height(x: bp.x + cos(a) * 7, z: bp.z + sin(a) * 7) > 0.3 { return .leaveBoat }
                }
                // Next to a dock.
                for pl in landmarks.platforms where pl.contains(bp, margin: 5) { return .leaveBoat }
            }
            return nil
        }
        for lh in landmarks.lighthouses where !save.lit.contains(lh.id) {
            if simd_distance(lh.doorPosition.xz, p.xz) < 4.5 && abs(p.y - lh.position.y) < 6 { return .lighthouse(lh.id) }
        }
        for s in landmarks.shrines where !save.shrines.contains(s.id) {
            if simd_distance(s.position.xz, p.xz) < 3.8 && abs(p.y - s.position.y) < 4 { return .shrine(s.id) }
        }
        for ruin in landmarks.ruins where !save.chests.contains(ruin.id) {
            if simd_distance(ruin.center.xz, p.xz) < 2.6 && abs(p.y - ruin.center.y) < 3 { return .chest(ruin.id) }
        }
        if let n = villagers?.nearest(to: p, within: 2.8) { return .npc(n) }
        for (i, b) in boats.enumerated() where simd_distance(b.position.xz, p.xz) < 4.5 {
            return .boardBoat(i)
        }
        return nil
    }

    private func promptText(_ it: Interaction?) -> String? {
        guard let it else { return nil }
        switch it {
        case .lighthouse: return "Rallumer le phare"
        case .shrine: return "Éveiller le sanctuaire"
        case .chest: return "Ouvrir le coffre"
        case .npc(let i):
            guard let n = villagers?.npcs[i] else { return "Parler" }
            return "Parler à \(n.name)"
        case .boardBoat: return "Embarquer"
        case .leaveBoat: return "Débarquer"
        }
    }

    private func perform(_ it: Interaction, r: WorldRenderer, landmarks: Landmarks, player: PlayerController) {
        switch it {
        case .lighthouse(let i):
            save.lit.insert(i)
            let lh = landmarks.lighthouses[i]
            sound.bigChord()
            r.particles.burst(at: lh.lanternPosition, count: 120, color: float3(6, 4, 1.5), speed: 7, size: 0.18, life: 2.4, gravity: 2)
            fog.reveal(x: lh.position.x, z: lh.position.z, radius: 1400, worldSize: world?.size ?? 10240)
            hud.mapVersion += 1
            let count = save.lit.count
            showToast(Toast(title: "\(lh.name) rallumé", subtitle: count < 7 ? "\(count) phare\(count > 1 ? "s" : "") sur 7 · voyage rapide débloqué" : "Les sept phares veillent de nouveau !", symbol: "light.beacon.max.fill"))
            if count == 7 {
                toastQueue.append(Toast(title: "Les sept phares brillent", subtitle: "Leurs faisceaux se croisent au-dessus de la mer. Le bestiaire, lui, attend encore ses dernières pages.", symbol: "sparkles"))
                r.sky.starBrightness = 1.6
            }
            storeSave()
        case .shrine(let i):
            save.shrines.insert(i)
            let s = landmarks.shrines[i]
            sound.shrineSound()
            r.particles.burst(at: s.position + float3(0, 2.6, 0), count: 80, color: float3(1.5, 3.5, 5), speed: 5, size: 0.12, life: 2, gravity: -0.5)
            updateMaxStamina()
            player.stamina = player.maxStamina
            // Reveal shards nearby.
            var revealed = 0
            for sh in landmarks.shards where !save.shards.contains(sh.id) && simd_distance(sh.position.xz, s.position.xz) < 1300 {
                save.revealedShards.insert(sh.id)
                revealed += 1
            }
            hud.mapVersion += 1
            showToast(Toast(title: "Sanctuaire éveillé", subtitle: "Endurance augmentée" + (revealed > 0 ? " · \(revealed) éclat\(revealed > 1 ? "s" : "") révélé\(revealed > 1 ? "s" : "") sur la carte" : ""), symbol: "sparkle"))
            storeSave()
        case .chest(let i):
            save.chests.insert(i)
            sound.open()
            let ruin = landmarks.ruins[i]
            r.particles.burst(at: ruin.center + float3(0, 0.8, 0), count: 50, color: float3(4, 3, 1), speed: 3, size: 0.08, life: 1.5, gravity: 1)
            openChestReward(index: i, landmarks: landmarks)
            storeSave()
        case .npc(let i):
            guard let v = villagers else { return }
            let npc = v.talk(i)
            let village = landmarks.villages[npc.village]
            let text: String
            if npc.elder {
                let unlit = landmarks.lighthouses.filter { !save.lit.contains($0.id) }
                    .min { simd_distance($0.position.xz, village.center.xz) < simd_distance($1.position.xz, village.center.xz) }
                text = Lore.elderLine(lighthouse: unlit?.name, direction: unlit.map { Lore.direction(from: village.center.xz, to: $0.position.xz) })
            } else {
                text = v.line(of: npc, context: talkContext(village: village, landmarks: landmarks))
            }
            hud.dialog = DialogLine(speaker: v.speaker(of: npc, villageName: village.name), text: text)
            dialogTimer = 6
            sound.click()
        case .boardBoat(let b):
            activeBoat = b
            player.mode = .boat
            boatSpeed = 0
            sound.splash()
            showToast(Toast(title: "À la barre", subtitle: "Oriente le joystick pour naviguer, maintiens Course pour hisser la voile", symbol: "sailboat.fill"))
        case .leaveBoat:
            guard let b = activeBoat, let world else { return }
            let bp = boats[b].position
            var best: float3?
            for pl in landmarks.platforms where pl.contains(bp, margin: 5) {
                best = pl.center
            }
            if best == nil {
                for rr in stride(from: Float(3), through: 12, by: 1) {
                    for i in 0..<24 {
                        let a = Float(i) / 24 * 2 * .pi
                        let q = bp.xz + float2(cos(a), sin(a)) * rr
                        let h = world.height(x: q.x, z: q.y)
                        if h > 0.3 { best = float3(q.x, h, q.y); break }
                    }
                    if best != nil { break }
                }
            }
            if let best {
                player.position = best + float3(0, 0.1, 0)
                player.mode = .ground
                player.velocity = .zero
                activeBoat = nil
                boatSpeed = 0
            }
        }
    }

    private func openChestReward(index i: Int, landmarks: Landmarks) {
        // Rewards: lore pages, glider canvases and shard maps, in a fixed order.
        let order: [Int] = [0, 100, 1, 200, 2, 101, 3, 200, 4, 102, 5, 200, 6, 200]
        let reward = order[i % order.count]
        if reward < 100 {
            if !save.lore.contains(reward) { save.lore.append(reward) }
            showToast(Toast(title: "Page de carnet trouvée", subtitle: "« \(Lore.pages[reward].title) » · à lire dans le journal", symbol: "book.closed.fill"))
        } else if reward < 200 {
            let c = reward - 99
            if !save.gliderColors.contains(c) { save.gliderColors.append(c) }
            selectGlider(c)
            showToast(Toast(title: "Nouvelle toile de planeur", subtitle: Lore.gliderColors[c].name, symbol: "paperplane.fill"))
        } else {
            let center = landmarks.ruins[i].center.xz
            let near = landmarks.shards.filter { !save.shards.contains($0.id) && !save.revealedShards.contains($0.id) }
                .sorted { simd_distance($0.position.xz, center) < simd_distance($1.position.xz, center) }.prefix(3)
            for s in near { save.revealedShards.insert(s.id) }
            hud.mapVersion += 1
            showToast(Toast(title: "Carte au trésor", subtitle: "\(near.count) éclats d'étoile marqués sur la carte", symbol: "map.fill"))
        }
    }

    private func collectShard(_ s: Shard, r: WorldRenderer) {
        save.shards.insert(s.id)
        save.revealedShards.remove(s.id)
        sound.chime()
        r.particles.burst(at: s.position, count: 60, color: float3(1.5, 3.5, 5), speed: 4, size: 0.08, life: 1.4, gravity: -1)
        let n = save.shards.count
        let before = player?.maxStamina ?? 0
        updateMaxStamina()
        let bonus = (player?.maxStamina ?? 0) > before
        showToast(Toast(title: "Éclat d'étoile", subtitle: "\(n) sur \(landmarks?.shards.count ?? 50)" + (bonus ? " · endurance augmentée" : ""), symbol: "star.fill"))
        hud.mapVersion += 1
    }

    func travel(toLighthouse i: Int) {
        guard let landmarks, let player, save.lit.contains(i), let world else { return }
        let lh = landmarks.lighthouses[i]
        var p = lh.doorPosition + float3(-sin(lh.yaw), 0, -cos(lh.yaw)) * 3
        p.y = world.height(x: p.x, z: p.z)
        player.position = p
        player.velocity = .zero
        player.mode = .ground
        activeBoat = nil
        orbit.yaw = lh.yaw
        wildlife?.reset()
        hud.overlay = .none
        renderer?.postUniforms.fade = 1
        fadeIn = 1
    }

    private var fadeIn: Float = 0

    // MARK: Objects

    private func buildObjects(r: WorldRenderer, landmarks: Landmarks, player: PlayerController, world: WorldData) {
        let batch = r.objects
        batch.clear()
        let cam = r.camera.position
        let frustum = r.frustum
        let t = r.time
        let night = r.skyState.night

        if fadeIn > 0 {
            fadeIn = max(0, fadeIn - 0.02)
            r.postUniforms.fade = fadeIn
        }

        // Player.
        if hud.overlay != .title || ShotMode.isActive, let rig = playerRig {
            var p = player.position
            if player.mode == .swim { p.y -= 0.0 }
            rig.draw(batch, position: p, yaw: player.yaw, pose: player.pose, phase: player.phase, time: t, lean: player.lean)
        }

        // Lighthouses (visible from very far away).
        for lh in landmarks.lighthouses {
            let d = simd_distance(lh.position, cam)
            let center = lh.position + float3(0, 14, 0)
            guard d < 9500, frustum.intersects(center: center, radius: 20) else { continue }
            let model = float4x4(translation: lh.position) * .rotationY(lh.yaw)
            batch.add(d < 900 ? mLighthouse : mLighthouseFar, model)
            let lit = lightAnim[lh.id]
            if lit > 0 {
                let flicker = 0.9 + 0.1 * sin(t * 9 + Float(lh.id)) * sin(t * 13.7)
                let intensity = (3 + night * 22) * lit * flicker
                batch.addGlow(mLantern, float4x4(translation: lh.lanternPosition) * float4x4(uniformScale: 1 + night * 0.4),
                              color: float4(intensity, intensity * 0.75, intensity * 0.4, 0))
                if night > 0.05 {
                    let beamI = night * 0.5 * lit
                    for k in 0..<2 {
                        let m = float4x4(translation: lh.lanternPosition) * .rotationY(t * 0.6 + Float(k) * .pi) * .rotationX(0.04)
                        batch.addGlow(mBeam, m, color: float4(beamI, beamI * 0.85, beamI * 0.6, 0))
                    }
                }
            }
        }
        // Shrines' orbs and pillars.
        for s in landmarks.shrines {
            let d = simd_distance(s.position, cam)
            guard d < 2200 else { continue }
            let active = save.shrines.contains(s.id)
            let orbPos = s.position + float3(0, 2.6 + sin(t * 1.5 + Float(s.id)) * 0.15, 0)
            if frustum.intersects(center: orbPos, radius: 2) && d < 600 {
                let c: float4 = active ? float4(5, 3.5, 1.2, 0) : float4(1.5, 4, 6, 0)
                batch.addGlow(mOrb, float4x4(translation: orbPos) * .rotationY(t), color: c)
            }
            if !active && d > 40 && frustum.intersects(center: s.position + float3(0, 30, 0), radius: 32) {
                let a = smoothstepf(40, 120, d) * (0.3 + night * 0.7)
                batch.addGlow(mPillar, float4x4(translation: s.position + float3(0, 2, 0)) * float4x4(scale: float3(1.5, 1.5, 1.5)),
                              color: float4(0.3 * a, 0.8 * a, 1.2 * a, 0))
            }
        }
        // Star shards.
        for s in landmarks.shards where !save.shards.contains(s.id) {
            let d = simd_distance(s.position, cam)
            guard d < 700 else { continue }
            let p = s.position + float3(0, sin(t * 2 + Float(s.id)) * 0.15, 0)
            if frustum.intersects(center: p, radius: 1) {
                batch.addGlow(mShard, float4x4(translation: p) * .rotationY(t * 1.6) * .rotationZ(0.3), color: float4(1.5, 3.2, 4.5, 0))
            }
            if d > 25 && frustum.intersects(center: p + float3(0, 30, 0), radius: 31) {
                let a = smoothstepf(25, 80, d) * (0.15 + night * 0.4) * (1 - smoothstepf(450, 700, d))
                batch.addGlow(mPillar, float4x4(translation: p), color: float4(0.4 * a, 0.9 * a, 1.2 * a, 0))
            }
        }
        // Chests.
        for ruin in landmarks.ruins {
            guard simd_distance(ruin.center, cam) < 250, frustum.intersects(center: ruin.center, radius: 2) else { continue }
            let base = float4x4(translation: ruin.center + float3(0, -0.05, 0)) * .rotationY(ruin.chestYaw)
            batch.add(mChest, base)
            let open = chestOpen[ruin.id]
            let lid = base * float4x4(translation: float3(0, 0.6, 0.33)) * .rotationX(open * 1.9)
            batch.add(mLid, lid)
            if !save.chests.contains(ruin.id) && night > 0.3 {
                batch.addGlow(mShard, base * float4x4(translation: float3(0, 1.2, 0)) * float4x4(uniformScale: 0.4),
                              color: float4(3, 2.2, 0.8, 0))
            }
        }
        // Boats.
        for (i, b) in boats.enumerated() {
            guard simd_distance(b.position, cam) < 700, frustum.intersects(center: b.position + float3(0, 3, 0), radius: 5) else { continue }
            let bob = sin(t * 1.3 + Float(i)) * 0.08
            let roll = sin(t * 0.9 + Float(i) * 2) * 0.05 + (activeBoat == i ? -boatSpeed * 0.004 : 0)
            let m = float4x4(translation: b.position + float3(0, 0.05 + bob, 0)) * .rotationY(b.yaw) * .rotationZ(roll)
            batch.add(mBoat, m)
        }
        // Windmill sails.
        for v in landmarks.villages {
            guard let hub = v.windmillHub, simd_distance(hub, cam) < 900, frustum.intersects(center: hub, radius: 8) else { continue }
            let m = float4x4(translation: hub) * .rotationY(v.windmillYaw) * .rotationZ(t * 0.5 * r.env.windStrength)
            batch.add(mSails, m)
        }
        wildlife?.draw(batch, frustum: frustum, camera: cam)
        villagers?.draw(batch, frustum: frustum, camera: cam, time: t, night: r.skyState.night)
        fauna?.draw(batch, frustum: frustum, camera: cam, time: t)
    }

    private var emberTimer: Float = 0

    private func emitAmbientParticles(r: WorldRenderer, landmarks: Landmarks, dt: Float) {
        guard dt > 0 else { return }
        emberTimer -= dt
        if emberTimer <= 0 {
            emberTimer = 0.08
            for lh in landmarks.lighthouses where save.lit.contains(lh.id) && simd_distance(lh.position, r.camera.position) < 300 {
                r.particles.embers(at: lh.lanternPosition + float3(0, -0.6, 0), intensity: 0.6)
            }
            // Chimney smoke in villages.
            for v in landmarks.villages where simd_distance(v.center, r.camera.position) < 500 {
                for (k, h) in v.houses.enumerated() where k % 3 == 0 {
                    if Float.random(in: 0...1) < 0.3 {
                        r.particles.smoke(at: h + float3(0, 7, 0), color: float3(0.75, 0.75, 0.78), size: 0.5, life: 5)
                    }
                }
            }
        }
    }

    // MARK: Audio & HUD

    private func updateAudio(r: WorldRenderer, world: WorldData, player: PlayerController) {
        let p = player.position
        let altitude = max(0, r.camera.position.y - world.height(x: r.camera.position.x, z: r.camera.position.z))
        var coast: Float = 0
        if frameCount % 20 == 0 {
            for i in 0..<8 {
                let a = Float(i) / 8 * 2 * .pi
                if world.height(x: p.x + cos(a) * 50, z: p.z + sin(a) * 50) < 0 { coast += 1 / 8 }
            }
            sound.waves = min(coast * 1.4, 1) * (player.mode == .swim || player.mode == .boat ? 1 : 0.8)
        }
        let night = r.skyState.night
        sound.wind = clampf(0.12 + altitude / 200 + (player.mode == .glide ? 0.5 : 0) + r.env.windStrength * 0.1, 0, 1)
        sound.rain = r.env.rain
        let b = world.biome(x: p.x, z: p.z)
        sound.birds = (1 - night) * (1 - r.env.rain) * (0.3 + b.z * 0.7) * (p.y > 1 ? 1 : 0.2)
        sound.crickets = night * (1 - r.env.rain) * (p.y > 1 ? 1 : 0)
        sound.music = hud.overlay == .title ? 0.8 : 0.45 * (1 - r.env.rain * 0.5)
    }

    private func publishHUD(dt: Float, r: WorldRenderer, landmarks: Landmarks, player: PlayerController) {
        let frac = player.stamina / player.maxStamina
        if abs(hud.stamina - frac) > 0.005 { hud.stamina = frac }
        if hud.maxStamina != player.maxStamina { hud.maxStamina = player.maxStamina }
        let visible = frac < 0.995 || player.mode == .glide || player.mode == .climb
        if hud.staminaVisible != visible { hud.staminaVisible = visible }
        if hud.exhausted != player.exhausted { hud.exhausted = player.exhausted }
        let prompt = hud.overlay == .none ? promptText(interaction) : nil
        if hud.prompt != prompt { hud.prompt = prompt }
        if hud.mode != player.mode { hud.mode = player.mode }
        if hud.lit != save.lit.count { hud.lit = save.lit.count }
        if hud.shards != save.shards.count { hud.shards = save.shards.count }
        if hud.shrines != save.shrines.count { hud.shrines = save.shrines.count }
        let cam = r.camera
        let heading = atan2(cam.flatForward.x, -cam.flatForward.z)
        hud.heading = heading
        var markers: [CompassMarker] = []
        func add(_ id: String, _ p: float3, _ symbol: String, _ color: Color) {
            let d = p.xz - cam.position.xz
            let bearing = atan2(d.x, -d.y)
            let rel = angleDelta(heading, bearing)
            if abs(rel) < 1.4 { markers.append(CompassMarker(id: id, angle: rel, symbol: symbol, color: color, distance: simd_length(d))) }
        }
        for lh in landmarks.lighthouses {
            let known = save.lit.contains(lh.id) || fog.value(x: lh.position.x, z: lh.position.z, worldSize: world?.size ?? 1) > 0.3
                || simd_distance(lh.position.xz, player.position.xz) < 2500
            if known { add("lh\(lh.id)", lh.position, save.lit.contains(lh.id) ? "light.beacon.max.fill" : "light.beacon.min", save.lit.contains(lh.id) ? .yellow : .white) }
        }
        for v in landmarks.villages where save.discoveredVillages.contains(v.id) {
            add("v\(v.id)", v.center, "house.fill", .orange)
        }
        for s in landmarks.shrines where !save.shrines.contains(s.id) && simd_distance(s.position.xz, player.position.xz) < 900 {
            add("s\(s.id)", s.position, "sparkle", .cyan)
        }
        for s in landmarks.shards where save.revealedShards.contains(s.id) {
            add("sh\(s.id)", s.position, "star.fill", .cyan)
        }
        if let pin = save.pin, pin.count == 3 {
            add("pin", float3(pin[0], pin[1], pin[2]), "mappin", .red)
        }
        if hud.markers != markers { hud.markers = markers }
        let hours = Int(r.env.timeOfDay * 24), minutes = Int((r.env.timeOfDay * 24 - Float(hours)) * 60)
        let clock = String(format: "%02dh%02d", hours, minutes / 10 * 10)
        if hud.clock != clock { hud.clock = clock }
    }

    /// What a villager can talk about right now: weather, hour, nearby lighthouses.
    private func talkContext(village: Village, landmarks: Landmarks) -> TalkContext {
        var c = TalkContext(village: village.name)
        if let r = renderer {
            let t = r.env.timeOfDay
            c.raining = r.env.rain > 0.3
            c.night = t < 0.23 || t > 0.85
            c.dawn = t >= 0.23 && t < 0.32
        }
        c.litCount = save.lit.count
        c.totalLighthouses = landmarks.lighthouses.count
        let here = village.center.xz
        if let nearest = landmarks.lighthouses.min(by: { simd_distance($0.position.xz, here) < simd_distance($1.position.xz, here) }) {
            c.nearestLighthouse = nearest.name
            c.nearestLit = save.lit.contains(nearest.id)
        }
        if let dark = landmarks.lighthouses.filter({ !save.lit.contains($0.id) })
            .min(by: { simd_distance($0.position.xz, here) < simd_distance($1.position.xz, here) }) {
            c.darkLighthouse = (name: dark.name, direction: Lore.direction(from: here, to: dark.position.xz))
        }
        return c
    }

    func showToast(_ t: Toast) {
        if hud.toast == nil {
            hud.toast = t
            toastTimer = 4
        } else {
            toastQueue.append(t)
        }
    }

    private func tickMessages(_ dt: Float) {
        if hud.toast != nil {
            toastTimer -= dt
            if toastTimer <= 0 { hud.toast = nil; toastTimer = 0.4 }
        } else if !toastQueue.isEmpty && hud.overlay == .none {
            toastTimer -= dt
            if toastTimer <= 0 {
                hud.toast = toastQueue.removeFirst()
                toastTimer = 4
            }
        }
        if hud.dialog != nil {
            dialogTimer -= dt
            if dialogTimer <= 0 { hud.dialog = nil }
        }
        if hud.regionTitle != nil {
            regionTimer -= dt
            if regionTimer <= 0 { hud.regionTitle = nil }
        }
    }

    // MARK: Save

    /// Records a species in the bestiary the first time it is seen.
    func discoverSpecies(_ id: String) {
        guard !ShotMode.isActive, hud.overlay != .title, save.started else { return }
        var list = save.bestiary ?? []
        guard !list.contains(id), Bestiary.entries.contains(where: { $0.id == id }) else { return }
        list.append(id)
        save.bestiary = list
        showToast(Toast(title: "Nouvelle espèce observée", subtitle: "\(Bestiary.name(id)) · \(list.count)/\(Bestiary.entries.count)",
                        symbol: "pawprint.fill"))
        sound.click()
    }

    func storeSave() {
        guard let player, let renderer, !ShotMode.isActive else { return }
        save.position = [player.position.x, player.position.y, player.position.z]
        if player.mode == .boat || player.mode == .glide || player.mode == .air {
            save.position = [player.lastSafe.x, player.lastSafe.y, player.lastSafe.z]
        }
        save.yaw = player.yaw
        save.timeOfDay = renderer.env.timeOfDay
        save.explored = fog.data
        save.distanceWalked = player.distanceWalked
        save.distanceGlided = player.distanceGlided
        save.distanceSwum = player.distanceSwum
        save.store()
    }

    func setPin(world x: Float, z: Float) {
        guard let world else { return }
        save.pin = [x, world.height(x: x, z: z), z]
        hud.mapVersion += 1
    }

    func clearPin() {
        save.pin = nil
        hud.mapVersion += 1
    }

    var playerPosition: float3? { player?.position }
    var cameraHeading: Float { hud.heading }

    // MARK: Screenshots

    private func applyShotPreset(_ n: Int) {
        guard let r = renderer, let landmarks, let player, let world else { return }
        r.env.rain = 0
        r.env.cloudCover = 0.35
        for i in landmarks.lighthouses.indices.prefix(2) { save.lit.insert(i); lightAnim[i] = 1 }
        fog.reveal(x: player.position.x, z: player.position.z, radius: 1800, worldSize: world.size)
        if let lh = landmarks.lighthouses.first { fog.reveal(x: lh.position.x, z: lh.position.z, radius: 1400, worldSize: world.size) }
        var cam = r.camera
        switch n {
        case 2:
            // Mountain panorama at midday.
            r.env.timeOfDay = 0.46
            let s = landmarks.shrines.first?.position ?? player.position
            player.position = s + float3(4, 0, 4)
            player.position.y = world.height(x: player.position.x, z: player.position.z)
            cam.position = s + float3(-14, 9, 18)
            cam.look(at: s + float3(60, -25, -120))
        case 3:
            // Night, lit lighthouse and fireflies.
            r.env.timeOfDay = 0.93
            r.env.cloudCover = 0.15
            if let lh = landmarks.lighthouses.first {
                let away = float2(sin(lh.yaw), cos(lh.yaw))
                var p = lh.position.xz + away * 45 + float2(-away.y, away.x) * 20
                if world.height(x: p.x, z: p.y) < 0.5 { p = lh.position.xz + away * 20 }
                player.position = float3(p.x, world.height(x: p.x, z: p.y), p.y)
                cam.position = player.position + float3(0, 3, 0) + (float3(p.x, 0, p.y) - float3(lh.position.x, 0, lh.position.z)) * 0.25
                cam.look(at: lh.position + float3(0, 16, 0))
            }
        case 4:
            // Gliding above the sea in the afternoon.
            r.env.timeOfDay = 0.62
            let v = landmarks.villages.dropFirst().first ?? landmarks.villages.first
            let c = v?.center ?? player.position
            player.position = c + float3(-60, 70, -60)
            player.mode = .glide
            player.yaw = atan2(-1, -1) + .pi
            let fwd = float3(-sin(player.yaw), 0, -cos(player.yaw))
            cam.position = player.position - fwd * 9 + float3(0, 3, 0)
            cam.look(at: player.position + fwd * 30 + float3(0, -12, 0))
        case 5:
            r.env.timeOfDay = 0.4
            for v in landmarks.villages { save.discoveredVillages.insert(v.id) }
            hud.overlay = .map
            hud.mapVersion += 1
            cam.position = player.position + float3(0, 8, 12)
            cam.look(at: player.position)
        case 6:
            // Forest at morning.
            r.env.timeOfDay = 0.33
            var spot = player.position
            for s in landmarks.shards where world.biome(x: s.position.x, z: s.position.z).z > 0.6 { spot = s.position; break }
            player.position = float3(spot.x, world.height(x: spot.x, z: spot.z), spot.z)
            cam.position = player.position + float3(3, 2.2, 5)
            cam.look(at: player.position + float3(-6, 1.5, -10))
        default:
            // Village at golden hour.
            r.env.timeOfDay = 0.31
            if let v = landmarks.villages.first {
                let side = float2(-v.seaDirection.y, v.seaDirection.x)
                let p = v.center.xz + v.seaDirection * 30 + side * 25
                cam.position = float3(p.x, max(world.height(x: p.x, z: p.y), 0) + 14, p.y)
                cam.look(at: v.center + float3(0, 3, 0))
                player.position = float3(v.center.x + 6, v.center.y, v.center.z + 6)
            }
        }
        r.camera = cam
        r.playerPosition = player.position
    }
}
