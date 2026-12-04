import Foundation
import simd

/// The enemies of the arena. Each one has its own shape, colour and way of moving.
enum EnemyKind: Int, CaseIterable {
    case shard, spindle, bramble, sprig, prism, well, swarm

    var name: String {
        switch self {
        case .shard: return "Éclat"
        case .spindle: return "Fuseau"
        case .bramble: return "Ronce"
        case .sprig: return "Brindille"
        case .prism: return "Prisme"
        case .well: return "Puits"
        case .swarm: return "Essaim"
        }
    }

    var hint: String {
        switch self {
        case .shard: return "Il fonce droit sur vous, sans détour."
        case .spindle: return "Il ondule pour éviter vos tirs et accélère quand il vous voit."
        case .bramble: return "Il rebondit sur les murs. Abattu, il se fend en trois brindilles."
        case .sprig: return "Petite et rapide, elle vous poursuit."
        case .prism: return "Il esquive les tirs qui lui arrivent dessus. Visez où il va."
        case .well: return "Il attire tout : vous, vos tirs, les autres ennemis. Trop nourri, il éclate."
        case .swarm: return "Une nuée qui s'échappe d'un puits rassasié."
        }
    }

    var color: float3 {
        switch self {
        case .shard: return float3(0.25, 0.85, 1.0)
        case .spindle: return float3(1.0, 0.25, 0.75)
        case .bramble: return float3(1.0, 0.55, 0.12)
        case .sprig: return float3(1.0, 0.75, 0.25)
        case .prism: return float3(0.95, 0.95, 1.0)
        case .well: return float3(0.55, 0.3, 1.0)
        case .swarm: return float3(0.35, 1.0, 0.45)
        }
    }

    var radius: Float {
        switch self {
        case .shard: return 1.1
        case .spindle: return 1.0
        case .bramble: return 1.3
        case .sprig: return 0.6
        case .prism: return 1.15
        case .well: return 1.6
        case .swarm: return 0.55
        }
    }

    var speed: Float {
        switch self {
        case .shard: return 9
        case .spindle: return 14
        case .bramble: return 10
        case .sprig: return 15
        case .prism: return 11
        case .well: return 2
        case .swarm: return 17
        }
    }

    var score: Int {
        switch self {
        case .shard: return 50
        case .spindle: return 100
        case .bramble: return 75
        case .sprig: return 25
        case .prism: return 150
        case .well: return 300
        case .swarm: return 30
        }
    }

    var health: Int { self == .well ? 14 : 1 }

    var drops: Int {
        switch self {
        case .shard, .bramble: return 1
        case .spindle: return 2
        case .sprig, .swarm: return 0
        case .prism: return 3
        case .well: return 8
        }
    }
}

struct Enemy {
    var kind: EnemyKind
    var pos: float2
    var vel = float2.zero
    var angle: Float = 0
    var spin: Float = 0
    var hp: Int
    var spawn: Float = 0.8
    var phase: Float = 0
    var size: Float = 1
    var hitFlash: Float = 0
    var dead = false

    var radius: Float { kind.radius * size }
}

struct Bullet {
    var pos: float2
    var vel: float2
    var life: Float
}

struct Geom {
    var pos: float2
    var vel: float2
    var life: Float
    var angle: Float
}

struct Spark {
    var pos: float2
    var vel: float2
    var life: Float
    var maxLife: Float
    var color: float3
    var length: Float
}

enum ArenaMode: Int {
    case classic, timed

    var label: String { self == .classic ? "Classique" : "Trois minutes" }
}

/// What happened during a step, for sound and messages.
enum ArenaEvent {
    case shot
    case explode(EnemyKind)
    case hit
    case geom(Int)
    case death
    case bomb
    case extraLife
    case extraBomb
    case newEnemy(EnemyKind)
    case wellBurst
    case gameOver
}

// MARK: - Spring grid

/// The background mesh: points tied to their rest position and to their neighbours.
final class SpringGrid {
    let cols: Int
    let rows: Int
    private(set) var pos: [float2]
    private var vel: [float2]
    let rest: [float2]

    init(half: float2, spacing: Float) {
        cols = Int((half.x * 2 / spacing).rounded()) + 1
        rows = Int((half.y * 2 / spacing).rounded()) + 1
        var r: [float2] = []
        for j in 0..<rows {
            for i in 0..<cols {
                r.append(float2(-half.x + Float(i) * spacing, -half.y + Float(j) * spacing))
            }
        }
        rest = r
        pos = r
        vel = Array(repeating: .zero, count: r.count)
    }

    func point(_ i: Int, _ j: Int) -> float2 { pos[j * cols + i] }

    func displacement(_ i: Int, _ j: Int) -> Float { simd_length(pos[j * cols + i] - rest[j * cols + i]) }

    /// Positive strength pushes outward, negative pulls inward.
    func impulse(at p: float2, radius: Float, strength: Float) {
        let r2 = radius * radius
        for k in pos.indices {
            let d = pos[k] - p
            let l2 = simd_length_squared(d)
            if l2 > r2 || l2 < 1e-6 { continue }
            let l = l2.squareRoot()
            vel[k] += d / l * strength * (1 - l / radius)
        }
    }

    func update(dt: Float) {
        let steps = 2
        let h = dt / Float(steps)
        let keep = exp(-4 * h)
        for _ in 0..<steps {
            for j in 1..<(rows - 1) {
                for i in 1..<(cols - 1) {
                    let k = j * cols + i
                    let avg = (pos[k - 1] + pos[k + 1] + pos[k - cols] + pos[k + cols]) * 0.25
                    let f = (rest[k] - pos[k]) * 14 + (avg - pos[k]) * 90
                    vel[k] = (vel[k] + f * h) * keep
                }
            }
            for k in pos.indices { pos[k] += vel[k] * h }
        }
    }
}

// MARK: - Arena

/// The whole simulation of one game.
final class Arena {
    static let half = float2(52, 32)

    let mode: ArenaMode
    let grid = SpringGrid(half: Arena.half, spacing: 2)
    var player = float2.zero
    var playerVel = float2.zero
    var playerAngle: Float = .pi / 2
    var aim = float2(0, 1)
    var alive = true
    var invulnerable: Float = 2
    var respawnTimer: Float = 0
    var enemies: [Enemy] = []
    var bullets: [Bullet] = []
    var geoms: [Geom] = []
    var sparks: [Spark] = []
    var score = 0
    var multiplier = 1
    var lives = 3
    var bombs = 3
    var time: Float = 0
    var timeLeft: Float = 180
    var over = false
    var shake: Float = 0
    var flash: Float = 0
    var kills = 0
    var events: [ArenaEvent] = []
    private var fireTimer: Float = 0
    private var spawnTimer: Float = 1.5
    private var nextLife = 75_000
    private var nextBomb = 100_000
    private var seen: Set<EnemyKind> = []
    private var rng = SeededRandom(seed: UInt64(Date().timeIntervalSince1970 * 1000) & 0xFFFF_FFFF)

    init(mode: ArenaMode) {
        self.mode = mode
        if mode == .timed {
            lives = 0
            bombs = 0
        }
    }

    /// Weapon power grows with survival time.
    var weaponLevel: Int { time < 60 ? 0 : (time < 150 ? 1 : 2) }

    /// 0…1, how hard the arena currently pushes.
    var intensity: Float { min(1, time / 240) }

    // MARK: Step

    func update(dt: Float, move: float2, aim aimInput: float2, bomb: Bool) {
        events.removeAll(keepingCapacity: true)
        shake = max(0, shake - dt * 2.5)
        flash = max(0, flash - dt * 3)
        grid.update(dt: dt)
        updateSparks(dt: dt)
        if over { return }
        time += dt
        if mode == .timed {
            timeLeft -= dt
            if timeLeft <= 0 {
                timeLeft = 0
                finish()
                return
            }
        }
        updatePlayer(dt: dt, move: move, aimInput: aimInput)
        if bomb { useBomb() }
        updateBullets(dt: dt)
        updateEnemies(dt: dt)
        updateGeoms(dt: dt)
        collide()
        enemies.removeAll { $0.dead }
        direct(dt: dt)
        rewards()
    }

    private func finish() {
        over = true
        events.append(.gameOver)
    }

    // MARK: Player

    private func updatePlayer(dt: Float, move: float2, aimInput: float2) {
        if !alive {
            respawnTimer -= dt
            if respawnTimer <= 0 {
                if mode == .classic && lives <= 0 {
                    finish()
                } else {
                    respawn()
                }
            }
            return
        }
        invulnerable = max(0, invulnerable - dt)
        var target = move * 26
        for e in enemies where e.kind == .well && e.spawn <= 0 {
            let d = e.pos - player
            let l = simd_length(d)
            let reach: Float = 16 * e.size
            if l < reach && l > 0.1 {
                let pull: Float = 9 * e.size * (1 - l / reach)
                target += d / l * pull
            }
        }
        playerVel += (target - playerVel) * (1 - exp(-14 * dt))
        player += playerVel * dt
        let lim = Arena.half - 0.9
        player = simd_clamp(player, -lim, lim)
        if simd_length(move) > 0.1 { playerAngle = atan2(playerVel.y, playerVel.x) }
        if simd_length(playerVel) > 6 && Int(time * 60) % 2 == 0 {
            let back = -simd_normalize(playerVel)
            sparks.append(Spark(pos: player + back * 0.9, vel: back * 8 + randomDir() * 2, life: 0.35, maxLife: 0.35,
                                color: float3(1.0, 0.6, 0.2), length: 0.6))
        }

        if simd_length(aimInput) > 0.25 {
            aim = simd_normalize(aimInput)
            fireTimer -= dt
            while fireTimer <= 0 {
                fireTimer += 1.0 / 11
                fire()
            }
        } else {
            fireTimer = max(fireTimer - dt, 0)
        }
    }

    private func fire() {
        let base = atan2(aim.y, aim.x)
        let spreads: [Float]
        switch weaponLevel {
        case 0: spreads = [0, 0]
        case 1: spreads = [-0.07, 0, 0.07]
        default: spreads = [-0.16, -0.07, 0, 0.07, 0.16]
        }
        let perp = float2(-aim.y, aim.x)
        for (k, s) in spreads.enumerated() {
            let a = base + s
            let dir = float2(cos(a), sin(a))
            var offset: Float = 0
            if weaponLevel == 0 { offset = k == 0 ? -0.35 : 0.35 }
            bullets.append(Bullet(pos: player + aim * 1.2 + perp * offset, vel: dir * 72, life: 1.2))
        }
        events.append(.shot)
    }

    private func respawn() {
        alive = true
        invulnerable = 2.5
        player = .zero
        playerVel = .zero
        for i in enemies.indices where simd_length(enemies[i].pos) < 16 {
            enemies[i].dead = true
            burst(at: enemies[i].pos, color: enemies[i].kind.color, count: 12, speed: 18)
        }
        grid.impulse(at: .zero, radius: 14, strength: 25)
    }

    private func die() {
        alive = false
        respawnTimer = 2.2
        shake = 1.2
        flash = 0.8
        multiplier = max(1, multiplier / 2)
        if mode == .classic {
            lives -= 1
        } else {
            timeLeft = max(0, timeLeft - 15)
        }
        burst(at: player, color: float3(1, 1, 1), count: 160, speed: 45)
        burst(at: player, color: float3(1.0, 0.6, 0.2), count: 120, speed: 30)
        grid.impulse(at: player, radius: 20, strength: 60)
        for i in enemies.indices {
            enemies[i].dead = true
            burst(at: enemies[i].pos, color: enemies[i].kind.color, count: 10, speed: 14)
        }
        bullets.removeAll()
        events.append(.death)
    }

    private func useBomb() {
        guard alive, bombs > 0 else { return }
        bombs -= 1
        flash = 1
        shake = 1
        for i in enemies.indices {
            enemies[i].dead = true
            burst(at: enemies[i].pos, color: enemies[i].kind.color, count: 22, speed: 26)
        }
        for k in 0..<64 {
            let a = Float(k) / 64 * 2 * .pi
            let d = float2(cos(a), sin(a))
            sparks.append(Spark(pos: player + d, vel: d * 70, life: 0.7, maxLife: 0.7, color: float3(1, 0.95, 0.8), length: 2.5))
        }
        grid.impulse(at: player, radius: 40, strength: 80)
        events.append(.bomb)
    }

    // MARK: Bullets

    private func updateBullets(dt: Float) {
        let wells = enemies.filter { $0.kind == .well && $0.spawn <= 0 }
        var i = 0
        while i < bullets.count {
            var b = bullets[i]
            for w in wells {
                let d = w.pos - b.pos
                let l = simd_length(d)
                let reach: Float = 12 * w.size
                if l < reach && l > 0.1 {
                    let pull: Float = 140 * dt * w.size
                    b.vel += d / l * pull
                }
            }
            b.pos += b.vel * dt
            b.life -= dt
            let out = abs(b.pos.x) > Arena.half.x || abs(b.pos.y) > Arena.half.y
            if out {
                let p = simd_clamp(b.pos, -Arena.half, Arena.half)
                burst(at: p, color: float3(1.0, 0.85, 0.45), count: 3, speed: 12)
                grid.impulse(at: p, radius: 3, strength: 4)
            }
            if out || b.life <= 0 {
                bullets.swapAt(i, bullets.count - 1)
                bullets.removeLast()
            } else {
                bullets[i] = b
                i += 1
            }
        }
    }

    // MARK: Enemies

    private func updateEnemies(dt: Float) {
        for i in enemies.indices {
            var e = enemies[i]
            e.hitFlash = max(0, e.hitFlash - dt * 6)
            e.angle += e.spin * dt
            e.phase += dt
            if e.spawn > 0 {
                e.spawn -= dt
                enemies[i] = e
                continue
            }
            let toPlayer = alive ? player - e.pos : -e.pos
            let dist = max(simd_length(toPlayer), 0.01)
            let dir = toPlayer / dist
            var desired = e.vel
            var response: Float = 3
            switch e.kind {
            case .shard:
                desired = dir * e.kind.speed
            case .spindle:
                let perp = float2(-dir.y, dir.x)
                let weave: float2 = perp * (sin(e.phase * 5) * 0.9)
                let rush: Float = dist < 18 ? 1.25 : 1
                desired = (dir + weave) * (e.kind.speed * rush)
                response = 4
            case .bramble:
                if simd_length(e.vel) < 1 { e.vel = randomDir() * e.kind.speed }
                desired = simd_normalize(e.vel) * e.kind.speed
            case .sprig, .swarm:
                desired = simd_normalize(dir + randomDir() * 0.35) * e.kind.speed
                response = 5
            case .prism:
                desired = dir * e.kind.speed
                if let dodge = threat(to: e) { desired += dodge * 26 }
                response = 6
            case .well:
                desired = dir * e.kind.speed
                response = 1
                grid.impulse(at: e.pos, radius: 7 * e.size, strength: -18 * dt * e.size)
            }
            e.vel += (desired - e.vel) * (1 - exp(-response * dt))
            e.pos += e.vel * dt
            let lim = Arena.half - e.radius
            if abs(e.pos.x) > lim.x { e.pos.x = min(max(e.pos.x, -lim.x), lim.x); e.vel.x = -e.vel.x }
            if abs(e.pos.y) > lim.y { e.pos.y = min(max(e.pos.y, -lim.y), lim.y); e.vel.y = -e.vel.y }
            if e.kind == .spindle || e.kind == .shard { e.angle = atan2(e.vel.y, e.vel.x) }
            enemies[i] = e
        }
        // Wells swallow the enemies that touch them and burst when overfed.
        for w in enemies.indices where enemies[w].kind == .well && enemies[w].spawn <= 0 && !enemies[w].dead {
            for j in enemies.indices where j != w && !enemies[j].dead && enemies[j].kind != .well && enemies[j].spawn <= 0 {
                if simd_length(enemies[j].pos - enemies[w].pos) < enemies[w].radius + enemies[j].radius {
                    enemies[j].dead = true
                    enemies[w].hp += 2
                    enemies[w].size = min(2.2, enemies[w].size + 0.08)
                    burst(at: enemies[j].pos, color: EnemyKind.well.color, count: 8, speed: 8)
                }
            }
            if enemies[w].hp > 30 {
                enemies[w].dead = true
                let c = enemies[w].pos
                for _ in 0..<10 { addEnemy(.swarm, at: c + randomDir() * 2, delay: 0.1) }
                burst(at: c, color: EnemyKind.well.color, count: 80, speed: 30)
                grid.impulse(at: c, radius: 16, strength: 40)
                events.append(.wellBurst)
            }
        }
        // Keep enemies from piling into one point.
        let n = enemies.count
        if n > 1 {
            for i in 0..<(n - 1) where enemies[i].spawn <= 0 && enemies[i].kind != .well {
                for j in (i + 1)..<n where enemies[j].spawn <= 0 && enemies[j].kind != .well {
                    let d = enemies[j].pos - enemies[i].pos
                    let l = simd_length(d)
                    let minD = (enemies[i].radius + enemies[j].radius) * 0.9
                    if l < minD && l > 1e-3 {
                        let push = d / l * (minD - l) * 0.5
                        enemies[i].pos -= push
                        enemies[j].pos += push
                    }
                }
            }
        }
    }

    /// Sideways escape direction for a prism if a bullet is about to hit it.
    private func threat(to e: Enemy) -> float2? {
        var best: (Float, float2)?
        for b in bullets {
            let rel = e.pos - b.pos
            let dist = simd_length(rel)
            if dist > 9 { continue }
            let speed = simd_length(b.vel)
            guard speed > 1 else { continue }
            let dir = b.vel / speed
            let ahead = simd_dot(rel, dir)
            if ahead < 0 { continue }
            let side = rel - dir * ahead
            if simd_length(side) > 2.6 { continue }
            if best == nil || dist < best!.0 {
                let perp = simd_length(side) > 0.01 ? simd_normalize(side) : float2(-dir.y, dir.x)
                best = (dist, perp)
            }
        }
        return best?.1
    }

    // MARK: Collisions

    private func collide() {
        var i = 0
        while i < bullets.count {
            var hit = false
            for k in enemies.indices where !enemies[k].dead && enemies[k].spawn <= 0 {
                let e = enemies[k]
                if simd_length_squared(e.pos - bullets[i].pos) < (e.radius + 0.4) * (e.radius + 0.4) {
                    hit = true
                    enemies[k].hp -= 1
                    enemies[k].hitFlash = 1
                    let knock: Float = e.kind == .well ? 0.5 : 4
                    enemies[k].vel += simd_normalize(bullets[i].vel) * knock
                    if enemies[k].hp <= 0 {
                        kill(k)
                    } else {
                        burst(at: bullets[i].pos, color: e.kind.color, count: 4, speed: 10)
                        events.append(.hit)
                    }
                    break
                }
            }
            if hit {
                bullets.swapAt(i, bullets.count - 1)
                bullets.removeLast()
            } else {
                i += 1
            }
        }
        guard alive, invulnerable <= 0 else { return }
        for e in enemies where !e.dead && e.spawn <= 0 {
            if simd_length(e.pos - player) < e.radius * 0.8 + 0.7 {
                die()
                return
            }
        }
    }

    private func kill(_ k: Int) {
        let e = enemies[k]
        enemies[k].dead = true
        kills += 1
        score += e.kind.score * multiplier
        burst(at: e.pos, color: e.kind.color, count: e.kind == .well ? 90 : 36, speed: e.kind == .well ? 34 : 24)
        burst(at: e.pos, color: float3(1, 1, 1), count: 8, speed: 16)
        grid.impulse(at: e.pos, radius: e.kind == .well ? 14 : 6, strength: e.kind == .well ? 40 : 16)
        for _ in 0..<e.kind.drops {
            geoms.append(Geom(pos: e.pos, vel: randomDir() * rng.float(4, 10), life: 9, angle: rng.float(0, 6.28)))
        }
        if e.kind == .bramble {
            for _ in 0..<3 { addEnemy(.sprig, at: e.pos + randomDir() * 1.2, delay: 0.05) }
        }
        events.append(.explode(e.kind))
    }

    // MARK: Pickups

    private func updateGeoms(dt: Float) {
        var i = 0
        while i < geoms.count {
            var g = geoms[i]
            g.life -= dt
            g.angle += dt * 3
            let d = player - g.pos
            let l = simd_length(d)
            if alive && l < 10 {
                g.vel += d / max(l, 0.1) * 90 * dt
            }
            g.vel *= exp(-2 * dt)
            g.pos += g.vel * dt
            g.pos = simd_clamp(g.pos, -Arena.half, Arena.half)
            if alive && l < 1.6 {
                multiplier += 1
                events.append(.geom(multiplier))
                geoms.swapAt(i, geoms.count - 1)
                geoms.removeLast()
                continue
            }
            if g.life <= 0 {
                geoms.swapAt(i, geoms.count - 1)
                geoms.removeLast()
                continue
            }
            geoms[i] = g
            i += 1
        }
    }

    private func rewards() {
        if mode == .classic {
            if score >= nextLife {
                nextLife += 75_000
                lives += 1
                events.append(.extraLife)
            }
            if score >= nextBomb {
                nextBomb += 100_000
                bombs += 1
                events.append(.extraBomb)
            }
        }
    }

    // MARK: Particles

    func burst(at p: float2, color: float3, count: Int, speed: Float) {
        for _ in 0..<count where sparks.count < 4000 {
            let v = randomDir() * speed * rng.float(0.2, 1)
            let life = rng.float(0.4, 1.1)
            sparks.append(Spark(pos: p, vel: v, life: life, maxLife: life, color: color, length: rng.float(0.5, 1.4)))
        }
    }

    private func updateSparks(dt: Float) {
        let keep = exp(-2.2 * dt)
        var i = 0
        while i < sparks.count {
            var s = sparks[i]
            s.life -= dt
            if s.life <= 0 {
                sparks.swapAt(i, sparks.count - 1)
                sparks.removeLast()
                continue
            }
            s.pos += s.vel * dt
            s.vel *= keep
            if abs(s.pos.x) > Arena.half.x { s.vel.x = -s.vel.x; s.pos.x = min(max(s.pos.x, -Arena.half.x), Arena.half.x) }
            if abs(s.pos.y) > Arena.half.y { s.vel.y = -s.vel.y; s.pos.y = min(max(s.pos.y, -Arena.half.y), Arena.half.y) }
            sparks[i] = s
            i += 1
        }
    }

    // MARK: Spawning

    private func randomDir() -> float2 {
        let a = rng.float(0, 2 * .pi)
        return float2(cos(a), sin(a))
    }

    private func addEnemy(_ kind: EnemyKind, at p: float2, delay: Float = 0.8) {
        guard enemies.count < 180 else { return }
        var pos = simd_clamp(p, -Arena.half + 2, Arena.half - 2)
        if alive && simd_length(pos - player) < 9 {
            let away = simd_length(pos - player) > 0.1 ? simd_normalize(pos - player) : randomDir()
            pos = simd_clamp(player + away * 9, -Arena.half + 2, Arena.half - 2)
        }
        var e = Enemy(kind: kind, pos: pos, hp: kind.health)
        e.spawn = delay
        e.spin = rng.float(-3, 3)
        e.phase = rng.float(0, 6.28)
        if kind == .bramble { e.vel = randomDir() * kind.speed; e.spin = rng.float(2, 4) }
        enemies.append(e)
        if !seen.contains(kind) {
            seen.insert(kind)
            events.append(.newEnemy(kind))
        }
    }

    private func available() -> [EnemyKind] {
        var kinds: [EnemyKind] = [.shard]
        if time > 15 { kinds.append(.spindle) }
        if time > 35 { kinds.append(.bramble) }
        if time > 60 { kinds.append(.prism) }
        if time > 90 { kinds.append(.well) }
        return kinds
    }

    /// Chooses what enters the arena and how.
    private func direct(dt: Float) {
        guard alive else { return }
        spawnTimer -= dt
        guard spawnTimer <= 0 else { return }
        let level = intensity
        spawnTimer = max(0.6, 2.6 - level * 2.0) * rng.float(0.75, 1.25)
        let kinds = available()
        let wells = enemies.filter { $0.kind == .well }.count
        var kind = kinds[rng.int(kinds.count)]
        if kind == .well && wells >= 2 + Int(level * 2) { kind = .shard }
        let count = kind == .well ? 1 : Int(2 + level * 8 + rng.float(0, 3))
        switch rng.int(4) {
        case 0:
            // Along one wall.
            let side = rng.int(4)
            for k in 0..<count {
                let t = (Float(k) + 0.5) / Float(count) * 2 - 1
                let p: float2
                switch side {
                case 0: p = float2(t * Arena.half.x * 0.9, Arena.half.y - 3)
                case 1: p = float2(t * Arena.half.x * 0.9, -Arena.half.y + 3)
                case 2: p = float2(Arena.half.x - 3, t * Arena.half.y * 0.9)
                default: p = float2(-Arena.half.x + 3, t * Arena.half.y * 0.9)
                }
                addEnemy(kind, at: p)
            }
        case 1:
            // From the four corners.
            let corners = [float2(1, 1), float2(-1, 1), float2(1, -1), float2(-1, -1)]
            for k in 0..<count {
                let c = corners[k % 4] * (Arena.half - 4)
                addEnemy(kind, at: c + randomDir() * 2)
            }
        case 2:
            // A ring closing in around the player.
            let r = rng.float(15, 20)
            for k in 0..<count {
                let a = Float(k) / Float(count) * 2 * .pi
                addEnemy(kind, at: player + float2(cos(a), sin(a)) * r, delay: 1.1)
            }
        default:
            // Scattered.
            for _ in 0..<count {
                addEnemy(kind, at: float2(rng.float(-1, 1), rng.float(-1, 1)) * (Arena.half - 4))
            }
        }
    }
}
