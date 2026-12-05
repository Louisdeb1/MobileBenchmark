import Foundation
import QuartzCore
import SwiftUI

enum Phase: Equatable {
    case drawing
    case running
    case won(stars: Int)
    case failed(String)
}

/// One sheet being played: the strokes, the marble, and the rules.
final class TraceGame: ObservableObject {
    static let gravity = 62.0
    static let physicsStep = 1.0 / 720
    static let strokeHalfWidth = 0.75
    static let wallHalfWidth = 0.9

    @Published private(set) var phase: Phase = .drawing
    @Published private(set) var inkUsed = 0.0
    @Published private(set) var strokeCount = 0
    @Published var showHint = true

    let index: Int
    let level: Level
    let audio: TraceAudio
    let progress: TraceProgress

    // Read by the canvas every frame.
    private(set) var strokes: [[Vec]] = []
    private(set) var current: [Vec] = []
    private(set) var ball: Vec
    private(set) var velocity = Vec.zero
    private(set) var trail: [Vec] = []
    private(set) var clock = 0.0          // decoration only: drift, pulses, the marble's swirl
    private(set) var rotorTime = 0.0      // rotors stand still while drawing and start with the marble
    private(set) var runTime = 0.0
    private(set) var flash = 0.0          // success / failure pulse
    private(set) var blocked: Vec?        // last point refused by a forbidden zone
    private var lastDate: Date?
    private var pendingTime = 0.0         // time not yet simulated, less than one physics step
    private var stillTime = 0.0
    private var portalCooldown = 0.0
    private var touching = false
    private var failDelay = 0.0
    private var bounceCooldown = 0.0

    private var link: CADisplayLink?

    init(index: Int, audio: TraceAudio, progress: TraceProgress) {
        self.index = index
        level = Levels.all[index]
        self.audio = audio
        self.progress = progress
        ball = level.start
    }

    deinit { link?.invalidate() }

    /// Runs the simulation once per screen refresh, outside SwiftUI's view updates.
    func startTicking() {
        guard link == nil else { return }
        let l = CADisplayLink(target: TickProxy(self), selector: #selector(TickProxy.tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stopTicking() {
        link?.invalidate()
        link = nil
        lastDate = nil
    }

    var inkLeft: Double { max(0, level.ink - inkUsed) }
    var isRunning: Bool { phase == .running }

    // MARK: Drawing

    /// Called while the finger moves. Strokes break where drawing is not allowed.
    func draw(to p: Vec) {
        guard phase == .drawing else { return }
        if !canDraw(at: p) {
            blocked = p
            endStroke()
            return
        }
        blocked = nil
        guard let last = current.last else {
            current = [p]
            return
        }
        let d = (p - last).length
        guard d >= 0.9 else { return }
        // Refuse a jump across a forbidden zone.
        let steps = Int(d / 0.5)
        if steps > 1 {
            for k in 1..<steps where !canDraw(at: last + (p - last) * (Double(k) / Double(steps))) {
                endStroke()
                return
            }
        }
        var next = p
        var length = d
        if inkUsed + d > level.ink {
            length = level.ink - inkUsed
            guard length > 0.3 else { endStroke(); return }
            next = last + (p - last) / d * length
        }
        current.append(next)
        inkUsed += length
    }

    func endStroke() {
        if current.count >= 2 {
            strokes.append(current)
            strokeCount = strokes.count
            audio.pen()
        }
        current = []
    }

    /// Puts a ready-made stroke on the sheet (used by the screenshot mode).
    func loadStroke(_ line: [Vec]) {
        guard phase == .drawing, line.count >= 2 else { return }
        strokes.append(line)
        inkUsed += polylineLength(line)
        strokeCount = strokes.count
    }

    func undo() {
        guard phase == .drawing, let last = strokes.popLast() else { return }
        inkUsed = max(0, inkUsed - polylineLength(last))
        strokeCount = strokes.count
        audio.click()
    }

    func clearAll() {
        guard phase == .drawing else { return }
        strokes.removeAll()
        current.removeAll()
        inkUsed = 0
        strokeCount = 0
        audio.click()
    }

    private func canDraw(at p: Vec) -> Bool {
        if p.x < 0 || p.x > Sheet.width || p.y < 0 || p.y > Sheet.height { return false }
        if (p - level.start).length < Sheet.ballRadius + 2.2 { return false }
        if (p - level.goal).length < Sheet.goalRadius + 1.5 { return false }
        for box in level.noDraw where box.contains(p) { return false }
        for portal in level.portals where (p - portal.entry).length < Sheet.portalRadius + 1 || (p - portal.exit).length < Sheet.portalRadius + 1 {
            return false
        }
        return true
    }

    private func polylineLength(_ line: [Vec]) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length }
    }

    // MARK: Running

    func release() {
        guard phase == .drawing else { return }
        endStroke()
        ball = level.start
        velocity = level.launch
        trail = []
        runTime = 0
        rotorTime = 0
        pendingTime = 0
        stillTime = 0
        portalCooldown = 0
        showHint = false
        phase = .running
        audio.release()
    }

    /// Back to the drawing board, strokes kept.
    func reset() {
        ball = level.start
        velocity = .zero
        trail = []
        rotorTime = 0
        flash = 0
        failDelay = 0
        phase = .drawing
    }

    /// Advances the clock; called by the canvas every frame.
    func advance(to date: Date) {
        let dt = lastDate.map { min(max(date.timeIntervalSince($0), 0), 1.0 / 30) } ?? 1.0 / 60
        lastDate = date
        clock += dt
        flash = max(0, flash - dt * 1.5)
        bounceCooldown = max(0, bounceCooldown - dt)
        if case .failed = phase {
            failDelay -= dt
            if failDelay <= 0 { reset() }
            return
        }
        guard phase == .running else { return }
        // Fixed physics steps, whatever the display does: 60 Hz, 120 Hz or a dropped frame
        // all play a stroke the same way.
        pendingTime += dt
        while pendingTime >= TraceGame.physicsStep * 0.999 {
            pendingTime -= TraceGame.physicsStep
            step(TraceGame.physicsStep)
            if phase != .running { return }
        }
        runTime += dt
        trail.append(ball)
        if trail.count > 40 { trail.removeFirst(trail.count - 40) }
        let speed = velocity.length
        if speed < 2.5 && touching {
            stillTime += dt
            if stillTime > 1.6 { fail("La bille s'est arrêtée.") }
        } else {
            stillTime = 0
        }
        if runTime > 25 { fail("Trop long : la bille tourne en rond.") }
    }

    private func step(_ h: Double) {
        portalCooldown = max(0, portalCooldown - h)
        rotorTime += h
        var acc = Vec(0, TraceGame.gravity)
        for fan in level.fans where fan.box.contains(ball) { acc += fan.force }
        velocity += acc * h
        let speed = velocity.length
        if speed > 140 { velocity *= 140 / speed }
        ball += velocity * h
        touching = false

        let r = Sheet.ballRadius
        for line in strokes {
            for k in 0..<(line.count - 1) {
                collide(with: Segment(line[k].x, line[k].y, line[k + 1].x, line[k + 1].y),
                        reach: r + TraceGame.strokeHalfWidth, restitution: 0.15, friction: 0.08, h: h)
            }
        }
        for wall in level.walls {
            collide(with: wall, reach: r + TraceGame.wallHalfWidth, restitution: 0.3, friction: 0.2, h: h)
        }
        for rotor in level.rotors {
            collideRotor(rotor, reach: r + 0.9)
        }
        for bumper in level.bumpers {
            let d = ball - bumper.center
            let dist = d.length
            let reach = bumper.radius + r
            if dist < reach {
                let n = d.normalized
                ball = bumper.center + n * reach
                let vn = velocity.dot(n)
                if vn < 0 {
                    velocity -= n * vn
                    velocity += n * max(-vn * 1.25, 30)
                    if bounceCooldown <= 0 {
                        audio.bumper()
                        bounceCooldown = 0.08
                    }
                }
            }
        }
        for spike in level.spikes where (ball - spike.closest(to: ball)).length < r + 0.6 {
            fail("La bille a touché les pointes.")
            return
        }
        if portalCooldown <= 0 {
            for portal in level.portals where (ball - portal.entry).length < Sheet.portalRadius - 0.6 {
                ball = portal.exit
                portalCooldown = 0.6
                trail = []
                audio.portal()
                break
            }
        }
        if (ball - level.goal).length < Sheet.goalRadius {
            win()
            return
        }
        if ball.x < -12 || ball.x > Sheet.width + 12 || ball.y > Sheet.height + 12 || ball.y < -60 {
            fail("La bille est sortie de la feuille.")
        }
    }

    /// `friction` is the share of sliding speed lost per second of contact.
    private func collide(with s: Segment, reach: Double, restitution: Double, friction: Double, h: Double) {
        let c = s.closest(to: ball)
        let d = ball - c
        let dist = d.length
        guard dist < reach else { return }
        let n = dist > 1e-6 ? d / dist : (s.b - s.a).perp.normalized
        ball = c + n * reach
        let vn = velocity.dot(n)
        if vn < 0 {
            let tangent = velocity - n * vn
            velocity = tangent * max(0, 1 - friction * h) - n * vn * restitution
            if -vn > 25 && bounceCooldown <= 0 {
                audio.tap(strength: min(1, -vn / 80))
                bounceCooldown = 0.06
            }
        }
        touching = true
    }

    private func collideRotor(_ rotor: Rotor, reach: Double) {
        let bar = rotor.bar(at: rotorTime)
        let c = bar.closest(to: ball)
        let d = ball - c
        let dist = d.length
        guard dist < reach else { return }
        let n = dist > 1e-6 ? d / dist : (bar.b - bar.a).perp.normalized
        ball = c + n * reach
        let surface = (c - rotor.pivot).perp * rotor.speed
        let rel = velocity - surface
        let vn = rel.dot(n)
        if vn < 0 {
            velocity = surface + (rel - n * vn) * 0.98 - n * vn * 0.4
            if bounceCooldown <= 0 {
                audio.tap(strength: 0.6)
                bounceCooldown = 0.08
            }
        }
        touching = true
    }

    private func win() {
        let stars = inkUsed <= level.par ? 3 : (inkUsed <= level.par * 1.5 ? 2 : 1)
        ball = level.goal
        velocity = .zero
        flash = 1
        phase = .won(stars: stars)
        progress.record(level: index, stars: stars)
        audio.success(stars: stars)
    }

    private func fail(_ reason: String) {
        guard phase == .running else { return }
        flash = 1
        failDelay = 1.4
        phase = .failed(reason)
        audio.fail()
    }
}

/// Keeps the display link from retaining the game.
private final class TickProxy: NSObject {
    weak var game: TraceGame?

    init(_ game: TraceGame) { self.game = game }

    @objc func tick(_ link: CADisplayLink) { game?.advance(to: Date()) }
}
