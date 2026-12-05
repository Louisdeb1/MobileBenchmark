import SwiftUI

/// Maps the 140 × 100 sheet into the space available, centred.
struct Viewport {
    let scale: CGFloat
    let origin: CGPoint

    init(size: CGSize, padding: CGFloat = 10) {
        let w = max(size.width - padding * 2, 1)
        let h = max(size.height - padding * 2, 1)
        scale = min(w / CGFloat(Sheet.width), h / CGFloat(Sheet.height))
        origin = CGPoint(x: (size.width - CGFloat(Sheet.width) * scale) / 2,
                         y: (size.height - CGFloat(Sheet.height) * scale) / 2)
    }

    func point(_ v: Vec) -> CGPoint {
        CGPoint(x: origin.x + CGFloat(v.x) * scale, y: origin.y + CGFloat(v.y) * scale)
    }

    func world(_ p: CGPoint) -> Vec {
        Vec(Double((p.x - origin.x) / scale), Double((p.y - origin.y) / scale))
    }

    func length(_ l: Double) -> CGFloat { CGFloat(l) * scale }

    var sheet: CGRect {
        CGRect(x: origin.x, y: origin.y, width: CGFloat(Sheet.width) * scale, height: CGFloat(Sheet.height) * scale)
    }
}

private enum Ink {
    static let paper = Color(red: 0.985, green: 0.975, blue: 0.95)
    static let ruleLight = Color(red: 0.55, green: 0.62, blue: 0.92).opacity(0.28)
    static let ruleStrong = Color(red: 0.45, green: 0.42, blue: 0.85).opacity(0.5)
    static let margin = Color(red: 0.9, green: 0.32, blue: 0.38).opacity(0.7)
    static let blue = Color(red: 0.12, green: 0.24, blue: 0.68)
    static let graphite = Color(red: 0.24, green: 0.25, blue: 0.29)
    static let red = Color(red: 0.84, green: 0.14, blue: 0.2)
    static let green = Color(red: 0.16, green: 0.6, blue: 0.36)
    static let violet = Color(red: 0.5, green: 0.32, blue: 0.85)
    static let orange = Color(red: 0.95, green: 0.5, blue: 0.1)
}

/// The sheet, everything on it, and the finger that draws.
struct TraceBoard: View {
    @ObservedObject var game: TraceGame

    var body: some View {
        GeometryReader { geo in
            let vp = Viewport(size: geo.size)
            // The game advances on its own display link; the timeline only repaints.
            TimelineView(.animation) { _ in
                Canvas { ctx, _ in
                    drawSheet(&ctx, vp)
                    drawZones(&ctx, vp)
                    drawFixtures(&ctx, vp)
                    drawStrokes(&ctx, vp)
                    drawGoal(&ctx, vp)
                    drawBall(&ctx, vp)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in game.draw(to: vp.world(value.location)) }
                    .onEnded { _ in game.endStroke() }
            )
        }
        .accessibilityElement()
        .accessibilityIdentifier("board")
        .accessibilityLabel("Feuille de dessin")
        .accessibilityHint("Glissez le doigt pour tracer un trait.")
    }

    // MARK: Paper

    private func drawSheet(_ ctx: inout GraphicsContext, _ vp: Viewport) {
        let rect = vp.sheet
        var shadow = ctx
        shadow.addFilter(.shadow(color: .black.opacity(0.35), radius: 14, y: 6))
        shadow.fill(Path(rect), with: .color(Ink.paper))
        var light = Path()
        var y = 2.0
        while y < Sheet.height {
            let isStrong = Int(y.rounded()) % 8 == 0
            if !isStrong {
                light.move(to: vp.point(Vec(0, y)))
                light.addLine(to: vp.point(Vec(Sheet.width, y)))
            }
            y += 2
        }
        ctx.stroke(light, with: .color(Ink.ruleLight), lineWidth: 0.6)
        var strong = Path()
        for k in stride(from: 8.0, to: Sheet.height, by: 8) {
            strong.move(to: vp.point(Vec(0, k)))
            strong.addLine(to: vp.point(Vec(Sheet.width, k)))
        }
        for k in stride(from: 8.0, to: Sheet.width, by: 8) {
            strong.move(to: vp.point(Vec(k, 0)))
            strong.addLine(to: vp.point(Vec(k, Sheet.height)))
        }
        ctx.stroke(strong, with: .color(Ink.ruleStrong), lineWidth: 0.9)
        var margin = Path()
        margin.move(to: vp.point(Vec(10, 0)))
        margin.addLine(to: vp.point(Vec(10, Sheet.height)))
        ctx.stroke(margin, with: .color(Ink.margin), lineWidth: 1.4)
    }

    // MARK: Zones

    private func drawZones(_ ctx: inout GraphicsContext, _ vp: Viewport) {
        let level = game.level
        for box in level.noDraw {
            let rect = CGRect(origin: vp.point(box.min), size: CGSize(width: vp.length(box.max.x - box.min.x),
                                                                       height: vp.length(box.max.y - box.min.y)))
            ctx.fill(Path(rect), with: .color(Ink.graphite.opacity(0.05)))
            var hatch = Path()
            let step = vp.length(3)
            var x = rect.minX - rect.height
            while x < rect.maxX {
                hatch.move(to: CGPoint(x: x, y: rect.maxY))
                hatch.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
                x += step
            }
            var inner = ctx
            inner.clip(to: Path(rect))
            inner.stroke(hatch, with: .color(Ink.graphite.opacity(0.2)), lineWidth: 0.8)
            ctx.stroke(Path(rect), with: .color(Ink.graphite.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
        }
        for fan in level.fans {
            let rect = CGRect(origin: vp.point(fan.box.min), size: CGSize(width: vp.length(fan.box.max.x - fan.box.min.x),
                                                                           height: vp.length(fan.box.max.y - fan.box.min.y)))
            ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(Ink.violet.opacity(0.08)))
            ctx.stroke(Path(roundedRect: rect, cornerRadius: 6), with: .color(Ink.violet.opacity(0.35)),
                       style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            drawWind(&ctx, vp, fan)
        }
    }

    /// Chevrons drifting along the fan's force.
    private func drawWind(_ ctx: inout GraphicsContext, _ vp: Viewport, _ fan: Fan) {
        let dir = fan.force.normalized
        let side = dir.perp
        let size = fan.box.max - fan.box.min
        let spacing = 9.0
        let drift = (game.clock * 14).truncatingRemainder(dividingBy: spacing)
        var path = Path()
        let cols = max(1, Int(abs(side.x) * size.x + abs(side.y) * size.y) / 9)
        let rows = Int((abs(dir.x) * size.x + abs(dir.y) * size.y) / spacing) + 1
        let center = (fan.box.min + fan.box.max) / 2
        let alongHalf = (abs(dir.x) * size.x + abs(dir.y) * size.y) / 2
        let acrossHalf = (abs(side.x) * size.x + abs(side.y) * size.y) / 2
        for c in 0..<cols {
            let across = -acrossHalf + (Double(c) + 0.5) / Double(cols) * acrossHalf * 2
            for r in 0..<rows {
                let along = -alongHalf + Double(r) * spacing + drift
                if along > alongHalf - 1 { continue }
                let tip = center + dir * along + side * across
                let wing = dir * -1.6
                path.move(to: vp.point(tip + wing + side * 1.6))
                path.addLine(to: vp.point(tip))
                path.addLine(to: vp.point(tip + wing - side * 1.6))
            }
        }
        ctx.stroke(path, with: .color(Ink.violet.opacity(0.45)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
    }

    // MARK: Fixtures

    private func drawFixtures(_ ctx: inout GraphicsContext, _ vp: Viewport) {
        let level = game.level
        var walls = Path()
        for w in level.walls {
            walls.move(to: vp.point(w.a))
            walls.addLine(to: vp.point(w.b))
        }
        ctx.stroke(walls, with: .color(Ink.graphite), style: StrokeStyle(lineWidth: vp.length(1.8), lineCap: .round))

        for s in level.spikes { drawSpikes(&ctx, vp, s) }

        for b in level.bumpers {
            let c = vp.point(b.center)
            let r = vp.length(b.radius)
            let outer = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            let ri = r * 0.55
            let inner = Path(ellipseIn: CGRect(x: c.x - ri, y: c.y - ri, width: ri * 2, height: ri * 2))
            ctx.fill(outer, with: .color(Ink.green.opacity(0.14)))
            ctx.stroke(outer, with: .color(Ink.green), lineWidth: 2.2)
            ctx.stroke(inner, with: .color(Ink.green.opacity(0.6)), lineWidth: 1.2)
        }

        for (i, portal) in level.portals.enumerated() {
            drawPortal(&ctx, vp, portal, number: i + 1)
        }

        for rotor in level.rotors {
            let bar = rotor.bar(at: game.rotorTime)
            var path = Path()
            path.move(to: vp.point(bar.a))
            path.addLine(to: vp.point(bar.b))
            ctx.stroke(path, with: .color(Ink.graphite), style: StrokeStyle(lineWidth: vp.length(1.8), lineCap: .round))
            let c = vp.point(rotor.pivot)
            let r = vp.length(1.4)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Ink.paper))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Ink.graphite), lineWidth: 1.5)
        }
    }

    private func drawSpikes(_ ctx: inout GraphicsContext, _ vp: Viewport, _ s: Segment) {
        let d = s.b - s.a
        let len = d.length
        let dir = d / max(len, 1e-6)
        let n = dir.perp
        let teeth = max(2, Int(len / 2.2))
        var path = Path()
        path.move(to: vp.point(s.a))
        for k in 0..<teeth {
            let t0 = Double(k) / Double(teeth) * len
            let t1 = (Double(k) + 0.5) / Double(teeth) * len
            let side = k % 2 == 0 ? 1.0 : -1.0
            path.addLine(to: vp.point(s.a + dir * t0))
            path.addLine(to: vp.point(s.a + dir * t1 + n * 1.3 * side))
        }
        path.addLine(to: vp.point(s.b))
        ctx.stroke(path, with: .color(Ink.red), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .miter))
    }

    private func drawPortal(_ ctx: inout GraphicsContext, _ vp: Viewport, _ portal: Portal, number: Int) {
        var link = Path()
        link.move(to: vp.point(portal.entry))
        link.addLine(to: vp.point(portal.exit))
        ctx.stroke(link, with: .color(Ink.orange.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [2, 6]))
        let spin = CGFloat(game.clock * 18)
        for (p, isEntry) in [(portal.entry, true), (portal.exit, false)] {
            let c = vp.point(p)
            let r = vp.length(Sheet.portalRadius)
            let ring = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            ctx.fill(ring, with: .color(Ink.orange.opacity(isEntry ? 0.14 : 0.06)))
            ctx.stroke(ring, with: .color(Ink.orange),
                       style: StrokeStyle(lineWidth: isEntry ? 2.2 : 1.4, dash: isEntry ? [7, 4] : [2, 4],
                                          dashPhase: isEntry ? spin : -spin))
            ctx.draw(Text("\(number)").font(.system(size: max(10, r * 0.7), weight: .bold, design: .rounded))
                        .foregroundStyle(Ink.orange), at: c)
        }
    }

    // MARK: Ink

    private func drawStrokes(_ ctx: inout GraphicsContext, _ vp: Viewport) {
        var path = Path()
        for line in game.strokes + [game.current] where !line.isEmpty {
            path.move(to: vp.point(line[0]))
            if line.count == 1 {
                path.addLine(to: vp.point(line[0] + Vec(0.01, 0)))
            }
            for p in line.dropFirst() { path.addLine(to: vp.point(p)) }
        }
        let style = StrokeStyle(lineWidth: vp.length(TraceGame.strokeHalfWidth * 2), lineCap: .round, lineJoin: .round)
        ctx.stroke(path, with: .color(Ink.blue.opacity(0.92)), style: style)
        if let b = game.blocked, game.phase == .drawing {
            let c = vp.point(b)
            let r = vp.length(1.5)
            var cross = Path()
            cross.move(to: CGPoint(x: c.x - r, y: c.y - r))
            cross.addLine(to: CGPoint(x: c.x + r, y: c.y + r))
            cross.move(to: CGPoint(x: c.x + r, y: c.y - r))
            cross.addLine(to: CGPoint(x: c.x - r, y: c.y + r))
            ctx.stroke(cross, with: .color(Ink.red.opacity(0.8)), lineWidth: 2)
        }
    }

    // MARK: Goal and marble

    private func drawGoal(_ ctx: inout GraphicsContext, _ vp: Viewport) {
        let c = vp.point(game.level.goal)
        let pulse = 1 + 0.06 * sin(game.clock * 3)
        let r = vp.length(Sheet.goalRadius) * CGFloat(pulse)
        for k in 0..<2 {
            let rr = r * (k == 0 ? 1 : 0.62)
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                       with: .color(Ink.red), lineWidth: k == 0 ? 2.4 : 1.4)
        }
        if game.flash > 0, case .won = game.phase {
            let f = CGFloat(1 - game.flash)
            let rr = r * (1 + f * 4)
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                       with: .color(Ink.red.opacity(game.flash)), lineWidth: 2)
        }
    }

    private func drawBall(_ ctx: inout GraphicsContext, _ vp: Viewport) {
        if game.trail.count > 1 {
            for k in 1..<game.trail.count {
                var seg = Path()
                seg.move(to: vp.point(game.trail[k - 1]))
                seg.addLine(to: vp.point(game.trail[k]))
                let a = Double(k) / Double(game.trail.count)
                ctx.stroke(seg, with: .color(Ink.graphite.opacity(0.25 * a)), lineWidth: vp.length(0.5 + a * 1.2))
            }
        }
        if case .won = game.phase { return }
        let level = game.level
        if game.phase == .drawing {
            let s = vp.point(level.start)
            let r = vp.length(Sheet.ballRadius + 1.2)
            ctx.stroke(Path(ellipseIn: CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2)),
                       with: .color(Ink.graphite.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            if level.launch.length > 0 {
                let tip = level.start + level.launch * 0.28
                var arrow = Path()
                arrow.move(to: vp.point(level.start + level.launch.normalized * 3.6))
                arrow.addLine(to: vp.point(tip))
                let back = level.launch.normalized * -2.2
                let side = level.launch.normalized.perp * 1.4
                arrow.move(to: vp.point(tip + back + side))
                arrow.addLine(to: vp.point(tip))
                arrow.addLine(to: vp.point(tip + back - side))
                ctx.stroke(arrow, with: .color(Ink.graphite.opacity(0.6)),
                           style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round, dash: [5, 4]))
            }
        }
        let c = vp.point(game.ball)
        let r = vp.length(Sheet.ballRadius)
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        var shadow = ctx
        shadow.addFilter(.shadow(color: .black.opacity(0.3), radius: 3, x: 1, y: 2))
        shadow.fill(disc, with: .radialGradient(
            Gradient(colors: [Color(red: 0.75, green: 0.95, blue: 1.0), Color(red: 0.1, green: 0.55, blue: 0.75),
                              Color(red: 0.03, green: 0.2, blue: 0.35)]),
            center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4), startRadius: 0, endRadius: r * 1.5))
        var swirl = Path()
        swirl.addArc(center: c, radius: r * 0.55, startAngle: .radians(game.clock * 2), endAngle: .radians(game.clock * 2 + 2.2),
                     clockwise: false)
        ctx.stroke(swirl, with: .color(Color(red: 1, green: 0.55, blue: 0.3).opacity(0.85)), lineWidth: max(1, r * 0.22))
        let hr = r * 0.28
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.45 - hr / 2, y: c.y - r * 0.5 - hr / 2, width: hr, height: hr)),
                 with: .color(.white.opacity(0.9)))
        ctx.stroke(disc, with: .color(Color(red: 0.03, green: 0.15, blue: 0.25).opacity(0.7)), lineWidth: 1)
    }
}
