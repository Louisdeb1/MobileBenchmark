import simd

/// Turns the arena state into glowing segments.
extension PrismeRenderer {
    func build(_ a: Arena, dt: Float, showPlayer: Bool, aimMarker: Bool, shake: Bool) {
        begin()
        time += dt
        followCamera(a, dt: dt, shake: shake)
        flash = a.flash
        aberration = shake ? a.shake * 0.004 : 0
        drawGrid(a)
        drawBorder(a)
        drawGeoms(a)
        drawEnemies(a)
        drawBullets(a)
        if showPlayer && a.alive { drawPlayer(a, aimMarker: aimMarker) }
        drawSparks(a)
    }

    private func followCamera(_ a: Arena, dt: Float, shake: Bool) {
        let target = a.alive ? a.player + a.playerVel * 0.12 : a.player
        camera += (target - camera) * (1 - exp(-5 * dt))
        let margin: Float = 4
        let limX = max(0, Arena.half.x + margin - halfWidth)
        let limY = max(0, Arena.half.y + margin - halfHeight)
        camera.x = min(max(camera.x, -limX), limX)
        camera.y = min(max(camera.y, -limY), limY)
        if shake && a.shake > 0 {
            let k = a.shake * a.shake * 0.9
            camera += float2(sin(time * 91), cos(time * 77)) * k
        }
    }

    // MARK: Grid

    private func drawGrid(_ a: Arena) {
        let g = a.grid
        let base = float3(0.22, 0.3, 1.0)
        let hot = float3(0.95, 0.45, 1.0)
        let view = float2(halfWidth, halfHeight) + 3
        var disp = [Float](repeating: 0, count: g.pos.count)
        for k in g.pos.indices { disp[k] = simd_length(g.pos[k] - g.rest[k]) }
        let player = a.player
        let lit: Float = a.alive ? 1 : 0

        func emit(_ k0: Int, _ k1: Int, major: Bool) {
            let p0 = g.pos[k0], p1 = g.pos[k1]
            let mid = (p0 + p1) * 0.5
            if abs(mid.x - camera.x) > view.x || abs(mid.y - camera.y) > view.y { return }
            let d = min(1.6, max(disp[k0], disp[k1]))
            let near = exp(-simd_length_squared(mid - player) / 90) * 0.22 * lit
            let heat = min(1, d * 0.8)
            let color = base + (hot - base) * heat
            let baseLevel: Float = major ? 0.32 : 0.11
            let intensity: Float = baseLevel + near + d * 0.9
            line(p0, p1, color: color, intensity: intensity, width: major ? 0.08 : 0.045,
                 glow: major ? 0.55 : 0.3, halo: 0.35)
        }

        for j in 0..<g.rows {
            for i in 0..<(g.cols - 1) {
                emit(j * g.cols + i, j * g.cols + i + 1, major: j % 4 == 0)
            }
        }
        for i in 0..<g.cols {
            for j in 0..<(g.rows - 1) {
                emit(j * g.cols + i, (j + 1) * g.cols + i, major: i % 4 == 0)
            }
        }
    }

    private func drawBorder(_ a: Arena) {
        let h = Arena.half
        let corners = [float2(-h.x, -h.y), float2(h.x, -h.y), float2(h.x, h.y), float2(-h.x, h.y)]
        let color = float3(0.5, 0.38, 1.0)
        let intensity = 1.5 + a.flash * 2
        for k in 0..<4 {
            line(corners[k], corners[(k + 1) % 4], color: color, intensity: intensity, width: 0.22, glow: 1.6, halo: 0.45)
        }
    }

    // MARK: Things

    private func drawGeoms(_ a: Arena) {
        let color = float3(0.6, 1.0, 0.35)
        for g in a.geoms {
            if g.life < 2 && Int(g.life * 10) % 2 == 0 { continue }
            shape(Shapes.geom, at: g.pos, angle: g.angle, scale: 0.42, color: color, intensity: 1.7,
                  width: 0.1, glow: 0.45)
        }
    }

    private func drawEnemies(_ a: Arena) {
        for e in a.enemies where !e.dead {
            let kind = e.kind
            var color = kind.color
            var intensity: Float = 1.6
            var scale = e.radius
            if e.spawn > 0 {
                let t = e.spawn / 0.8
                scale *= 1 + t * 2.5
                intensity *= 0.15 + (1 - t) * 0.85
                circle(at: e.pos, radius: e.radius * (1 + t * 4), segments: 18, color: color,
                       intensity: 0.6 * (1 - t), width: 0.06, glow: 0.4)
            }
            if e.hitFlash > 0 {
                color = color + (float3(1, 1, 1) - color) * e.hitFlash
                intensity += e.hitFlash * 1.5
            }
            switch kind {
            case .well:
                let pulse = 0.5 + 0.5 * sin(e.phase * 4)
                circle(at: e.pos, radius: scale, segments: 24, color: color, intensity: intensity + pulse * 0.6,
                       width: 0.16, glow: 0.9)
                circle(at: e.pos, radius: scale * 0.55, segments: 12, color: color, intensity: intensity,
                       width: 0.1, glow: 0.5, phase: -e.phase * 2, dashed: true)
                if e.spawn <= 0 {
                    circle(at: e.pos, radius: scale * (1.6 + pulse * 0.5), segments: 28, color: color,
                           intensity: 0.35, width: 0.05, glow: 0.4, phase: e.phase, dashed: true)
                }
            case .prism:
                shape(Shapes.prism, at: e.pos, angle: e.angle, scale: scale, color: color, intensity: intensity,
                      width: 0.15, glow: 0.8)
                shape(Shapes.prismCore, at: e.pos, angle: -e.angle * 2, scale: scale, color: float3(0.6, 0.85, 1.0),
                      intensity: intensity, width: 0.1, glow: 0.5)
            default:
                shape(Shapes.of(kind), at: e.pos, angle: e.angle, scale: scale, color: color, intensity: intensity,
                      width: kind == .swarm || kind == .sprig ? 0.11 : 0.15, glow: 0.8)
            }
        }
    }

    private func drawBullets(_ a: Arena) {
        let color = float3(1.0, 0.85, 0.42)
        for b in a.bullets {
            let speed = simd_length(b.vel)
            let dir = speed > 0.1 ? b.vel / speed : float2(1, 0)
            line(b.pos - dir * 1.0, b.pos, color: color, intensity: 2.4, width: 0.2, glow: 0.55, halo: 0.5)
        }
    }

    private func drawPlayer(_ a: Arena, aimMarker: Bool) {
        var intensity: Float = 2.3
        if a.invulnerable > 0 && Int(a.invulnerable * 12) % 2 == 0 { intensity = 0.7 }
        shape(Shapes.ship, at: a.player, angle: a.playerAngle, scale: 0.95, color: float3(1.0, 0.96, 0.88),
              intensity: intensity, width: 0.14, glow: 0.9, halo: 0.6)
        if aimMarker {
            let p = a.player + a.aim * 3.2
            line(p, p + a.aim * 0.7, color: float3(1.0, 0.6, 0.25), intensity: 1.1, width: 0.12, glow: 0.45)
        }
    }

    private func drawSparks(_ a: Arena) {
        for s in a.sparks {
            let k = s.life / s.maxLife
            let tail = s.vel * 0.035 * s.length
            line(s.pos - tail, s.pos, color: s.color, intensity: 2.6 * k * k, width: 0.09, glow: 0.3, halo: 0.6)
        }
    }
}
