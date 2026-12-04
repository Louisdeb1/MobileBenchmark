import GameController
import MetalKit
import QuartzCore
import simd
import SwiftUI

/// Touch aim stick output, shared between SwiftUI and the game loop.
final class AimInput {
    var vector = float2.zero
}

/// Owns the arena, the renderer and the audio, and runs one frame at a time.
final class PrismeGame {
    let input = InputState()
    let aim = AimInput()
    let audio = PrismeAudio()
    let hud = PrismeHUDState()
    let settings = PrismeSettings.shared
    private let renderer: PrismeRenderer?
    private(set) var arena = Arena(mode: .classic)
    private var lastTime: CFTimeInterval = 0
    private var demoTimer: Float = 0.5
    private var demoRandom = SeededRandom(seed: 9)
    private var weaponLevel = 0
    private var toastTimer: Float = 0
    private var fpsFrames = 0
    private var fpsClock: CFTimeInterval = 0
    private var frameCount = 0
    private var resultDelay: Float = -1

    init() {
        if let gpu = GPU() {
            renderer = PrismeRenderer(gpu: gpu, outputFormat: .bgra8Unorm_srgb)
        } else {
            renderer = nil
        }
        arena.over = true
        arena.alive = false
        ShotMode.reset()
    }

    // MARK: Flow

    func start(_ mode: ArenaMode) {
        arena = Arena(mode: mode)
        weaponLevel = 0
        resultDelay = -1
        hud.mode = mode
        hud.result = nil
        hud.toast = nil
        hud.overlay = .playing
        audio.start()
        audio.launch()
        publish(force: true)
    }

    func pause() {
        guard hud.overlay == .playing else { return }
        hud.overlay = .paused
        audio.click()
    }

    func resume() {
        guard hud.overlay == .paused else { return }
        hud.overlay = .playing
        lastTime = 0
    }

    func quitToTitle() {
        arena.over = true
        arena.alive = false
        arena.enemies.removeAll()
        arena.bullets.removeAll()
        arena.geoms.removeAll()
        hud.overlay = .title
        hud.toast = nil
    }

    // MARK: Frame

    func frame(view: MTKView) {
        let now = CACurrentMediaTime()
        var dt = lastTime == 0 ? Float(1.0 / 60) : Float(now - lastTime)
        dt = min(max(dt, 1.0 / 240), 1.0 / 20)
        lastTime = now
        frameCount += 1
        if frameCount % 30 == 0 { applySettings() }
        countFPS(now)

        var f = input.poll()
        if ShotMode.isActive { f.move = shotStep() }
        switch hud.overlay {
        case .playing:
            if input.consume("pause") {
                pause()
            } else {
                let bomb = input.consume("bomb")
                arena.update(dt: dt, move: f.move, aim: aimVector(), bomb: bomb)
                handleEvents()
                publish(force: false)
            }
        case .paused:
            if input.consume("pause") { resume() }
        case .title:
            demo(dt: dt)
        case .gameOver:
            arena.update(dt: dt, move: .zero, aim: .zero, bomb: false)
        }
        if resultDelay > 0 {
            resultDelay -= dt
            if resultDelay <= 0 { hud.overlay = .gameOver }
        }
        if toastTimer > 0 {
            toastTimer -= dt
            if toastTimer <= 0 { hud.toast = nil }
        }
        input.endFrame()
        audio.intensity = hud.overlay == .playing ? max(0.12, arena.intensity) : 0
        audio.playing = hud.overlay == .playing || hud.overlay == .paused

        guard let renderer else { return }
        let size = view.drawableSize
        if size.height > 0 { renderer.aspect = Float(size.width / size.height) }
        let frameDt: Float = hud.overlay == .paused ? 0 : dt
        renderer.bloom = Float(settings.bloom)
        renderer.build(arena, dt: frameDt, showPlayer: hud.overlay != .title,
                       aimMarker: simd_length(arena.aim) > 0.1, shake: settings.shake)
        renderer.render(in: view)
    }

    /// CI screenshots: 1 title, 2 a busy arena, 3 the pause menu. Returns the autopilot's movement.
    private func shotStep() -> float2 {
        let index = ShotMode.index ?? 1
        if frameCount == 2 && index >= 2 {
            start(.classic)
            arena.time = 110
        }
        if hud.overlay == .playing || hud.overlay == .paused {
            arena.invulnerable = 1000
            settings.autoAim = true
        }
        if index == 3 && frameCount == 300 { pause() }
        if frameCount > (index == 1 ? 120 : 420) { ShotMode.markReady() }
        let t = Float(frameCount) / 60
        return float2(cos(t * 0.7), sin(t * 1.1)) * 0.8
    }

    private func applySettings() {
        audio.musicVolume = Float(settings.music)
        audio.effectsVolume = Float(settings.effects)
    }

    private func countFPS(_ now: CFTimeInterval) {
        fpsFrames += 1
        if now - fpsClock >= 1 {
            if settings.showFPS { hud.fps = fpsFrames }
            fpsFrames = 0
            fpsClock = now
        }
    }

    /// Touch stick, then keyboard IJKL, then the pad's right stick, then optional auto-aim.
    private func aimVector() -> float2 {
        var v = aim.vector
        var k = float2.zero
        if input.isHeld("aimUp") { k.y += 1 }
        if input.isHeld("aimDown") { k.y -= 1 }
        if input.isHeld("aimLeft") { k.x -= 1 }
        if input.isHeld("aimRight") { k.x += 1 }
        if k != .zero { v = simd_normalize(k) }
        if let pad = GCController.current?.extendedGamepad {
            let r = float2(pad.rightThumbstick.xAxis.value, pad.rightThumbstick.yAxis.value)
            if simd_length(r) > 0.3 { v = r }
        }
        if simd_length(v) < 0.25 && settings.autoAim, let target = nearestEnemy(within: 30) {
            v = simd_normalize(target - arena.player)
        }
        return v
    }

    private func nearestEnemy(within range: Float) -> float2? {
        var best: (Float, float2)?
        for e in arena.enemies where !e.dead && e.spawn <= 0 {
            let d = simd_length(e.pos - arena.player)
            if d < range && (best == nil || d < best!.0) { best = (d, e.pos) }
        }
        return best?.1
    }

    /// The title screen keeps the grid alive with fireworks.
    private func demo(dt: Float) {
        demoTimer -= dt
        if demoTimer <= 0 {
            demoTimer = demoRandom.float(0.4, 1.3)
            let p = float2(demoRandom.float(-1, 1), demoRandom.float(-1, 1)) * (Arena.half - 6)
            let kind = EnemyKind.allCases[demoRandom.int(EnemyKind.allCases.count)]
            arena.burst(at: p, color: kind.color, count: 50, speed: 26)
            arena.grid.impulse(at: p, radius: 10, strength: 22)
        }
        arena.update(dt: dt, move: .zero, aim: .zero, bomb: false)
    }

    // MARK: Events

    private func handleEvents() {
        for event in arena.events {
            switch event {
            case .shot:
                audio.shot()
            case .hit:
                audio.hit()
            case .explode(let kind):
                audio.explode(kind)
            case .geom(let m):
                audio.geom(m)
            case .death:
                audio.death()
                if arena.mode == .timed {
                    show("Quinze secondes perdues", "Chaque collision coûte du temps.", .orange)
                } else if arena.lives > 0 {
                    show(arena.lives == 1 ? "Dernier vaisseau" : "\(arena.lives) vaisseaux restants",
                         "Le multiplicateur est divisé par deux.", .orange)
                }
            case .bomb:
                audio.bomb()
            case .wellBurst:
                audio.wellBurst()
            case .extraLife:
                audio.reward()
                show("Vaisseau supplémentaire", "Prochain à \(groupedNumber(nextThreshold(75_000))) points.", .green)
            case .extraBomb:
                audio.reward()
                show("Bombe supplémentaire", "Espace, ou le bouton rond, pour tout effacer.", .green)
            case .newEnemy(let kind):
                audio.newEnemy()
                show(kind.name, kind.hint, kind.uiColor)
            case .gameOver:
                finish()
            }
        }
        if arena.weaponLevel != weaponLevel && !arena.over {
            weaponLevel = arena.weaponLevel
            audio.reward()
            show(weaponLevel == 1 ? "Tir triple" : "Tir en éventail",
                 weaponLevel == 1 ? "Une minute tenue. Le canon s'élargit." : "Deux minutes et demie. Feu à cinq branches.",
                 Color(red: 1, green: 0.8, blue: 0.4))
        }
    }

    private func nextThreshold(_ step: Int) -> Int { (arena.score / step + 1) * step }

    private func show(_ title: String, _ text: String, _ color: Color) {
        hud.toast = PrismeToast(title: title, text: text.frenchSpacing, color: color)
        toastTimer = 4
    }

    private func finish() {
        audio.gameOver()
        let record = hud.record(arena.score, mode: arena.mode)
        hud.result = PrismeResult(mode: arena.mode, score: arena.score, kills: arena.kills, seconds: Int(arena.time),
                                  multiplier: arena.multiplier, best: hud.best(arena.mode), record: record)
        publish(force: true)
        resultDelay = 1.6
    }

    private func publish(force: Bool) {
        let a = arena
        if force || hud.score != a.score { hud.score = a.score }
        if force || hud.multiplier != a.multiplier { hud.multiplier = a.multiplier }
        if force || hud.lives != a.lives { hud.lives = a.lives }
        if force || hud.bombs != a.bombs { hud.bombs = a.bombs }
        let t = Int(a.timeLeft.rounded(.up))
        if force || hud.timeLeft != t { hud.timeLeft = t }
    }
}

func groupedNumber(_ n: Int) -> String {
    n.formatted(.number.grouping(.automatic).locale(Locale(identifier: "fr_FR")))
}
