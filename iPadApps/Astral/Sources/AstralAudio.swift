import AVFoundation
import Foundation

/// Procedural audio: engine drone, cruise roar, lasers, explosions, alarms, slow ambient music,
/// and a drum-and-bass layer that comes in during fights and races.
final class AstralAudio {
    // Levels written by the game (main thread), read by the audio thread.
    var engine: Float = 0          // 0…1.5
    var cruise: Float = 0          // 0…1
    var alarm = false
    var music: Float = 0.6
    var combat: Float = 0          // 0…1: drums and bass
    var musicVolume: Float = 1
    var effectsVolume: Float = 1
    var master: Float = 0.9

    private let audioEngine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let lock = NSLock()
    private var pending: [Voice] = []
    private var pendingNoise: [NoiseBurst] = []
    private var started = false

    struct Voice {
        var freq: Float
        var sweep: Float = 0
        var amp: Float
        var attack: Float = 0.005
        var decay: Float
        var duration: Float
        var harmonic: Float = 0.25
        var delay: Float = 0
        var t: Float = 0
        var phase: Float = 0
        var vibratoRate: Float = 0
        var vibratoDepth: Float = 0
        var square: Float = 0
    }

    struct NoiseBurst {
        var amp: Float
        var decay: Float
        var duration: Float
        var cutoff: Float
        var delay: Float = 0
        var t: Float = 0
        var lp: Float = 0
    }

    // Audio thread state.
    private var voices: [Voice] = []
    private var bursts: [NoiseBurst] = []
    /// Voices playing at the start of the last buffer, read by the game thread under the lock.
    private var voiceCount = 0
    private var seed: UInt32 = 777
    private var time: Float = 0
    private var enginePhase: Float = 0, enginePhase2: Float = 0
    private var roarLP: Float = 0, roarLP2: Float = 0, rumbleLP: Float = 0
    private var alarmPhase: Float = 0
    private var musicTimer: Float = 3
    private var chordIndex = 0
    private var smoothEngine: Float = 0, smoothCruise: Float = 0, smoothMusic: Float = 0, smoothAlarm: Float = 0
    private var smoothCombat: Float = 0
    private var clock: Double = 0          // seconds of audio rendered, for the sequencer
    private var nextStep: Double = 0
    private var step = 0
    private static let roots: [Float] = [110, 98, 130.8, 87.3]
    private static let stabScale: [Float] = [2, 2.4, 3, 3.6, 4]

    func start() {
        guard !started else { return }
        started = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let buffer = abl.first, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            self.render(data, Int(frameCount), sampleRate: 44100)
            return noErr
        }
        source = node
        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: format)
        audioEngine.mainMixerNode.outputVolume = 0.9
        try? audioEngine.start()
    }

    func pause() { audioEngine.pause() }

    func resume() {
        if started { try? audioEngine.start() }
    }

    private func enqueue(_ v: [Voice], _ n: [NoiseBurst] = [], gain: Float = 1) {
        let k = effectsVolume * gain
        guard k > 0.001 else { return }
        lock.lock()
        if voiceCount + pending.count < 64 {
            pending += v.map { var x = $0; x.amp *= k; return x }
        }
        pendingNoise += n.map { var x = $0; x.amp *= k; return x }
        lock.unlock()
    }

    // MARK: Effects

    func laser(enemy: Bool = false, volume: Float = 1) {
        let f: Float = enemy ? 900 : 1500
        enqueue([Voice(freq: f, sweep: -f * 4, amp: 0.07, decay: 0.07, duration: 0.18, harmonic: 0.4, square: 0.3)], gain: volume)
    }

    func mining() {
        enqueue([Voice(freq: 220, sweep: -80, amp: 0.05, decay: 0.08, duration: 0.15, harmonic: 0.6)],
                [NoiseBurst(amp: 0.06, decay: 0.05, duration: 0.12, cutoff: 0.4)])
    }

    func shieldHit() {
        enqueue([Voice(freq: 420, sweep: 300, amp: 0.08, decay: 0.15, duration: 0.3, harmonic: 0.2, vibratoRate: 30, vibratoDepth: 40)])
    }

    func hullHit() {
        enqueue([Voice(freq: 90, sweep: -40, amp: 0.14, decay: 0.12, duration: 0.3, harmonic: 0.8)],
                [NoiseBurst(amp: 0.16, decay: 0.08, duration: 0.25, cutoff: 0.3)])
    }

    func impact() {
        enqueue([], [NoiseBurst(amp: 0.1, decay: 0.05, duration: 0.12, cutoff: 0.5)])
    }

    func explosion(big: Bool, volume: Float = 1) {
        let s: Float = big ? 1.4 : 1
        enqueue([Voice(freq: 70 * (big ? 0.7 : 1), sweep: -25, amp: 0.2 * s, attack: 0.01, decay: 0.6 * s, duration: 1.6 * s, harmonic: 0.5)],
                [NoiseBurst(amp: 0.3 * s, decay: 0.5 * s, duration: 1.8 * s, cutoff: 0.06),
                 NoiseBurst(amp: 0.18, decay: 0.08, duration: 0.2, cutoff: 0.5)], gain: volume)
    }

    func pickup() {
        enqueue([Voice(freq: 880, amp: 0.06, decay: 0.12, duration: 0.25, harmonic: 0.2),
                 Voice(freq: 1320, amp: 0.05, decay: 0.15, duration: 0.3, harmonic: 0.2, delay: 0.07)])
    }

    func click() {
        enqueue([Voice(freq: 700, amp: 0.05, decay: 0.05, duration: 0.12, harmonic: 0.1)])
    }

    func confirm() {
        enqueue([Voice(freq: 660, amp: 0.06, decay: 0.15, duration: 0.3, harmonic: 0.2),
                 Voice(freq: 990, amp: 0.06, decay: 0.2, duration: 0.4, harmonic: 0.2, delay: 0.09)])
    }

    func deny() {
        enqueue([Voice(freq: 220, amp: 0.07, decay: 0.12, duration: 0.25, harmonic: 0.5, square: 0.4),
                 Voice(freq: 180, amp: 0.07, decay: 0.15, duration: 0.3, harmonic: 0.5, delay: 0.12, square: 0.4)])
    }

    func cash() {
        let notes: [Float] = [1046.5, 1318.5, 1568]
        enqueue(notes.enumerated().map { i, f in Voice(freq: f, amp: 0.05, decay: 0.25, duration: 0.5, harmonic: 0.15, delay: Float(i) * 0.06) })
    }

    func dock() {
        enqueue([Voice(freq: 110, sweep: 40, amp: 0.1, attack: 0.3, decay: 1.2, duration: 2.5, harmonic: 0.6)],
                [NoiseBurst(amp: 0.12, decay: 0.8, duration: 2.0, cutoff: 0.02)])
        let notes: [Float] = [392, 523.3, 659.3]
        enqueue(notes.enumerated().map { i, f in Voice(freq: f, amp: 0.05, attack: 0.05, decay: 1.0, duration: 2, harmonic: 0.3, delay: 0.6 + Float(i) * 0.15) })
    }

    func cruiseCharge() {
        enqueue([Voice(freq: 120, sweep: 260, amp: 0.08, attack: 0.4, decay: 1.5, duration: 2.0, harmonic: 0.5, vibratoRate: 12, vibratoDepth: 6)])
    }

    func cruiseExit() {
        enqueue([Voice(freq: 300, sweep: -220, amp: 0.08, decay: 0.4, duration: 0.8, harmonic: 0.4)],
                [NoiseBurst(amp: 0.15, decay: 0.4, duration: 0.9, cutoff: 0.04)])
    }

    func jump() {
        enqueue([Voice(freq: 60, sweep: 600, amp: 0.12, attack: 0.8, decay: 1.6, duration: 3.2, harmonic: 0.7, vibratoRate: 6, vibratoDepth: 12)],
                [NoiseBurst(amp: 0.25, decay: 1.2, duration: 3.0, cutoff: 0.03)])
    }

    func scanTick() {
        enqueue([Voice(freq: 1760, amp: 0.03, decay: 0.04, duration: 0.08, harmonic: 0)])
    }

    func relic() {
        let notes: [Float] = [196, 293.7, 392, 493.9, 587.3, 784]
        enqueue(notes.enumerated().map { i, f in Voice(freq: f, amp: 0.06, attack: 0.4, decay: 3.5, duration: 7, harmonic: 0.4, delay: Float(i) * 0.25) })
    }

    // MARK: Missiles, boss and hyperspace

    func lockTick() {
        enqueue([Voice(freq: 1250, amp: 0.035, decay: 0.03, duration: 0.07, harmonic: 0.1, square: 0.3)])
    }

    func lockOn() {
        enqueue([Voice(freq: 1560, amp: 0.05, decay: 0.3, duration: 0.45, harmonic: 0.2, square: 0.35),
                 Voice(freq: 2080, amp: 0.035, decay: 0.3, duration: 0.45, harmonic: 0.1, delay: 0.05, square: 0.2)])
    }

    func missileLaunch(volume: Float = 1) {
        enqueue([Voice(freq: 160, sweep: 420, amp: 0.07, attack: 0.02, decay: 0.35, duration: 0.8, harmonic: 0.6)],
                [NoiseBurst(amp: 0.22, decay: 0.45, duration: 1.1, cutoff: 0.12),
                 NoiseBurst(amp: 0.12, decay: 0.05, duration: 0.12, cutoff: 0.6)], gain: volume)
    }

    func missileWarning() {
        enqueue([Voice(freq: 1180, amp: 0.045, decay: 0.07, duration: 0.12, harmonic: 0.1, square: 0.5)])
    }

    func shieldDeflect() {
        enqueue([Voice(freq: 560, sweep: 700, amp: 0.045, decay: 0.1, duration: 0.18, harmonic: 0.2, vibratoRate: 45, vibratoDepth: 70)],
                gain: 0.8)
    }

    func shieldDown() {
        enqueue([Voice(freq: 900, sweep: -760, amp: 0.1, decay: 0.7, duration: 1.4, harmonic: 0.4, vibratoRate: 20, vibratoDepth: 30)],
                [NoiseBurst(amp: 0.2, decay: 0.6, duration: 1.4, cutoff: 0.08)])
    }

    /// The dreadnought announces itself: two low horns a fifth apart.
    func bossHorn() {
        enqueue([Voice(freq: 55, sweep: 6, amp: 0.15, attack: 0.5, decay: 2.2, duration: 4, harmonic: 0.9, square: 0.15),
                 Voice(freq: 82.4, sweep: 6, amp: 0.1, attack: 0.6, decay: 2.2, duration: 4, harmonic: 0.7, delay: 0.25)])
    }

    func bossDeath() {
        enqueue([Voice(freq: 48, sweep: -12, amp: 0.22, attack: 0.02, decay: 2.5, duration: 5, harmonic: 0.8)],
                [NoiseBurst(amp: 0.45, decay: 2.2, duration: 5, cutoff: 0.03),
                 NoiseBurst(amp: 0.3, decay: 0.4, duration: 0.8, cutoff: 0.3, delay: 0.1)])
    }

    /// Bursting out of hyperspace.
    func jumpExit() {
        enqueue([Voice(freq: 1100, sweep: -950, amp: 0.09, decay: 0.5, duration: 1.1, harmonic: 0.5)],
                [NoiseBurst(amp: 0.35, decay: 0.8, duration: 1.8, cutoff: 0.05),
                 NoiseBurst(amp: 0.2, decay: 0.06, duration: 0.15, cutoff: 0.5)])
    }

    // MARK: Whales and races

    /// A whale call: two or three long gliding moans with a slow vibrato, sometimes a high whistle.
    func whaleSong(volume: Float = 1) {
        var v: [Voice] = []
        var delay: Float = 0
        for _ in 0..<Int.random(in: 2...3) {
            let f = Float.random(in: 70...190)
            let len = Float.random(in: 1.6...2.8)
            v.append(Voice(freq: f, sweep: Float.random(in: -40...70) / len, amp: 0.075, attack: 0.5, decay: len * 0.7,
                           duration: len + 0.8, harmonic: 0.55, delay: delay, vibratoRate: Float.random(in: 3...5), vibratoDepth: f * 0.025))
            delay += len * Float.random(in: 0.55...0.9)
        }
        if Bool.random() {
            let f = Float.random(in: 600...900)
            v.append(Voice(freq: f, sweep: Float.random(in: -220...180), amp: 0.025, attack: 0.25, decay: 0.9, duration: 1.6,
                           harmonic: 0.05, delay: delay * 0.6, vibratoRate: 6, vibratoDepth: 12))
        }
        enqueue(v, [NoiseBurst(amp: 0.025, decay: 1.5, duration: 3, cutoff: 0.01)], gain: volume)
    }

    func raceStart() {
        let notes: [Float] = [523.3, 523.3, 784]
        enqueue(notes.enumerated().map { i, f in
            Voice(freq: f, amp: 0.06, decay: i == 2 ? 0.35 : 0.08, duration: i == 2 ? 0.7 : 0.15, harmonic: 0.2, delay: Float(i) * 0.12, square: 0.2)
        })
    }

    /// Each ring rings a little higher than the last.
    func raceGate(_ n: Int) {
        let f: Float = 660 * pow(1.06, Float(min(n, 12)))
        enqueue([Voice(freq: f, amp: 0.05, decay: 0.12, duration: 0.25, harmonic: 0.2),
                 Voice(freq: f * 1.5, amp: 0.035, decay: 0.16, duration: 0.3, harmonic: 0.1, delay: 0.05)])
    }

    /// Fanfare at the finish: the better the medal, the longer the run up.
    func raceFinish(_ medal: Int) {
        let notes: [Float] = [523.3, 659.3, 784, 1046.5, 1318.5]
        let count = 2 + max(0, min(medal, 3))
        enqueue(notes.prefix(count).enumerated().map { i, f in
            Voice(freq: f, amp: 0.055, attack: 0.01, decay: 0.5, duration: 1.0, harmonic: 0.25, delay: Float(i) * 0.09)
        })
    }

    /// A quick rising arpeggio, higher with each kill of a streak.
    func streak(_ n: Int) {
        let base: Float = 660 * pow(1.12, Float(min(n, 6) - 2))
        let ratios: [Float] = [1, 1.25, 1.5, 2]
        enqueue(ratios.enumerated().map { i, r in
            Voice(freq: base * r, amp: 0.05, decay: 0.2, duration: 0.4, harmonic: 0.2, delay: Float(i) * 0.05)
        })
    }

    // MARK: Audio thread

    private func noise() -> Float {
        seed = seed &* 1664525 &+ 1013904223
        return Float(seed >> 9) / Float(1 << 23) * 2 - 1
    }

    private func render(_ out: UnsafeMutablePointer<Float>, _ count: Int, sampleRate: Float) {
        lock.lock()
        if !pending.isEmpty { voices += pending; pending.removeAll() }
        if !pendingNoise.isEmpty { bursts += pendingNoise; pendingNoise.removeAll() }
        voiceCount = voices.count
        lock.unlock()
        let dt = 1 / sampleRate
        let twoPi: Float = 2 * .pi
        let tEngine = engine * effectsVolume, tCruise = cruise * effectsVolume
        let tMusic = music * musicVolume, tAlarm: Float = alarm ? effectsVolume : 0
        for i in 0..<count {
            time += dt
            if i % 32 == 0 {
                smoothEngine += (tEngine - smoothEngine) * 0.01
                smoothCruise += (tCruise - smoothCruise) * 0.006
                smoothMusic += (tMusic - smoothMusic) * 0.004
                smoothAlarm += (tAlarm - smoothAlarm) * 0.05
            }
            var s: Float = 0
            let n = noise()
            // Engine: two detuned low saws softened by a filter, plus hiss.
            let ef = 46 + smoothEngine * 34
            enginePhase += ef * dt
            enginePhase2 += ef * 1.503 * dt
            if enginePhase > 1 { enginePhase -= 1 }
            if enginePhase2 > 1 { enginePhase2 -= 1 }
            let saw = (enginePhase * 2 - 1) * 0.6 + (enginePhase2 * 2 - 1) * 0.4
            rumbleLP += (saw - rumbleLP) * 0.04
            s += rumbleLP * (0.05 + smoothEngine * 0.12)
            roarLP += (n - roarLP) * (0.02 + smoothEngine * 0.03)
            s += roarLP * smoothEngine * 0.35
            // Cruise: rising wind.
            roarLP2 += (n - roarLP2) * (0.01 + smoothCruise * 0.05)
            s += roarLP2 * smoothCruise * 0.9
            // Alarm: two-tone beeps.
            if smoothAlarm > 0.01 {
                alarmPhase += (fmod(time, 0.8) < 0.4 ? 880 : 660) * dt
                if alarmPhase > 1 { alarmPhase -= 1 }
                let on: Float = fmod(time, 0.4) < 0.25 ? 1 : 0
                s += sin(alarmPhase * twoPi) * 0.025 * smoothAlarm * on
            }
            // Event voices.
            var j = 0
            while j < voices.count {
                var v = voices[j]
                if v.delay > 0 {
                    v.delay -= dt
                } else {
                    v.t += dt
                    v.freq += v.sweep * dt
                    let f = v.vibratoDepth > 0 ? v.freq + sin(v.t * v.vibratoRate * twoPi) * v.vibratoDepth : v.freq
                    v.phase += max(f, 1) * dt
                    if v.phase > 1 { v.phase -= 1 }
                    let env = min(v.t / v.attack, 1) * exp(-v.t / v.decay)
                    var w = sin(v.phase * twoPi) + v.harmonic * sin(v.phase * 2 * twoPi)
                    if v.square > 0 { w += v.square * (v.phase < 0.5 ? 1 : -1) }
                    s += w * v.amp * env
                }
                if v.t > v.duration {
                    voices.swapAt(j, voices.count - 1)
                    voices.removeLast()
                    continue
                }
                voices[j] = v
                j += 1
            }
            var k = 0
            while k < bursts.count {
                var b = bursts[k]
                if b.delay > 0 {
                    b.delay -= dt
                } else {
                    b.t += dt
                    b.lp += (n - b.lp) * b.cutoff
                    s += b.lp * b.amp * exp(-b.t / b.decay) * 3
                }
                if b.t > b.duration {
                    bursts.swapAt(k, bursts.count - 1)
                    bursts.removeLast()
                    continue
                }
                bursts[k] = b
                k += 1
            }
            out[i] = tanh(s * master)
        }
        // Keep the phase clock small: Float loses its sixteenths of a millisecond after a few minutes.
        if time >= 64 { time -= 64 }
        // Music: slow pads in a minor mode, a sparse high melody.
        let bufferTime = Float(count) * dt
        clock += Double(count) / Double(sampleRate)
        sequenceCombat(bufferTime: bufferTime)
        musicTimer -= bufferTime
        if musicTimer <= 0 {
            musicTimer = Float.random(in: 2.4...5.0)
            let m = smoothMusic
            if m > 0.02 && voices.count < 40 {
                let roots: [Float] = [110, 98, 130.8, 87.3]
                if Float.random(in: 0...1) < 0.22 { chordIndex = (chordIndex + 1) % roots.count }
                let root = roots[chordIndex]
                let chord: [Float] = [1, 1.2, 1.5, 2]
                for (i, r) in chord.enumerated() where Float.random(in: 0...1) < 0.7 {
                    voices.append(Voice(freq: root * r, amp: 0.022 * m, attack: 1.8, decay: 4.5, duration: 9,
                                        harmonic: 0.3, delay: Float(i) * 0.3, vibratoRate: 0.3, vibratoDepth: 0.4))
                }
                if Float.random(in: 0...1) < 0.45 {
                    let scale: [Float] = [1, 1.125, 1.2, 1.5, 1.6, 2, 2.4]
                    let note = root * 4 * scale[Int.random(in: 0..<scale.count)]
                    voices.append(Voice(freq: note, amp: 0.018 * m, attack: 0.05, decay: 1.8, duration: 4, harmonic: 0.1))
                }
            }
        }
    }

    /// Schedules the sixteenths of the combat groove that fall within the next buffers, at their exact times.
    private func sequenceCombat(bufferTime: Float) {
        smoothCombat += (combat * musicVolume - smoothCombat) * min(1, bufferTime * 0.7)
        guard smoothCombat > 0.02 else { return }
        let sixteenth = 60.0 / 132.0 / 4.0
        if nextStep < clock {
            // (Re)start on a downbeat.
            nextStep = clock + 0.02
            step = 0
        }
        while nextStep < clock + Double(bufferTime) * 2 {
            playStep(step, delay: Float(nextStep - clock), level: smoothCombat)
            step = (step + 1) % 32
            nextStep += sixteenth
        }
    }

    /// One sixteenth of a two-bar groove: kick, snare, hats, a growling bass on the chord root and a few stabs.
    private func playStep(_ i: Int, delay: Float, level c: Float) {
        guard voices.count < 56 else { return }
        let s = i % 16
        if i == 0 && Float.random(in: 0...1) < 0.5 { chordIndex = (chordIndex + 1) % Self.roots.count }
        let root = Self.roots[chordIndex % Self.roots.count]
        switch s {
        case 0, 6, 8, 11:
            voices.append(Voice(freq: 150, sweep: -620, amp: 0.2 * c, attack: 0.002, decay: 0.11, duration: 0.22, harmonic: 0.15, delay: delay))
        default:
            break
        }
        if s == 4 || s == 12 {
            bursts.append(NoiseBurst(amp: 0.075 * c, decay: 0.09, duration: 0.2, cutoff: 0.45, delay: delay))
            voices.append(Voice(freq: 200, sweep: -160, amp: 0.05 * c, attack: 0.002, decay: 0.06, duration: 0.12, harmonic: 0.3, delay: delay))
        }
        if s % 2 == 1 {
            bursts.append(NoiseBurst(amp: (s % 4 == 3 ? 0.03 : 0.018) * c, decay: 0.018, duration: 0.05, cutoff: 0.92, delay: delay))
        }
        switch s {
        case 0, 3, 6, 8, 10, 14:
            let f = root * (s == 10 ? 0.75 : 0.5)
            voices.append(Voice(freq: f, amp: 0.075 * c, attack: 0.006, decay: 0.14, duration: 0.24, harmonic: 0.7, delay: delay, square: 0.35))
        default:
            break
        }
        switch i {
        case 2, 7, 13, 18, 23, 29:
            let f = root * Self.stabScale[Int.random(in: 0..<Self.stabScale.count)]
            voices.append(Voice(freq: f, amp: 0.028 * c, attack: 0.004, decay: 0.09, duration: 0.18, harmonic: 0.2, delay: delay, square: 0.25))
        default:
            break
        }
    }
}
