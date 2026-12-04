import MetalKit
import QuartzCore
import SwiftUI
import simd

/// Ties together the wild coast, the castaway, their needs, crafting, building, the animals and the rescue.
final class RefugeGame {
    let hud = RefugeHUDState()
    let input = InputState()
    let sound = SoundScape()
    let settings = RefugeSettings.shared

    /// Real seconds for 24 in-game hours.
    static let dayLength: Float = 1200

    private(set) var world: WorldData?
    private(set) var renderer: WorldRenderer?
    private(set) var landmarks: RefugeLandmarks?
    private var placer: RefugePlacer?
    private(set) var player: PlayerController?
    private let orbit = OrbitCamera()
    private var rigPlain: CharacterRig?
    private var rigCoat: CharacterRig?
    private var creatures: Creatures?
    private var building = BuildingSystem()
    private var platforms: [Platform] = []
    private(set) var save = RefugeSave()
    private(set) var vitals = Vitals()
    private(set) var inventory = Inventory()
    private var openDoors: Set<Int> = []
    private var doorAnim: [Int: Float] = [:]

    // Object meshes.
    private var pieceMeshes: [PieceKind: Int] = [:]
    private var toolMeshes: [Item: Int] = [:]
    private var mArrow = 0, mFlame = 0, mDoorLeaf = 0, mShip = 0

    // Dynamic state.
    private var lastTime: CFTimeInterval = 0
    private var lastHUD: CFTimeInterval = 0
    private var lastSave: CFTimeInterval = 0
    private var frameCount = 0
    private var titleAngle: Float = 0
    private var weatherTimer: Float = 120
    private var weatherTarget = (cloud: Float(0.5), rain: Float(0))
    private var toastQueue: [RefugeToast] = []
    private var toastTimer: Float = 0
    private var pickupTimer: Float = 0
    private var swingTimer: Float = 0
    private var swingCooldown: Float = 0
    private var harvestTarget: float3?
    private var harvestHits = 0
    private var buildRotation = 0
    private var placement: BuildingSystem.Placement?
    private var focus: Focus?
    private var torchFuel: Float = 240
    private var wetTimer: Float = 0
    private var hurtFlash: Float = 0
    private var sleeping = false
    private var fade: Float = 0
    private var lastCause = Cause.cold
    private var arrows: [(position: float3, velocity: float3, life: Float)] = []
    private var fireTimer: Float = 0
    private var smokeTimer: Float = 0
    private var fpsFrames = 0
    private var fpsTime: CFTimeInterval = 0
    private var shotFrames = 0
    private var shipArrival: Float = 0
    private var hungerWarned = false
    private var coldWarned = false
    private var temperature: Float = 10
    private var sheltered = false
    private var heat: Float = 0

    enum Focus {
        case carcass(Int)
        case tower(Int)
        case wreck
        case cabin(Int)
        case piece(Piece)
        case gather(PropHit)
        case fell(PropHit)
        case ship
    }

    enum Cause {
        case cold, hunger, wolf, bear
    }

    static let usablePieces: Set<PieceKind> = [.door, .bed, .chest, .campfire, .workbench, .furnace]

    // MARK: Loading

    func load() {
        ShotMode.reset()
        hud.hasSave = RefugeSave.load()?.started ?? false
        DispatchQueue.global(qos: .userInitiated).async {
            guard let gpu = GPU() else { return }
            let seed: UInt32 = 2207
            let world = WorldData(gpu: gpu, params: .continent(seed: seed))
            DispatchQueue.main.async { self.hud.loadingText = "Échouage de l'épave, montage des tours de signal…" }
            let landmarks = RefugeLandmarks(world: world, seed: UInt64(seed))
            DispatchQueue.main.async { self.hud.loadingText = "Pousse de la forêt boréale…" }
            let kinds = RefugeAssets.makeKinds(gpu: gpu)
            DispatchQueue.main.async {
                self.finishLoading(gpu: gpu, world: world, landmarks: landmarks, kinds: kinds, seed: seed)
            }
        }
    }

    private func finishLoading(gpu: GPU, world: WorldData, landmarks: RefugeLandmarks, kinds: [PropKind], seed: UInt32) {
        self.world = world
        self.landmarks = landmarks
        let r = WorldRenderer(gpu: gpu, world: world, terrainStyle: .wild, waterStyle: .northern,
                              propKinds: kinds, outputFormat: .bgra8Unorm_srgb)
        let placer = RefugePlacer(landmarks: landmarks, seed: seed)
        self.placer = placer
        r.props.placer = placer
        r.env.fireflies = 0
        r.env.pollen = 0.15
        r.env.fogDensity = 0.00013
        renderer = r

        func make(_ name: String, _ build: (inout MeshBuilder) -> Void) -> Int {
            var b = MeshBuilder()
            build(&b)
            return r.objects.register(GPUMesh(gpu: gpu, builder: b, label: name))
        }
        for kind in PieceKind.allCases {
            pieceMeshes[kind] = make(kind.name) { RefugeAssets.piece(kind, &$0) }
        }
        for item in Item.allCases where item.isTool {
            toolMeshes[item] = make(item.name) { RefugeAssets.tool(item, &$0) }
        }
        mArrow = make("Flèche") { RefugeAssets.arrow(&$0) }
        mFlame = make("Flamme") { RefugeAssets.flameCore(&$0) }
        mShip = make("Navire") { RefugeAssets.ship(&$0) }
        mDoorLeaf = make("Battant") { b in
            b.addBox(center: float3(0.6, 1.1, 0), size: float3(1.18, 2.2, 0.1), color: RefugeAssets.plankDark)
            b.addBox(center: float3(0.6, 1.6, 0), size: float3(1.18, 0.1, 0.14), color: RefugeAssets.plank)
            b.addBox(center: float3(0.6, 0.5, 0), size: float3(1.18, 0.1, 0.14), color: RefugeAssets.plank)
            b.addBox(center: float3(1.02, 1.1, -0.08), size: float3(0.08, 0.08, 0.06), color: rgb(0x2A2A2E))
        }

        var look = CharacterLook()
        look.skin = rgb(0xE0B48C)
        look.shirt = rgb(0x8A3A2E)
        look.pants = rgb(0x4A4238)
        look.boots = rgb(0x3A2A1E)
        look.hair = rgb(0x5A3A22)
        look.accent = rgb(0xC8B48A)
        look.scarf = true
        look.backpack = true
        look.beard = true
        rigPlain = CharacterRig(gpu: gpu, batch: r.objects, look: look)
        var coat = look
        coat.shirt = rgb(0x7A5A3C)
        coat.accent = rgb(0xE8DCC8)
        coat.hatStyle = 2
        rigCoat = CharacterRig(gpu: gpu, batch: r.objects, look: coat)

        let creatures = Creatures(gpu: gpu, batch: r.objects)
        creatures.onPlayerHit = { [weak self] damage, kind in self?.playerHit(damage: damage, by: kind) }
        creatures.onHowl = { [weak self] p in
            guard let self, let cam = self.renderer?.camera.position else { return }
            let v = max(0, 1 - simd_distance(cam, p) / 400)
            self.sound.howl(volume: 0.3 + v * 0.7)
        }
        self.creatures = creatures

        if ShotMode.isActive {
            startNewGame(store: false)
            hud.overlay = .none
            applyShotPreset(ShotMode.index ?? 1)
        } else if let existing = RefugeSave.load(), existing.started {
            apply(save: existing)
            hud.overlay = .title
        } else {
            startNewGame(store: false)
            save.started = false
            hud.overlay = .title
        }
        hud.towersTotal = landmarks.towers.count
        hud.loaded = true
        sound.start()
        lastTime = CACurrentMediaTime()
    }

    private func apply(save s: RefugeSave) {
        guard let landmarks, let r = renderer else { return }
        save = s
        vitals = s.vitals
        inventory = s.inventory
        building = BuildingSystem(pieces: s.pieces)
        platforms = building.platforms
        openDoors = Set(s.openDoors)
        doorAnim = [:]
        for id in openDoors { doorAnim[id] = 1 }
        r.props.removed = Set(s.removedProps)
        r.props.reloadAll()
        let pos = s.position.count == 3 ? float3(s.position[0], s.position[1], s.position[2]) : landmarks.spawn
        let p = PlayerController(position: pos, yaw: s.yaw)
        p.hasGlider = false
        player = p
        r.env.timeOfDay = s.timeOfDay
        orbit.yaw = s.yaw
        creatures?.reset()
        arrows.removeAll()
        sleeping = false
        hud.sleeping = false
        fade = 0
        shipArrival = s.shipCalled ? 1 : 0
        if let e = save.equipped, inventory[e] == 0 { save.equipped = nil }
        refreshInventoryHUD()
    }

    func startNewGame(store: Bool) {
        guard let landmarks else { return }
        var s = RefugeSave()
        s.position = [landmarks.spawn.x, landmarks.spawn.y, landmarks.spawn.z]
        s.yaw = landmarks.spawnYaw
        s.timeOfDay = 0.3
        s.started = true
        apply(save: s)
        renderer?.env.cloudCover = 0.45
        renderer?.env.rain = 0
        renderer?.env.snowCover = 0
        if store { save.store() }
    }

    func continueGame() {
        hud.overlay = .none
        save.started = true
        if !vitals.alive { respawn() }
        if save.playTime < 5 && !save.wreckSearched {
            showToast(RefugeToast(title: "Échoué sur la côte nord",
                                  subtitle: "Fouille l'épave, puis ramasse des branches, du silex et des fibres",
                                  symbol: "sailboat"))
            queueTutorial()
        }
    }

    func newGame() {
        startNewGame(store: true)
        continueGame()
    }

    /// Deletes the save and returns to the title screen with a fresh world.
    func eraseSave() {
        try? FileManager.default.removeItem(at: RefugeSave.url)
        startNewGame(store: false)
        save.started = false
        hud.hasSave = false
        hud.overlay = .title
    }

    private func queueTutorial() {
        toastQueue.append(RefugeToast(title: "Récolter", subtitle: "Approche-toi d'un buisson ou d'un caillou et touche la bulle d'action",
                                      symbol: "hand.tap"))
        toastQueue.append(RefugeToast(title: "Fabriquer", subtitle: "Le sac contient les recettes : corde, torche, hache de pierre",
                                      symbol: "backpack.fill"))
        toastQueue.append(RefugeToast(title: "Trois tours de signal", subtitle: "Allume leurs feux sur les sommets pour appeler un navire",
                                      symbol: "flame.fill"))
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
        let paused = hud.overlay == .pause || hud.overlay == .bag || hud.overlay == .dead || hud.overlay == .rescued

        if playing && !sleeping {
            if input.consume("bag") { openBag(chest: nil) }
            if input.consume("pause") { hud.overlay = .pause }
            if input.consume("build") { toggleBuild() }
        } else if hud.overlay == .bag || hud.overlay == .pause {
            if input.consume("pause") || input.consume("bag") { closeOverlay() }
        }

        let simDt: Float = paused ? 0 : dt
        let sleepSpeed: Float = sleeping ? 40 : 1
        if !paused && hud.overlay != .title { save.playTime += Double(dt) }

        // Time of day; sleeping fast-forwards to the morning.
        if !ShotMode.isActive && hud.overlay != .title {
            let before = r.env.timeOfDay
            r.env.timeOfDay += simDt / Self.dayLength * sleepSpeed * (1 + r.skyState.night * 0.4)
            if r.env.timeOfDay >= 1 { r.env.timeOfDay -= 1 }
            if before < 0.25 && r.env.timeOfDay >= 0.25 { newDay() }
        }
        if !ShotMode.isActive { updateWeather(simDt * sleepSpeed, r: r) }

        if hud.overlay == .title {
            // Slow orbit around the wreck.
            titleAngle += dt * 0.03
            let c = landmarks.wreck.position
            var cam = r.camera
            cam.position = c + float3(cos(titleAngle) * 60, 22, sin(titleAngle) * 60)
            cam.position.y = max(cam.position.y, world.height(x: cam.position.x, z: cam.position.z) + 12)
            cam.look(at: c + float3(0, 2, 0))
            r.camera = cam
            r.playerPosition = player.position
        } else if !ShotMode.isActive {
            if playing {
                updatePlayer(dt: simDt, frame: f, r: r, world: world, landmarks: landmarks, player: player)
                updateSurvival(dt: simDt * sleepSpeed, r: r, world: world, player: player)
                checkDeath()
            } else {
                var cam = r.camera
                orbit.update(dt: dt, look: .zero, zoom: 0, target: player.position, mode: player.mode, world: world, camera: &cam)
                r.camera = cam
            }
        }

        // World simulation.
        let night = r.skyState.night
        let fear = fearSources(landmarks: landmarks)
        let alive = vitals.alive && hud.overlay != .title && !ShotMode.isActive
        creatures?.update(dt: simDt, player: player.position, playerAlive: alive, playerTorch: torchLit,
                          world: world, night: night, fear: fear, safeZones: fear.map { $0.xyz })
        updateArrows(dt: simDt, r: r, world: world)
        for (id, a) in doorAnim {
            let target: Float = openDoors.contains(id) ? 1 : 0
            doorAnim[id] = a + (target - a) * damp(6, dt)
        }
        if save.shipCalled && shipArrival < 1 {
            shipArrival = min(1, shipArrival + simDt / 50)
            if shipArrival >= 1 {
                showToast(RefugeToast(title: "Le navire a jeté l'ancre", subtitle: "Une chaloupe t'attend près de l'épave",
                                      symbol: "sailboat.fill"))
            }
        }
        emitFireParticles(r: r, landmarks: landmarks, dt: simDt)

        swingTimer = max(0, swingTimer - dt)
        swingCooldown = max(0, swingCooldown - dt)
        hurtFlash = max(0, hurtFlash - dt * 1.5)
        if sleeping {
            fade = min(0.85, fade + dt * 0.8)
            let t = r.env.timeOfDay
            if t >= 0.27 && t < 0.6 { wake() }
        } else if hud.overlay == .dead {
            fade = min(0.6, fade + dt * 0.5)
        } else if fade > 0 {
            fade = max(0, fade - dt * 0.7)
        }
        r.postUniforms.fade = fade

        orbit.autoRecenter = settings.autoCamera && !hud.building
        sound.musicVolume = Float(settings.music)
        sound.effectsVolume = Float(settings.effects)
        fpsFrames += 1
        if now - fpsTime > 1 {
            hud.fps = Int(Double(fpsFrames) / (now - fpsTime))
            fpsFrames = 0
            fpsTime = now
        }
        r.update(dt: paused ? 0.0001 : dt)
        buildObjects(r: r, landmarks: landmarks, player: player)
        r.render(in: view)
        input.endFrame()

        updateAudio(r: r, world: world, player: player)
        if now - lastHUD > 1.0 / 12 {
            lastHUD = now
            publishHUD(r: r, landmarks: landmarks, player: player)
        }
        tickMessages(dt)
        if now - lastSave > 30 && hud.overlay == .none && !ShotMode.isActive && !sleeping {
            lastSave = now
            storeSave()
        }
        if ShotMode.isActive {
            shotFrames += 1
            if shotFrames > 240 && r.props.isIdle { ShotMode.markReady() }
        }
    }

    private func updateWeather(_ dt: Float, r: WorldRenderer) {
        guard dt > 0 else { return }
        weatherTimer -= dt
        if weatherTimer <= 0 {
            weatherTimer = Float.random(in: 200...480)
            let roll = Float.random(in: 0...1)
            if roll < 0.3 { weatherTarget = (0.25, 0) }
            else if roll < 0.55 { weatherTarget = (0.55, 0) }
            else if roll < 0.75 { weatherTarget = (0.85, 0) }
            else { weatherTarget = (0.9, Float.random(in: 0.45...1)) }
        }
        let k = damp(0.02, dt)
        r.env.cloudCover += (weatherTarget.cloud - r.env.cloudCover) * k
        r.env.rain += (weatherTarget.rain - r.env.rain) * k
        r.env.windStrength = 1 + r.env.cloudCover * 0.9 + r.env.rain * 0.9
        // Snow settles as the autumn goes on, and much faster while it snows.
        let air = Survival.temperature(timeOfDay: r.env.timeOfDay, altitude: 0, rain: r.env.rain, cloud: r.env.cloudCover, day: save.day)
        let base = min(0.25, Float(save.day - 1) * 0.025)
        let target = base + (air < 1.5 && r.env.rain > 0.2 ? 0.4 : 0)
        r.env.snowCover += (target - r.env.snowCover) * damp(0.012, dt)
    }

    private func newDay() {
        save.day += 1
        let notes = Self.dawnNotes
        showToast(RefugeToast(title: "Jour \(save.day)", subtitle: notes[max(0, save.day - 2) % notes.count], symbol: "sunrise.fill"))
        storeSave()
    }

    private static let dawnNotes = [
        "Les loups regagnent le bois quand le soleil passe la crête.",
        "Les cairns au drapeau rouge suivent la vieille piste vers les tours.",
        "Les bouleaux donnent des fibres en plus du bois.",
        "Le silex se ramasse sur les plages de galets, près de l'épave.",
        "Les filons de fer se repèrent à leurs veines couleur rouille.",
        "Un toit et un feu valent mieux qu'un manteau. Les deux valent mieux encore.",
        "Le givre tient de plus en plus tard sur les crêtes : l'hiver approche.",
    ]

    // MARK: Player

    private var torchLit: Bool { save.equipped == .torch && player?.mode != .swim }

    private func updatePlayer(dt: Float, frame f: InputState.Frame, r: WorldRenderer, world: WorldData, landmarks: RefugeLandmarks,
                              player: PlayerController) {
        var look = f.look * Float(settings.sensitivity)
        if settings.invertY { look.y = -look.y }
        let cam = r.camera
        let fwd = cam.flatForward, right = cam.right
        var pin = PlayerInput()
        let interactPressed = input.consume("interact")
        let usePressed = input.consume("use")
        if !sleeping {
            let move3 = right * f.move.x + fwd * f.move.y
            pin.move = float2(move3.x, move3.z)
            pin.run = input.isHeld("run")
            pin.jumpPressed = input.consume("jump")
            if input.consume("next") { cycleTool() }
            if input.consume("rotate") { rotatePiece() }
            if input.consume("demolish") { demolish() }
        }
        player.maxStamina = vitals.food < 15 ? 55 : 100
        player.stamina = min(player.stamina, player.maxStamina)

        let wasMode = player.mode
        player.update(dt: dt, input: pin, world: world, props: r.props, platforms: platforms) { p in
            self.building.resolveCollisions(p, radius: 0.35, openDoors: self.openDoors)
        }
        if player.mode == .swim && wasMode != .swim {
            sound.splash()
            r.particles.burst(at: player.position + float3(0, 1, 0), count: 24, color: float3(0.85, 0.92, 1), speed: 4, size: 0.12,
                              life: 0.9, gravity: 9, additive: false)
        }
        if player.footstep {
            let onFloor = platforms.contains { $0.contains(player.position) }
            let h = player.position.y
            let surface: Int = onFloor ? 2 : (h < 3 ? 1 : (world.slope(x: player.position.x, z: player.position.z) > 0.45 ? 2 : 0))
            sound.footstep(surface: surface)
        }
        if player.landedImpact > 0.3 {
            r.particles.burst(at: player.position + float3(0, 0.1, 0), count: 10, color: float3(0.6, 0.58, 0.55) * 0.6,
                              speed: 2, size: 0.15, life: 0.7, gravity: 1, additive: false)
        }
        if player.landedImpact > 0.85 {
            vitals.health = max(0, vitals.health - (player.landedImpact - 0.85) * 60)
            hurtFlash = 1
            sound.hurt()
        }

        var c = r.camera
        let moving = player.speedXZ > 1 && player.mode != .climb
        orbit.update(dt: dt, look: look, zoom: f.zoom, target: player.position, mode: player.mode, world: world, camera: &c,
                     follow: moving ? player.yaw : nil)
        r.camera = c
        r.playerPosition = player.position

        if sleeping { return }

        // Building preview.
        if hud.building {
            let reach: Float
            switch hud.buildKind {
            case .foundation: reach = 3.0
            case .roof: reach = 0.6
            case .wall, .door, .window: reach = 1.5
            default: reach = 1.9
            }
            let a = player.position.xz + fwd.xz * reach
            let aim = float3(a.x, world.height(x: a.x, z: a.y), a.y)
            var pl = building.placement(kind: hud.buildKind, aim: aim, playerYaw: cam.yaw, rotation: buildRotation, world: world)
            if pl.valid && !inventory.has(hud.buildKind.cost) {
                pl.valid = false
                pl.reason = "Il manque " + missing(hud.buildKind.cost)
            }
            placement = pl
            if usePressed { placePiece() }
            focus = nil
        } else {
            placement = nil
            if frameCount % 3 == 0 { focus = findFocus(r: r, landmarks: landmarks, player: player) }
            if interactPressed, let it = focus { perform(it, r: r, landmarks: landmarks, player: player) }
            if usePressed { swing(r: r, player: player) }
        }

        // The torch burns down.
        if save.equipped == .torch && player.mode != .swim {
            torchFuel -= dt
            if torchFuel <= 0 {
                torchFuel = 240
                inventory[.torch] -= 1
                if inventory[.torch] == 0 {
                    save.equipped = nil
                    showToast(RefugeToast(title: "Ta torche s'est consumée", subtitle: "Une torche : 1 bois et 2 fibres", symbol: "flame", warning: true))
                } else {
                    showPickup("Torche consumée, tu en allumes une autre")
                }
                refreshInventoryHUD()
            }
        }
    }

    private func findFocus(r: WorldRenderer, landmarks: RefugeLandmarks, player: PlayerController) -> Focus? {
        let p = player.position
        if save.shipCalled && shipArrival >= 1 && !save.rescued && simd_distance(landmarks.wreck.position.xz, p.xz) < 10 {
            return .ship
        }
        if let c = creatures?.nearestCarcass(to: p, within: 2.6) { return .carcass(c) }
        for (i, t) in landmarks.towers.enumerated() where !save.towersLit.contains(i) {
            if simd_distance(t.position.xz, p.xz) < 5.5 { return .tower(i) }
        }
        if !save.wreckSearched && simd_distance(landmarks.wreck.position.xz, p.xz) < 7.5 { return .wreck }
        for (i, c) in landmarks.cabins.enumerated() where !save.cabinsSearched.contains(i) {
            if simd_distance(c.position.xz, p.xz) < 5 { return .cabin(i) }
        }
        if let piece = building.nearest(to: p, within: 2.6, where: { Self.usablePieces.contains($0.kind) }) {
            return .piece(piece)
        }
        if let hit = frontProp(r: r, player: player) {
            return isHard(hit.kind) ? .fell(hit) : .gather(hit)
        }
        return nil
    }

    /// The nearest harvestable prop in front of the player.
    private func frontProp(r: WorldRenderer, player: PlayerController) -> PropHit? {
        let p = player.position
        let fwd = float2(-sin(player.yaw), -cos(player.yaw))
        for h in r.props.query(near: p, radius: 2.9, kinds: RK.harvestable) {
            let to = h.instance.position.xz - p.xz
            let d = simd_length(to)
            if d > 1.3 && simd_dot(to / d, fwd) < 0.2 { continue }
            if abs(h.instance.position.y - p.y) > 3 { continue }
            return h
        }
        return nil
    }

    private func isHard(_ kind: Int) -> Bool { RK.trees.contains(kind) || kind == RK.rock || kind == RK.oreRock }

    private func prompt(for focus: Focus) -> (title: String, hint: String?) {
        switch focus {
        case .carcass(let i):
            return ("Dépecer \(article(creatures?.kind(at: i)))", nil)
        case .tower(let i):
            let ready = inventory[.torch] > 0 && inventory[.wood] >= 5
            return ("Allumer le signal de la \(towerName(i))", ready ? nil : "Il faut une torche et 5 bois")
        case .wreck:
            return ("Fouiller l'épave", nil)
        case .cabin:
            return ("Fouiller la cabane", nil)
        case .piece(let piece):
            switch piece.kind {
            case .door: return (openDoors.contains(piece.id) ? "Fermer la porte" : "Ouvrir la porte", nil)
            case .bed:
                if isNight { return ("Dormir jusqu'à l'aube", nil) }
                return ("Te réveiller ici après un coup dur", "Dormir n'est possible que la nuit")
            case .chest: return ("Ouvrir le coffre", nil)
            case .campfire: return ("Cuisiner au feu de camp", nil)
            case .workbench: return ("Travailler à l'établi", nil)
            case .furnace: return ("Fondre au four", nil)
            default: return (piece.kind.name, nil)
            }
        case .gather(let hit):
            return (gatherVerb(hit.kind), nil)
        case .fell(let hit):
            let tool = save.equipped
            if RK.trees.contains(hit.kind) {
                return ("Abattre l'arbre", (tool?.chopPower ?? 0) > 0 ? "Frappe avec la hache" : "Il faut une hache en main")
            }
            let title = hit.kind == RK.oreRock ? "Extraire le minerai de fer" : "Briser le rocher"
            return (title, (tool?.minePower ?? 0) > 0 ? "Frappe avec la pioche" : "Il faut une pioche en main")
        case .ship:
            return ("Monter dans la chaloupe", nil)
        }
    }

    private func gatherVerb(_ kind: Int) -> String {
        switch kind {
        case RK.berryBush: return "Cueillir les baies"
        case RK.bush: return "Couper des branches"
        case RK.fern: return "Arracher les fougères"
        case RK.grassTuft: return "Arracher des herbes"
        case RK.pebbles: return "Ramasser des cailloux"
        case RK.flint: return "Ramasser le silex"
        case RK.branches: return "Ramasser du bois mort"
        case RK.mushroom: return "Cueillir les champignons"
        default: return "Ramasser"
        }
    }

    private func article(_ kind: CreatureKind?) -> String {
        guard let kind else { return "la bête" }
        switch kind {
        case .deer: return "le cerf"
        case .rabbit: return "le lièvre"
        case .wolf: return "le loup"
        case .bear: return "l'ours"
        }
    }

    private func towerName(_ i: Int) -> String {
        let names = RefugeLandmarks.towerNames
        return i < names.count ? names[i].replacingOccurrences(of: "Tour", with: "tour") : "tour"
    }

    private var isNight: Bool {
        guard let t = renderer?.env.timeOfDay else { return false }
        return t > 0.78 || t < 0.22
    }

    private func perform(_ focus: Focus, r: WorldRenderer, landmarks: RefugeLandmarks, player: PlayerController) {
        switch focus {
        case .carcass(let i):
            guard let creatures else { return }
            let kind = creatures.kind(at: i)
            let loot = creatures.loot(i)
            for (item, n) in loot { inventory.add(item, n) }
            sound.gather()
            showPickup(describe(loot))
            if kind == .bear { showToast(RefugeToast(title: "L'ours est à toi", subtitle: describe(loot), symbol: "pawprint.fill")) }
            refreshInventoryHUD()
        case .tower(let i):
            lightTower(i, r: r, landmarks: landmarks)
        case .wreck:
            save.wreckSearched = true
            let loot: [(Item, Int)] = [(.rope, 1), (.flint, 2), (.fiber, 3), (.berries, 2)]
            for (item, n) in loot { inventory.add(item, n) }
            sound.open()
            showToast(RefugeToast(title: "Le coffre de bord a tenu", subtitle: describe(loot), symbol: "shippingbox.fill"))
            refreshInventoryHUD()
            storeSave()
        case .cabin(let i):
            save.cabinsSearched.append(i)
            let loot = Self.cabinLoot[i % Self.cabinLoot.count]
            for (item, n) in loot { inventory.add(item, n) }
            sound.open()
            showToast(RefugeToast(title: "Cabane fouillée", subtitle: describe(loot), symbol: "house.fill"))
            toastQueue.append(RefugeToast(title: "Carnet de trappeur", subtitle: Self.cabinNotes[i % Self.cabinNotes.count], symbol: "book.closed.fill"))
            refreshInventoryHUD()
            storeSave()
        case .piece(let piece):
            usePiece(piece, player: player)
        case .gather:
            // The focus is a few frames old: look the prop up again before removing it.
            if let fresh = frontProp(r: r, player: player), !isHard(fresh.kind) { harvest(fresh, r: r) }
            self.focus = nil
        case .fell:
            swing(r: r, player: player)
        case .ship:
            rescue()
        }
    }

    private static let cabinLoot: [[(Item, Int)]] = [
        [(.rope, 2), (.hide, 2), (.cookedMeat, 2)],
        [(.bow, 1), (.arrow, 8)],
        [(.iron, 3), (.bandage, 2)],
        [(.furCoat, 1), (.torch, 2)],
        [(.ironOre, 4), (.rope, 2), (.bandage, 1)],
        [(.stonePick, 1), (.flint, 3), (.cookedMeat, 1)],
        [(.ironAxe, 1), (.hide, 2)],
    ]

    private static let cabinNotes = [
        "« Trois nuits sans feu, trois visites des loups. Ils ne passent jamais le cercle de braises. »",
        "« J'ai tiré le cerf du côté des bouleaux. Une flèche suffit s'il ne t'a pas entendu. »",
        "« Le fer de la crête fond mal sans un four de pierre. Seize pierres, pas une de moins. »",
        "« Ce manteau m'a gardé en vie l'hiver dernier. Prends-le, je redescends au village. »",
        "« Le minerai rouille à l'air. Quand tu vois la roche saigner, frappe à la pioche. »",
        "« Les champignons blancs se mangent. Les autres, demande au corbeau. »",
        "« Si tu lis ceci, monte aux tours. Trois feux, et le bateau du courrier fera le détour. »",
    ]

    private func usePiece(_ piece: Piece, player: PlayerController) {
        switch piece.kind {
        case .door:
            if openDoors.contains(piece.id) { openDoors.remove(piece.id) } else { openDoors.insert(piece.id) }
            if doorAnim[piece.id] == nil { doorAnim[piece.id] = openDoors.contains(piece.id) ? 0 : 1 }
            save.openDoors = Array(openDoors)
            sound.open()
        case .bed:
            save.respawn = [piece.x, piece.y + 0.6, piece.z]
            if !isNight {
                showPickup("Tu te réveilleras ici")
            } else if creatures?.hostileNearby ?? false {
                showToast(RefugeToast(title: "Impossible de dormir", subtitle: "Des bêtes rôdent autour de toi", symbol: "pawprint.fill", warning: true))
            } else {
                sleeping = true
                hud.sleeping = true
                player.velocity = .zero
                sound.click()
            }
            storeSave()
        case .chest:
            openBag(chest: piece.id)
        default:
            openBag(chest: nil)
        }
    }

    private func wake() {
        sleeping = false
        hud.sleeping = false
        let rested = vitals.warmth > 40 && vitals.food > 30
        showToast(RefugeToast(title: rested ? "Une nuit au chaud" : "Une nuit difficile",
                              subtitle: rested ? "Tu te réveilles reposé" : "Le froid et la faim t'ont tenu éveillé",
                              symbol: "sun.horizon.fill", warning: !rested))
        storeSave()
    }

    // MARK: Harvesting and combat

    private func hitsNeeded(kind: Int, tool: Item?) -> Int? {
        if RK.trees.contains(kind) {
            let power = tool?.chopPower ?? 0
            guard power > 0 else { return nil }
            if kind == RK.deadTree { return 1 }
            return power >= 3 ? 2 : 4
        }
        if kind == RK.rock || kind == RK.oreRock {
            let power = tool?.minePower ?? 0
            guard power > 0 else { return nil }
            return (power >= 3 ? 2 : 3) + (kind == RK.oreRock ? 1 : 0)
        }
        return 1
    }

    private func yield(for kind: Int, scale: Float) -> [(Item, Int)] {
        let loot: [(Item, Int)]
        switch kind {
        case RK.spruce: loot = [(.wood, scale > 1.1 ? 6 : 5)]
        case RK.pine: loot = [(.wood, 4), (.fiber, 1)]
        case RK.birch: loot = [(.wood, 3), (.fiber, 2)]
        case RK.deadTree: loot = [(.wood, 3)]
        case RK.berryBush: loot = [(.berries, 3), (.fiber, 1)]
        case RK.bush: loot = [(.wood, 1), (.fiber, 2)]
        case RK.fern: loot = [(.fiber, 2)]
        case RK.grassTuft: loot = [(.fiber, 1)]
        case RK.pebbles: loot = [(.stone, 2)]
        case RK.flint: loot = [(.flint, 1), (.stone, 1)]
        case RK.rock: loot = [(.stone, 5), (.flint, Int.random(in: 0...1))]
        case RK.oreRock: loot = [(.ironOre, 3), (.stone, 2)]
        case RK.branches: loot = [(.wood, 2)]
        case RK.mushroom: loot = [(.mushroom, 2)]
        default: loot = []
        }
        return loot.filter { $0.1 > 0 }
    }

    private func harvest(_ hit: PropHit, r: WorldRenderer) {
        let loot = yield(for: hit.kind, scale: hit.instance.scale)
        guard r.props.remove(hit) != nil else { return }
        for (item, n) in loot { inventory.add(item, n) }
        let p = hit.instance.position
        let tree = RK.trees.contains(hit.kind)
        r.particles.burst(at: p + float3(0, tree ? 3 : 0.4, 0), count: tree ? 50 : 14,
                          color: tree ? float3(0.28, 0.38, 0.2) : float3(0.55, 0.5, 0.42), speed: tree ? 5 : 2.5,
                          size: tree ? 0.16 : 0.07, life: 1.3, gravity: 5, additive: false)
        if tree { sound.chop() } else if isHard(hit.kind) { sound.mine() } else { sound.gather() }
        showPickup(describe(loot))
        refreshInventoryHUD()
    }

    private func swing(r: WorldRenderer, player: PlayerController) {
        guard swingCooldown <= 0, player.mode == .ground || player.mode == .air else { return }
        let tool = save.equipped
        // Turn to where the camera looks.
        let look = r.camera.flatForward
        player.yaw = atan2(-look.x, -look.z)
        if tool == .bow {
            shoot(r: r, player: player)
            return
        }
        swingCooldown = tool == .spear ? 0.55 : 0.45
        swingTimer = 0.4
        let fwd = float3(-sin(player.yaw), 0, -cos(player.yaw))
        let reach: Float = tool == .spear ? 3.0 : 2.2
        let origin = player.position + float3(0, 0.9, 0)
        if let result = creatures?.hit(near: origin + fwd * reach * 0.5, direction: fwd, range: reach, damage: tool?.damage ?? 7) {
            sound.strike()
            r.particles.burst(at: origin + fwd * 1.2, count: 12, color: float3(0.45, 0.06, 0.05), speed: 2.5, size: 0.06, life: 0.6,
                              gravity: 8, additive: false)
            if result.1 { showPickup("\(result.0.name) abattu : approche-toi pour le dépecer") }
            return
        }
        guard let hit = frontProp(r: r, player: player) else {
            sound.whoosh()
            return
        }
        guard let needed = hitsNeeded(kind: hit.kind, tool: tool) else {
            showPickup(RK.trees.contains(hit.kind) ? "Il faut une hache pour abattre cet arbre" : "Il faut une pioche pour briser cette roche")
            sound.strike()
            return
        }
        let pos = hit.instance.position
        if let t = harvestTarget, simd_distance(t, pos) < 0.05 { harvestHits += 1 } else { harvestTarget = pos; harvestHits = 1 }
        let tree = RK.trees.contains(hit.kind)
        if tree { sound.chop() } else if isHard(hit.kind) { sound.mine() } else { sound.gather() }
        let impact = pos + float3(0, tree ? 1.2 : 0.6, 0)
        r.particles.burst(at: impact, count: 8, color: tree ? float3(0.55, 0.4, 0.25) : float3(0.6, 0.6, 0.6), speed: 3, size: 0.05,
                          life: 0.6, gravity: 9, additive: false)
        if harvestHits >= needed {
            harvest(hit, r: r)
            harvestTarget = nil
            harvestHits = 0
        }
    }

    private func shoot(r: WorldRenderer, player: PlayerController) {
        guard inventory[.arrow] > 0 else {
            showPickup("Plus de flèches : l'établi en fabrique cinq d'un coup")
            return
        }
        swingCooldown = 0.8
        swingTimer = 0.3
        inventory[.arrow] -= 1
        let dir = simd_normalize(r.camera.forward + float3(0, 0.05, 0))
        let origin = player.position + float3(0, 1.5, 0) + dir * 0.6
        arrows.append((position: origin, velocity: dir * 55, life: 3))
        sound.whoosh()
        refreshInventoryHUD()
    }

    private func updateArrows(dt: Float, r: WorldRenderer, world: WorldData) {
        guard dt > 0, !arrows.isEmpty else { return }
        var i = 0
        while i < arrows.count {
            var a = arrows[i]
            a.velocity.y -= 9.8 * 0.6 * dt
            a.position += a.velocity * dt
            a.life -= dt
            var done = a.life <= 0
            if !done, let result = creatures?.hit(near: a.position, direction: nil, range: 1.3, damage: 45) {
                sound.strike()
                r.particles.burst(at: a.position, count: 10, color: float3(0.45, 0.06, 0.05), speed: 2, size: 0.06, life: 0.6,
                                  gravity: 8, additive: false)
                if result.1 { showPickup("\(result.0.name) abattu d'une flèche") }
                done = true
            }
            if !done && a.position.y < world.height(x: a.position.x, z: a.position.z) {
                r.particles.burst(at: a.position, count: 6, color: float3(0.5, 0.45, 0.4), speed: 1.5, size: 0.05, life: 0.5,
                                  gravity: 6, additive: false)
                done = true
            }
            if done {
                arrows.remove(at: i)
            } else {
                arrows[i] = a
                i += 1
            }
        }
    }

    private func playerHit(damage: Float, by kind: CreatureKind) {
        guard vitals.alive, hud.overlay == .none else { return }
        let taken = damage * (save.wearingCoat ? 0.8 : 1)
        vitals.health = max(0, vitals.health - taken)
        lastCause = kind == .bear ? .bear : .wolf
        hurtFlash = 1
        sound.hurt()
        if sleeping {
            sleeping = false
            hud.sleeping = false
            showToast(RefugeToast(title: "Réveillé en sursaut", subtitle: "\(kind.name) dans le campement !", symbol: "exclamationmark.triangle.fill",
                                  warning: true))
        }
    }

    // MARK: Signal towers and rescue

    private func lightTower(_ i: Int, r: WorldRenderer, landmarks: RefugeLandmarks) {
        guard inventory[.torch] > 0 && inventory[.wood] >= 5 else {
            showPickup("Il faut une torche et 5 bois pour allumer le signal")
            return
        }
        inventory[.torch] -= 1
        inventory[.wood] -= 5
        if save.equipped == .torch && inventory[.torch] == 0 { save.equipped = nil }
        save.towersLit.append(i)
        let top = landmarks.towers[i].position + float3(0, 11.2, 0)
        r.particles.burst(at: top, count: 160, color: float3(6, 3, 1), speed: 6, size: 0.16, life: 2.2, gravity: 1)
        sound.bigChord()
        let n = save.towersLit.count, total = landmarks.towers.count
        if n < total {
            showToast(RefugeToast(title: "Signal allumé", subtitle: "\(RefugeLandmarks.towerNames[min(i, 2)]) · \(n) feu\(n > 1 ? "x" : "") sur \(total)",
                                  symbol: "flame.fill"))
        } else {
            save.shipCalled = true
            showToast(RefugeToast(title: "Les \(total) signaux brûlent", subtitle: "Un navire a vu les feux. Rejoins l'épave pour monter à bord.",
                                  symbol: "sailboat.fill"))
        }
        refreshInventoryHUD()
        storeSave()
    }

    private func rescue() {
        save.rescued = true
        let built = building.pieces.count
        let minutes = Int(save.playTime / 60)
        hud.summary = "Secouru au bout de \(save.day) jour\(save.day > 1 ? "s" : "") · \(built) construction\(built > 1 ? "s" : "") · \(minutes) min de jeu"
        hud.overlay = .rescued
        sound.bigChord()
        storeSave()
    }

    func keepExploring() {
        hud.overlay = .none
    }

    /// Where the rescue ship anchors: off the wreck, out at sea.
    private func shipTransform(landmarks: RefugeLandmarks, time: Float) -> float4x4 {
        let sea = simd_normalize(landmarks.wreck.position.xz - landmarks.spawn.xz + 1e-4)
        let ease = 1 - pow(1 - shipArrival, 3)
        let distance = 520 - ease * 390
        let p = landmarks.wreck.position.xz + sea * distance
        let side = float2(-sea.y, sea.x)
        let q = p + side * (1 - ease) * 140
        let yaw = atan2(side.x, side.y)
        let bob = sin(time * 0.8) * 0.15
        return float4x4(translation: float3(q.x, bob - 0.4, q.y)) * .rotationY(yaw) * .rotationZ(sin(time * 0.6) * 0.03)
    }

    // MARK: Survival

    private func updateSurvival(dt: Float, r: WorldRenderer, world: WorldData, player: PlayerController) {
        guard dt > 0, vitals.alive else { return }
        let p = player.position
        temperature = Survival.temperature(timeOfDay: r.env.timeOfDay, altitude: p.y, rain: r.env.rain, cloud: r.env.cloudCover, day: save.day)
        sheltered = building.sheltered(p)
        let source = building.nearestHeat(p)
        heat = source.light > 0 ? saturate(1 - source.distance / (2 + source.light * 5)) : 0
        if player.mode == .swim {
            wetTimer = 90
        } else if r.env.rain > 0.3 && !sheltered && r.env.snowCover < 0.5 {
            wetTimer = max(wetTimer, 30)
        } else {
            wetTimer = max(0, wetTimer - dt * (heat > 0.2 ? 4 : 1))
        }
        let exposure = Exposure(temperature: temperature, sheltered: sheltered, heat: heat, wet: wetTimer > 0,
                                wearingCoat: save.wearingCoat, running: player.speedXZ > 6, sleeping: sleeping)
        Survival.update(&vitals, dt: dt, exposure: exposure)
        if vitals.freezing { lastCause = .cold } else if vitals.starving { lastCause = .hunger }

        if vitals.food < 20 && !hungerWarned {
            hungerWarned = true
            showToast(RefugeToast(title: "Tu as faim", subtitle: "Mange depuis le sac : baies, champignons, viande grillée", symbol: "fork.knife",
                                  warning: true))
        } else if vitals.food > 35 { hungerWarned = false }
        if vitals.warmth < 25 && !coldWarned {
            coldWarned = true
            showToast(RefugeToast(title: "Tu grelottes", subtitle: "Approche-toi d'un feu, mets-toi sous un toit ou enfile un manteau",
                                  symbol: "thermometer.snowflake", warning: true))
        } else if vitals.warmth > 45 { coldWarned = false }
    }

    private func checkDeath() {
        guard !vitals.alive, hud.overlay == .none else { return }
        switch lastCause {
        case .cold: hud.deathCause = "Le froid t'a emporté"
        case .hunger: hud.deathCause = "La faim t'a emporté"
        case .wolf: hud.deathCause = "Les loups t'ont eu"
        case .bear: hud.deathCause = "Un ours t'a terrassé"
        }
        sleeping = false
        hud.sleeping = false
        hud.building = false
        save.deaths += 1
        hud.overlay = .dead
        sound.hurt()
    }

    /// Wakes up at the bed (or on the beach), with half of the gathered resources lost.
    func respawn() {
        guard let landmarks, let player, let r = renderer else { return }
        for (item, n) in inventory.items where !item.isTool && item != .furCoat {
            inventory[item] = n / 2
        }
        var p = landmarks.spawn
        if let s = save.respawn, s.count == 3 { p = float3(s[0], s[1], s[2]) }
        player.position = p + float3(0, 0.3, 0)
        player.velocity = .zero
        player.mode = .ground
        vitals = Vitals()
        vitals.health = 60
        vitals.food = max(vitals.food, 45)
        vitals.warmth = 70
        hungerWarned = false
        coldWarned = false
        wetTimer = 0
        if r.env.timeOfDay > 0.75 { save.day += 1 }
        if r.env.timeOfDay > 0.75 || r.env.timeOfDay < 0.25 { r.env.timeOfDay = 0.28 }
        creatures?.reset()
        hud.overlay = .none
        fade = 1
        showToast(RefugeToast(title: "Tu reprends connaissance", subtitle: "La moitié de tes réserves est perdue, tes outils sont restés",
                              symbol: "heart.fill", warning: true))
        refreshInventoryHUD()
        storeSave()
    }

    private func fearSources(landmarks: RefugeLandmarks) -> [float4] {
        var list: [float4] = []
        for piece in building.pieces where piece.kind.light > 0 {
            list.append(float4(piece.position, 6 + piece.kind.light * 10))
        }
        for i in save.towersLit where i < landmarks.towers.count {
            list.append(float4(landmarks.towers[i].position, 25))
        }
        return list
    }

    // MARK: Bag, crafting and gear

    func openBag(chest: Int?) {
        hud.chestID = chest
        hud.stations = stationsNear()
        refreshInventoryHUD()
        hud.overlay = .bag
        sound.click()
    }

    func closeOverlay() {
        hud.overlay = .none
        hud.chestID = nil
        storeSave()
    }

    private func stationsNear() -> Set<Recipe.Station> {
        guard let p = player?.position else { return [] }
        var set: Set<Recipe.Station> = []
        for piece in building.pieces where simd_distance(piece.position, p) < 4.5 {
            switch piece.kind {
            case .campfire: set.insert(.campfire)
            case .workbench: set.insert(.workbench)
            case .furnace: set.insert(.furnace)
            default: break
            }
        }
        return set
    }

    func canCraft(_ recipe: Recipe) -> Bool {
        guard inventory.has(recipe.cost) else { return false }
        if let station = recipe.station { return hud.stations.contains(station) }
        return true
    }

    func count(_ item: Item) -> Int { inventory[item] }

    func craft(_ recipe: Recipe) {
        guard canCraft(recipe), inventory.pay(recipe.cost) else { return }
        inventory.add(recipe.output, recipe.count)
        if recipe.output.isTool && save.equipped == nil { save.equipped = recipe.output }
        if recipe.output == .torch { torchFuel = 240 }
        sound.build()
        showPickup("+\(recipe.count) \(recipe.output.name.lowercased())")
        refreshInventoryHUD()
    }

    func equip(_ item: Item?) {
        if let item, inventory[item] == 0 { return }
        save.equipped = item
        sound.click()
        refreshInventoryHUD()
    }

    private func cycleTool() {
        let tools = inventory.tools
        guard !tools.isEmpty else { return }
        let order: [Item?] = [nil] + tools.map { Optional($0) }
        let i = order.firstIndex { $0 == save.equipped } ?? 0
        equip(order[(i + 1) % order.count])
    }

    /// Eats food, applies a bandage or puts the coat on and off.
    func use(_ item: Item) {
        guard inventory[item] > 0 else { return }
        switch item {
        case .furCoat:
            save.wearingCoat.toggle()
            sound.click()
        case .bandage:
            guard vitals.health < Vitals.maxHealth else { return }
            inventory[item] -= 1
            vitals.health = min(Vitals.maxHealth, vitals.health + 35)
            sound.gather()
        default:
            guard item.food > 0 else { return }
            inventory[item] -= 1
            vitals.food = min(Vitals.maxFood, vitals.food + item.food)
            if item == .rawMeat {
                vitals.health = max(1, vitals.health - 6)
                showPickup("La viande crue te tord l'estomac")
            }
            sound.eat()
        }
        if save.wearingCoat && inventory[.furCoat] == 0 { save.wearingCoat = false }
        refreshInventoryHUD()
    }

    func moveToChest(_ item: Item) {
        guard let id = hud.chestID, var piece = building.pieces.first(where: { $0.id == id }) else { return }
        let n = inventory[item]
        guard n > 0 else { return }
        var storage = piece.storage ?? Inventory()
        storage.add(item, n)
        inventory[item] = 0
        piece.storage = storage
        building.update(piece)
        if save.equipped == item { save.equipped = nil }
        if item == .furCoat { save.wearingCoat = false }
        sound.click()
        refreshInventoryHUD()
    }

    func takeFromChest(_ item: Item) {
        guard let id = hud.chestID, var piece = building.pieces.first(where: { $0.id == id }), var storage = piece.storage else { return }
        let n = storage[item]
        guard n > 0 else { return }
        storage[item] = 0
        inventory.add(item, n)
        piece.storage = storage
        building.update(piece)
        sound.click()
        refreshInventoryHUD()
    }

    private func refreshInventoryHUD() {
        let stacks = inventory.items.map { ItemStack(item: $0.0, count: $0.1) }
        if hud.stacks != stacks { hud.stacks = stacks }
        let tools = inventory.tools
        if hud.tools != tools { hud.tools = tools }
        if hud.equipped != save.equipped { hud.equipped = save.equipped }
        if hud.arrows != inventory[.arrow] { hud.arrows = inventory[.arrow] }
        if hud.coat != save.wearingCoat { hud.coat = save.wearingCoat }
        var chest: [ItemStack] = []
        if let id = hud.chestID, let piece = building.pieces.first(where: { $0.id == id }), let storage = piece.storage {
            chest = storage.items.map { ItemStack(item: $0.0, count: $0.1) }
        }
        if hud.chest != chest { hud.chest = chest }
    }

    private func describe(_ loot: [(Item, Int)]) -> String {
        loot.map { "+\($0.1) \($0.0.name.lowercased())" }.joined(separator: " · ")
    }

    private func missing(_ cost: [(Item, Int)]) -> String {
        var parts: [String] = []
        for (item, n) in cost where n > inventory[item] {
            parts.append("\(n - inventory[item]) \(item.name.lowercased())")
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Building

    func toggleBuild() {
        hud.building.toggle()
        buildRotation = 0
        placement = nil
        sound.click()
    }

    func selectPiece(_ kind: PieceKind) {
        hud.buildKind = kind
        buildRotation = 0
    }

    func rotatePiece() {
        guard hud.building else { return }
        buildRotation = (buildRotation + 1) % 4
        sound.click()
    }

    func placeFromButton() {
        input.press("use")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.input.release("use") }
    }

    private func placePiece() {
        guard let pl = placement else { return }
        guard pl.valid, inventory.pay(pl.piece.kind.cost) else {
            if let reason = pl.reason { showPickup(reason) }
            sound.click()
            return
        }
        building.add(pl.piece)
        platforms = building.platforms
        sound.build()
        renderer?.particles.burst(at: pl.piece.position + float3(0, 0.3, 0), count: 18, color: float3(0.6, 0.52, 0.42), speed: 2.5,
                                  size: 0.12, life: 0.9, gravity: 3, additive: false)
        refreshInventoryHUD()
    }

    func demolish() {
        guard hud.building, let player else { return }
        let fwd = float3(-sin(player.yaw), 0, -cos(player.yaw))
        guard let piece = building.nearest(to: player.position + fwd * 1.5, within: 3) else {
            showPickup("Rien à démonter ici")
            return
        }
        _ = building.remove(id: piece.id)
        for (item, n) in piece.kind.cost { inventory.add(item, max(1, n / 2)) }
        if let storage = piece.storage {
            for (item, n) in storage.items { inventory.add(item, n) }
        }
        openDoors.remove(piece.id)
        doorAnim[piece.id] = nil
        if let s = save.respawn, piece.kind == .bed, s.count == 3, simd_distance(float3(s[0], s[1], s[2]), piece.position) < 1.5 {
            save.respawn = nil
        }
        platforms = building.platforms
        sound.chop()
        showPickup("\(piece.kind.name) démonté · la moitié des matériaux récupérée")
        refreshInventoryHUD()
    }

    // MARK: Drawing

    private func buildObjects(r: WorldRenderer, landmarks: RefugeLandmarks, player: PlayerController) {
        let batch = r.objects
        batch.clear()
        let cam = r.camera.position
        let frustum = r.frustum
        let t = r.time
        let night = r.skyState.night

        // The castaway and the tool in hand.
        if hud.overlay != .title || ShotMode.isActive, let rig = save.wearingCoat ? rigCoat : rigPlain {
            let pose: CharacterPose = sleeping ? .sit : (swingTimer > 0 ? .work : player.pose)
            let hand = rig.draw(batch, position: player.position, yaw: player.yaw, pose: pose, phase: player.phase, time: t,
                                lean: player.lean)
            if let tool = save.equipped, let mesh = toolMeshes[tool], player.mode != .swim, !sleeping {
                let grip: float4x4
                switch tool {
                case .bow: grip = hand
                case .torch: grip = hand * .rotationX(-1.0)
                default: grip = hand * .rotationX(-.pi / 2)
                }
                batch.add(mesh, grip)
                if tool == .torch {
                    let tip = (grip * float4(0, 0.56, 0, 1)).xyz
                    let flicker = 0.85 + 0.15 * sin(t * 17) * sin(t * 11.3)
                    let k = (1.5 + night * 4) * flicker
                    batch.addGlow(mFlame, float4x4(translation: tip - float3(0, 0.08, 0)) * float4x4(uniformScale: 0.4),
                                  color: float4(k * 1.2, k * 0.55, k * 0.15, 0))
                    if frameCount % 2 == 0 { r.particles.flame(at: tip, scale: 0.35) }
                }
            }
        }

        // Buildings.
        for piece in building.pieces {
            guard simd_distance(piece.position, cam) < 450,
                  frustum.intersects(center: piece.position + float3(0, 1.5, 0), radius: 3),
                  let mesh = pieceMeshes[piece.kind] else { continue }
            let model = float4x4(translation: piece.position) * .rotationY(piece.yaw)
            batch.add(mesh, model)
            switch piece.kind {
            case .door:
                let open = doorAnim[piece.id] ?? 0
                batch.add(mDoorLeaf, model * float4x4(translation: float3(-0.6, 0, 0)) * .rotationY(open * 1.75))
            case .campfire:
                let flicker = 0.8 + 0.2 * sin(t * 13 + piece.x) * sin(t * 7.1)
                let k = (2.5 + night * 6) * flicker
                batch.addGlow(mFlame, model * float4x4(scale: float3(1.1, 1.3 + 0.2 * sin(t * 9), 1.1)),
                              color: float4(k * 1.2, k * 0.5, k * 0.12, 0))
            case .torchStand:
                let k = (1.5 + night * 4) * (0.85 + 0.15 * sin(t * 15 + piece.z))
                batch.addGlow(mFlame, float4x4(translation: piece.position + float3(0, 1.72, 0)) * float4x4(uniformScale: 0.45),
                              color: float4(k * 1.2, k * 0.55, k * 0.15, 0))
            case .furnace:
                let k = 1.2 + night * 2.5
                batch.addGlow(mFlame, model * float4x4(translation: float3(0, 0.2, -0.75)) * float4x4(scale: float3(0.9, 0.6, 0.3)),
                              color: float4(k * 1.2, k * 0.45, k * 0.1, 0))
            default:
                break
            }
        }

        // Building preview.
        if hud.building, let pl = placement, let mesh = pieceMeshes[pl.piece.kind] {
            let model = float4x4(translation: pl.piece.position) * .rotationY(pl.piece.yaw)
            let pulse = 0.55 + 0.15 * sin(t * 4)
            let c: float4 = pl.valid ? float4(0.3, 1.0, 0.5, 0) : float4(1.0, 0.3, 0.25, 0)
            batch.addGlow(mesh, model, color: c * pulse, alpha: 0.5)
        }

        // Signal fires on the summits, visible from very far away.
        for i in save.towersLit where i < landmarks.towers.count {
            let top = landmarks.towers[i].position + float3(0, 10.9, 0)
            guard simd_distance(top, cam) < 9000, frustum.intersects(center: top, radius: 6) else { continue }
            let flicker = 0.85 + 0.15 * sin(t * 11 + Float(i)) * sin(t * 6.3)
            let k = (4 + night * 18) * flicker
            batch.addGlow(mFlame, float4x4(translation: top) * float4x4(scale: float3(2.4, 3.2, 2.4)),
                          color: float4(k * 1.2, k * 0.5, k * 0.12, 0))
        }

        // Arrows in flight.
        for a in arrows {
            let v = a.velocity
            let yaw = atan2(-v.x, -v.z)
            let pitch = asin(clampf(v.y / max(simd_length(v), 1e-3), -1, 1))
            batch.add(mArrow, float4x4(translation: a.position) * .rotationY(yaw) * .rotationX(pitch), castsShadow: false)
        }

        // The rescue ship.
        if save.shipCalled {
            let m = shipTransform(landmarks: landmarks, time: t)
            let p = (m * float4(0, 4, 0, 1)).xyz
            if simd_distance(p, cam) < 6000 && frustum.intersects(center: p, radius: 16) { batch.add(mShip, m) }
        }

        creatures?.draw(batch, frustum: frustum, camera: cam)
    }

    private func emitFireParticles(r: WorldRenderer, landmarks: RefugeLandmarks, dt: Float) {
        guard dt > 0 else { return }
        fireTimer -= dt
        smokeTimer -= dt
        let cam = r.camera.position
        if fireTimer <= 0 {
            fireTimer = 0.05
            for piece in building.pieces where piece.kind.light > 0 && simd_distance(piece.position, cam) < 160 {
                switch piece.kind {
                case .campfire:
                    r.particles.flame(at: piece.position + float3(0, 0.1, 0), scale: 1)
                    r.particles.embers(at: piece.position + float3(0, 0.3, 0), intensity: 0.7)
                case .torchStand:
                    r.particles.flame(at: piece.position + float3(0, 1.75, 0), scale: 0.4)
                default:
                    break
                }
            }
            for i in save.towersLit where i < landmarks.towers.count {
                let top = landmarks.towers[i].position + float3(0, 10.9, 0)
                guard simd_distance(top, cam) < 700 else { continue }
                for _ in 0..<2 { r.particles.flame(at: top + float3(Float.random(in: -0.5...0.5), 0, Float.random(in: -0.5...0.5)), scale: 2.2) }
                r.particles.embers(at: top + float3(0, 1, 0), intensity: 1.2)
            }
        }
        if smokeTimer <= 0 {
            smokeTimer = 0.35
            for piece in building.pieces where (piece.kind == .campfire || piece.kind == .furnace) && simd_distance(piece.position, cam) < 300 {
                let top: Float = piece.kind == .furnace ? 2.3 : 0.8
                r.particles.smoke(at: piece.position + float3(0, top, 0), color: float3(0.6, 0.6, 0.62), size: 0.4, life: 5)
            }
            for i in save.towersLit where i < landmarks.towers.count {
                let top = landmarks.towers[i].position + float3(0, 12.5, 0)
                if simd_distance(top, cam) < 2500 {
                    r.particles.smoke(at: top, color: float3(0.45, 0.45, 0.48), size: 1.4, life: 9)
                }
            }
        }
    }

    // MARK: Audio and HUD

    private func updateAudio(r: WorldRenderer, world: WorldData, player: PlayerController) {
        let p = player.position
        if frameCount % 20 == 0 {
            var coast: Float = 0
            for i in 0..<8 {
                let a = Float(i) / 8 * 2 * .pi
                if world.height(x: p.x + cos(a) * 50, z: p.z + sin(a) * 50) < 0 { coast += 1 / 8 }
            }
            sound.waves = min(coast * 1.4, 1) * (player.mode == .swim ? 1 : 0.8)
        }
        let night = r.skyState.night
        sound.wind = clampf(0.2 + max(0, p.y) / 500 + r.env.windStrength * 0.15 - (sheltered ? 0.15 : 0), 0, 1)
        sound.rain = r.env.snowCover > 0.5 ? r.env.rain * 0.25 : r.env.rain
        let b = world.biome(x: p.x, z: p.z)
        sound.birds = (1 - night) * (1 - r.env.rain) * (0.15 + b.z * 0.5)
        sound.crickets = night * 0.2 * (1 - r.env.rain)
        sound.music = hud.overlay == .title ? 0.75 : (sleeping ? 0.2 : 0.35)
    }

    private func publishHUD(r: WorldRenderer, landmarks: RefugeLandmarks, player: PlayerController) {
        func update<T: Equatable>(_ key: ReferenceWritableKeyPath<RefugeHUDState, T>, _ value: T) {
            if hud[keyPath: key] != value { hud[keyPath: key] = value }
        }
        func close(_ key: ReferenceWritableKeyPath<RefugeHUDState, Float>, _ value: Float) {
            if abs(hud[keyPath: key] - value) > 0.004 { hud[keyPath: key] = value }
        }
        close(\.health, vitals.health / Vitals.maxHealth)
        close(\.food, vitals.food / Vitals.maxFood)
        close(\.warmth, vitals.warmth / Vitals.maxWarmth)
        close(\.stamina, player.stamina / max(player.maxStamina, 1))
        update(\.staminaVisible, player.stamina < player.maxStamina * 0.98 || player.mode == .climb)
        update(\.temperature, Int(temperature.rounded()))
        update(\.sheltered, sheltered)
        update(\.nearFire, heat > 0.2)
        update(\.wet, wetTimer > 0)
        update(\.mode, player.mode)
        update(\.day, save.day)
        update(\.towersLit, save.towersLit.count)
        update(\.hostile, creatures?.hostileNearby ?? false)
        let flash = Double(hurtFlash)
        if abs(hud.hurt - flash) > 0.02 { hud.hurt = flash }

        var promptText: String?
        var hintText: String?
        if hud.overlay == .none && !sleeping {
            if hud.building {
                update(\.buildValid, placement?.valid ?? false)
                update(\.buildReason, placement?.reason)
            } else if let focus {
                let p = prompt(for: focus)
                promptText = p.title
                hintText = p.hint
            }
        }
        update(\.prompt, promptText)
        update(\.hint, hintText)

        let tod = r.env.timeOfDay * 24
        let hours = Int(tod), minutes = Int((tod - Float(hours)) * 60) / 10 * 10
        update(\.clock, "\(hours) h \(minutes < 10 ? "0" : "")\(minutes)")

        let camera = r.camera
        let heading = atan2(camera.flatForward.x, -camera.flatForward.z)
        hud.heading = heading
        var markers: [CompassMarker] = []
        func add(_ id: String, _ p: float3, _ symbol: String, _ color: Color) {
            let d = p.xz - camera.position.xz
            let bearing = atan2(d.x, -d.y)
            let rel = angleDelta(heading, bearing)
            if abs(rel) < 1.4 { markers.append(CompassMarker(id: id, angle: rel, symbol: symbol, color: color, distance: simd_length(d))) }
        }
        for (i, tower) in landmarks.towers.enumerated() {
            let lit = save.towersLit.contains(i)
            add("t\(i)", tower.position, lit ? "flame.fill" : "flame", lit ? .orange : .white)
        }
        add("wreck", landmarks.wreck.position, save.shipCalled ? "sailboat.fill" : "sailboat", save.shipCalled ? Color.yellow : Color.white.opacity(0.8))
        if let s = save.respawn, s.count == 3 { add("bed", float3(s[0], s[1], s[2]), "bed.double.fill", .mint) }
        for (i, c) in landmarks.cabins.enumerated() where !save.cabinsSearched.contains(i) && simd_distance(c.position.xz, player.position.xz) < 600 {
            add("c\(i)", c.position, "house.fill", .brown)
        }
        if hud.markers != markers { hud.markers = markers }
    }

    func showToast(_ t: RefugeToast) {
        if hud.toast == nil {
            hud.toast = t
            toastTimer = 4.5
        } else {
            toastQueue.append(t)
        }
    }

    private func showPickup(_ text: String) {
        guard !text.isEmpty else { return }
        hud.pickup = text
        pickupTimer = 2.4
    }

    private func tickMessages(_ dt: Float) {
        if hud.toast != nil {
            toastTimer -= dt
            if toastTimer <= 0 { hud.toast = nil; toastTimer = 0.4 }
        } else if !toastQueue.isEmpty && hud.overlay == .none {
            toastTimer -= dt
            if toastTimer <= 0 {
                hud.toast = toastQueue.removeFirst()
                toastTimer = 4.5
            }
        }
        if hud.pickup != nil {
            pickupTimer -= dt
            if pickupTimer <= 0 { hud.pickup = nil }
        }
    }

    // MARK: Save

    func storeSave() {
        guard let player, let r = renderer, !ShotMode.isActive, save.started else { return }
        var p = player.position
        if player.mode == .swim || player.mode == .air { p = player.lastSafe }
        save.position = [p.x, p.y, p.z]
        save.yaw = player.yaw
        save.timeOfDay = r.env.timeOfDay
        save.vitals = vitals
        save.inventory = inventory
        save.pieces = building.pieces
        save.openDoors = Array(openDoors)
        save.removedProps = Array(r.props.removed)
        save.store()
        hud.hasSave = true
    }

    // MARK: Screenshots

    private func applyShotPreset(_ n: Int) {
        guard let r = renderer, let landmarks, let player, let world else { return }
        r.env.rain = 0
        r.env.cloudCover = 0.35
        var cam = r.camera
        switch n {
        case 2:
            // A small camp at dusk.
            r.env.timeOfDay = 0.8
            let c = landmarks.spawn + float3(0, 0, 0)
            let fire = Piece(id: 0, kind: .campfire, x: c.x + 2, y: world.height(x: c.x + 2, z: c.z - 3), z: c.z - 3, yaw: 0)
            building.add(fire)
            player.position = c
            cam.position = c + float3(-5, 3, 5)
            cam.look(at: c + float3(2, 0.5, -3))
        case 3:
            // A signal tower on its summit.
            r.env.timeOfDay = 0.42
            if let tower = landmarks.towers.first {
                save.towersLit = [0]
                let away = simd_normalize(tower.position.xz - landmarks.spawn.xz + 1e-4)
                let p = tower.position.xz - away * 26
                player.position = float3(p.x, world.height(x: p.x, z: p.y), p.y)
                cam.position = player.position + float3(0, 4, 0) - float3(away.x, 0, away.y) * 6
                cam.look(at: tower.position + float3(0, 8, 0))
            }
        default:
            // The wreck at sunrise.
            r.env.timeOfDay = 0.29
            let w = landmarks.wreck.position
            cam.position = landmarks.spawn + float3(0, 4, 0) + simd_normalize(landmarks.spawn - w + 1e-4) * 10
            cam.look(at: w + float3(0, 1.5, 0))
        }
        r.camera = cam
        r.playerPosition = player.position
    }
}
