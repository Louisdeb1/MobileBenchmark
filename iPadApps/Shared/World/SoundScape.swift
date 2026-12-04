import AVFoundation
import Foundation

/// Fully procedural soundscape: wind, waves, rain, birds, crickets, footsteps, chimes and a gentle generative music.
final class SoundScape {
    // Levels written by the game (main thread), read by the audio thread.
    var wind: Float = 0.2
    var waves: Float = 0
    var rain: Float = 0
    var birds: Float = 0
    var crickets: Float = 0
    var music: Float = 0.5
    var master: Float = 0.9
    var musicEnabled = true
    var effectsEnabled = true
    /// Volumes from the settings (0…1).
    var musicVolume: Float = 1
    var ambienceVolume: Float = 1
    var effectsVolume: Float = 1
    var animalsEnabled = true

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let lock = NSLock()
    private var pending: [Voice] = []
    private var pendingNoise: [NoiseBurst] = []
    private var started = false

    struct Voice {
        var freq: Float
        var sweep: Float = 0        // Hz per second
        var amp: Float
        var attack: Float = 0.005
        var decay: Float            // seconds (exponential)
        var duration: Float
        var harmonic: Float = 0.25
        var delay: Float = 0
        var t: Float = 0
        var phase: Float = 0
        var vibratoRate: Float = 0
        var vibratoDepth: Float = 0
        var h3: Float = 0
    }

    struct NoiseBurst {
        var amp: Float
        var decay: Float
        var duration: Float
        var cutoff: Float           // 0..1 lowpass coefficient
        var delay: Float = 0
        var t: Float = 0
        var lp: Float = 0
    }

    // Audio-thread state.
    private var voices: [Voice] = []
    private var bursts: [NoiseBurst] = []
    private var seed: UInt32 = 12345
    private var windLP: Float = 0, windLP2: Float = 0, waveLP: Float = 0, rainLP: Float = 0
    private var time: Float = 0
    private var birdTimer: Float = 1
    private var cricketPhase: Float = 0
    private var musicTimer: Float = 2
    private var chordIndex = 0
    private var smoothed = [Float](repeating: 0, count: 6)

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
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.9
        try? engine.start()
    }

    func stop() {
        engine.pause()
    }

    func resume() {
        if started { try? engine.start() }
    }

    // MARK: Events (main thread)

    private func enqueue(_ v: [Voice], _ n: [NoiseBurst] = [], gain: Float = 1) {
        guard effectsEnabled else { return }
        let k = effectsVolume * gain
        guard k > 0.001 else { return }
        lock.lock()
        pending += v.map { var x = $0; x.amp *= k; return x }
        pendingNoise += n.map { var x = $0; x.amp *= k; return x }
        lock.unlock()
    }

    /// Synthesized animal calls (volume already includes distance attenuation).
    func animal(_ call: FaunaCall, volume: Float) {
        guard animalsEnabled else { return }
        let v = min(max(volume, 0), 1)
        var voices: [Voice] = []
        var noise: [NoiseBurst] = []
        func r(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b) }
        switch call {
        case .moo:
            let f = r(105, 130)
            voices.append(Voice(freq: f, sweep: -8, amp: 0.16, attack: 0.18, decay: 0.9, duration: 1.6, harmonic: 0.9,
                                vibratoRate: 4, vibratoDepth: 2.5, h3: 0.6))
        case .baa:
            let f = r(330, 420)
            for k in 0..<2 {
                voices.append(Voice(freq: f, sweep: -30, amp: 0.08, attack: 0.04, decay: 0.3, duration: 0.55, harmonic: 0.8,
                                    delay: Float(k) * 0.5, vibratoRate: 11, vibratoDepth: 28, h3: 0.7))
            }
        case .neigh:
            voices.append(Voice(freq: r(650, 760), sweep: -420, amp: 0.07, attack: 0.05, decay: 0.6, duration: 1.1, harmonic: 0.6,
                                vibratoRate: 15, vibratoDepth: 55, h3: 0.4))
            noise.append(NoiseBurst(amp: 0.05, decay: 0.15, duration: 0.3, cutoff: 0.2, delay: 1.0))
        case .oink:
            for k in 0..<Int.random(in: 2...3) {
                voices.append(Voice(freq: r(180, 230), sweep: -160, amp: 0.08, attack: 0.01, decay: 0.09, duration: 0.2,
                                    harmonic: 0.95, delay: Float(k) * 0.22, h3: 0.8))
            }
        case .cluck:
            for k in 0..<Int.random(in: 2...5) {
                voices.append(Voice(freq: r(520, 700), sweep: -300, amp: 0.05, attack: 0.004, decay: 0.04, duration: 0.1,
                                    harmonic: 0.7, delay: Float(k) * r(0.12, 0.2), h3: 0.5))
            }
        case .rooster:
            let notes: [(Float, Float, Float)] = [(560, 0, 0.18), (720, 0.2, 0.2), (820, 0.42, 0.55), (620, 1.0, 0.25)]
            for (f, d, len) in notes {
                voices.append(Voice(freq: f, sweep: 60, amp: 0.06, attack: 0.02, decay: len, duration: len * 1.6, harmonic: 0.8,
                                    delay: d, vibratoRate: 18, vibratoDepth: 25, h3: 0.6))
            }
        case .quack:
            for k in 0..<Int.random(in: 2...4) {
                voices.append(Voice(freq: r(420, 520), sweep: -250, amp: 0.06, attack: 0.008, decay: 0.08, duration: 0.18,
                                    harmonic: 0.95, delay: Float(k) * 0.2, h3: 0.9))
            }
        case .bark:
            for k in 0..<Int.random(in: 1...3) {
                voices.append(Voice(freq: r(380, 480), sweep: -900, amp: 0.09, attack: 0.005, decay: 0.07, duration: 0.15,
                                    harmonic: 0.8, delay: Float(k) * 0.28, h3: 0.6))
                noise.append(NoiseBurst(amp: 0.06, decay: 0.05, duration: 0.12, cutoff: 0.3, delay: Float(k) * 0.28))
            }
        case .meow:
            voices.append(Voice(freq: r(520, 620), sweep: -260, amp: 0.05, attack: 0.08, decay: 0.35, duration: 0.7, harmonic: 0.5,
                                vibratoRate: 6, vibratoDepth: 12, h3: 0.3))
        case .howl:
            voices.append(Voice(freq: r(360, 420), sweep: 45, amp: 0.06, attack: 0.6, decay: 2.2, duration: 3.6, harmonic: 0.25,
                                vibratoRate: 5, vibratoDepth: 9, h3: 0.1))
        case .growl:
            voices.append(Voice(freq: r(70, 90), sweep: -5, amp: 0.12, attack: 0.1, decay: 0.8, duration: 1.4, harmonic: 0.9,
                                vibratoRate: 24, vibratoDepth: 12, h3: 0.8))
            noise.append(NoiseBurst(amp: 0.05, decay: 0.6, duration: 1.2, cutoff: 0.04))
        case .whale:
            voices.append(Voice(freq: r(85, 110), sweep: 35, amp: 0.12, attack: 1.0, decay: 2.8, duration: 5.5, harmonic: 0.3,
                                vibratoRate: 0.7, vibratoDepth: 6, h3: 0.15))
            voices.append(Voice(freq: r(520, 680), sweep: -140, amp: 0.035, attack: 0.8, decay: 2.0, duration: 4, harmonic: 0.1,
                                delay: 1.6, vibratoRate: 1.4, vibratoDepth: 18))
        case .dolphin:
            voices.append(Voice(freq: r(5200, 6400), sweep: -3600, amp: 0.025, attack: 0.01, decay: 0.25, duration: 0.45, harmonic: 0.05))
            for k in 0..<8 {
                noise.append(NoiseBurst(amp: 0.03, decay: 0.006, duration: 0.02, cutoff: 0.9, delay: 0.5 + Float(k) * 0.035))
            }
        case .eagle:
            voices.append(Voice(freq: r(2300, 2700), sweep: -1300, amp: 0.035, attack: 0.02, decay: 0.45, duration: 0.8, harmonic: 0.2,
                                vibratoRate: 32, vibratoDepth: 160))
        case .squeak:
            voices.append(Voice(freq: r(2600, 3200), sweep: -900, amp: 0.025, attack: 0.004, decay: 0.05, duration: 0.12, harmonic: 0.1))
        case .seal:
            for k in 0..<3 {
                voices.append(Voice(freq: r(260, 320), sweep: -120, amp: 0.07, attack: 0.01, decay: 0.12, duration: 0.25,
                                    harmonic: 0.95, delay: Float(k) * 0.3, h3: 0.9))
            }
        case .owl:
            voices.append(Voice(freq: 420, sweep: -40, amp: 0.05, attack: 0.05, decay: 0.3, duration: 0.6, harmonic: 0.1))
            voices.append(Voice(freq: 400, sweep: -60, amp: 0.05, attack: 0.08, decay: 0.6, duration: 1.2, harmonic: 0.1,
                                delay: 0.7, vibratoRate: 9, vibratoDepth: 12))
        }
        enqueue(voices, noise, gain: v)
    }

    func footstep(surface: Int) {
        // 0 grass, 1 sand, 2 stone/wood, 3 water
        let cut: Float = [0.08, 0.05, 0.35, 0.12][min(max(surface, 0), 3)]
        let amp: Float = [0.10, 0.08, 0.12, 0.14][min(max(surface, 0), 3)]
        enqueue([], [NoiseBurst(amp: amp, decay: surface == 3 ? 0.12 : 0.045, duration: 0.18, cutoff: cut)])
    }

    func chime() {
        let notes: [Float] = [880, 1108.7, 1318.5, 1760]
        enqueue(notes.enumerated().map { i, f in Voice(freq: f, amp: 0.10, decay: 0.9, duration: 2, harmonic: 0.3, delay: Float(i) * 0.07) })
    }

    func bigChord() {
        let notes: [Float] = [220, 277.2, 329.6, 440, 554.4, 659.3]
        enqueue(notes.enumerated().map { i, f in Voice(freq: f, amp: 0.07, attack: 0.6, decay: 3.5, duration: 7, harmonic: 0.4, delay: Float(i) * 0.12) })
    }

    func shrineSound() {
        let notes: [Float] = [392, 523.3, 659.3, 784, 1046.5]
        enqueue(notes.enumerated().map { i, f in Voice(freq: f, sweep: 0, amp: 0.08, attack: 0.2, decay: 2.2, duration: 5, harmonic: 0.5, delay: Float(i) * 0.18) })
    }

    func splash() {
        enqueue([], [NoiseBurst(amp: 0.18, decay: 0.25, duration: 0.7, cutoff: 0.15)])
    }

    func whoosh() {
        enqueue([], [NoiseBurst(amp: 0.12, decay: 0.35, duration: 0.8, cutoff: 0.03)])
    }

    func click() {
        enqueue([Voice(freq: 660, amp: 0.06, decay: 0.08, duration: 0.2, harmonic: 0.1)])
    }

    func open() {
        enqueue([Voice(freq: 180, sweep: 120, amp: 0.08, decay: 0.3, duration: 0.5, harmonic: 0.6)], [NoiseBurst(amp: 0.08, decay: 0.2, duration: 0.4, cutoff: 0.2)])
        chime()
    }

    // MARK: Survival effects

    /// Axe on wood: a dull knock with a woody resonance.
    func chop() {
        enqueue([Voice(freq: 140, sweep: -60, amp: 0.12, decay: 0.09, duration: 0.25, harmonic: 0.7)],
                [NoiseBurst(amp: 0.16, decay: 0.05, duration: 0.2, cutoff: 0.22)])
    }

    /// Pick on stone: a bright metallic tick.
    func mine() {
        enqueue([Voice(freq: 1250, sweep: -300, amp: 0.07, decay: 0.07, duration: 0.2, harmonic: 0.5, h3: 0.3)],
                [NoiseBurst(amp: 0.14, decay: 0.03, duration: 0.12, cutoff: 0.6)])
    }

    /// Picking up something soft (fibres, berries).
    func gather() {
        enqueue([], [NoiseBurst(amp: 0.09, decay: 0.08, duration: 0.2, cutoff: 0.12)])
    }

    /// Weapon striking an animal.
    func strike() {
        enqueue([Voice(freq: 90, sweep: -40, amp: 0.14, decay: 0.1, duration: 0.25, harmonic: 0.3)],
                [NoiseBurst(amp: 0.12, decay: 0.06, duration: 0.15, cutoff: 0.3)])
    }

    /// The player is hurt.
    func hurt() {
        enqueue([Voice(freq: 220, sweep: -120, amp: 0.1, decay: 0.2, duration: 0.4, harmonic: 0.4)],
                [NoiseBurst(amp: 0.1, decay: 0.1, duration: 0.25, cutoff: 0.08)])
    }

    /// Crafting or placing a piece: two wooden knocks.
    func build() {
        enqueue([Voice(freq: 170, amp: 0.1, decay: 0.07, duration: 0.2, harmonic: 0.6),
                 Voice(freq: 150, amp: 0.1, decay: 0.07, duration: 0.2, harmonic: 0.6, delay: 0.12)],
                [NoiseBurst(amp: 0.08, decay: 0.04, duration: 0.12, cutoff: 0.25)])
    }

    /// Eating: soft crunches.
    func eat() {
        enqueue([], [NoiseBurst(amp: 0.07, decay: 0.05, duration: 0.12, cutoff: 0.18),
                     NoiseBurst(amp: 0.06, decay: 0.05, duration: 0.12, cutoff: 0.18, delay: 0.18)])
    }

    /// Distant wolf howl.
    func howl(volume: Float) {
        enqueue([Voice(freq: 380, sweep: 90, amp: 0.06, attack: 0.4, decay: 1.4, duration: 2.6, harmonic: 0.15,
                       vibratoRate: 5, vibratoDepth: 8)], gain: volume)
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
        lock.unlock()
        let dt = 1 / sampleRate
        let amb = ambienceVolume
        let targets: [Float] = [wind * amb, waves * amb, rain * amb, birds * amb, crickets * amb, musicEnabled ? music * musicVolume : 0]
        let twoPi: Float = 2 * .pi
        for i in 0..<count {
            time += dt
            if i % 64 == 0 {
                for k in 0..<6 { smoothed[k] += (targets[k] - smoothed[k]) * 0.002 * 64 / 64 * 8 }
            }
            let w = smoothed[0], wv = smoothed[1], rn = smoothed[2]
            var s: Float = 0
            let n = noise()
            // Wind: doubly filtered noise with slow gusts.
            let gust = 0.6 + 0.4 * sin(time * 0.31) * sin(time * 0.13 + 1)
            windLP += (n - windLP) * (0.012 + w * 0.02)
            windLP2 += (windLP - windLP2) * 0.05
            s += windLP2 * w * gust * 2.2
            // Waves: low noise with a swell envelope.
            waveLP += (n - waveLP) * 0.03
            let swell = pow(max(0, sin(time * 0.9)), 3) * 0.8 + 0.2
            s += waveLP * wv * swell * 1.1
            // Rain: bright noise.
            rainLP += (n - rainLP) * 0.5
            s += (n - rainLP) * rn * 0.12
            // Crickets.
            if smoothed[4] > 0.01 {
                cricketPhase += 4600 * dt
                let pulse = max(0, sin(time * 2 * .pi * 28)) * (sin(time * 2.1) > 0.3 ? 1 : 0)
                s += sin(cricketPhase * twoPi) * pulse * smoothed[4] * 0.03
                if cricketPhase > 1 { cricketPhase -= 1 }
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
                    if v.h3 > 0 { w += v.h3 * sin(v.phase * 3 * twoPi) }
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
        // Birds and music are scheduled per buffer.
        let bufferTime = Float(count) * dt
        birdTimer -= bufferTime
        if birdTimer <= 0 {
            birdTimer = Float.random(in: 0.6...3.5) / max(smoothed[3], 0.05)
            if smoothed[3] > 0.05 && voices.count < 40 {
                let base = Float.random(in: 2200...4200)
                let notes = Int.random(in: 2...5)
                for c in 0..<notes {
                    voices.append(Voice(freq: base * Float.random(in: 0.9...1.15), sweep: Float.random(in: -9000...9000),
                                        amp: 0.025 * smoothed[3], attack: 0.004, decay: 0.05, duration: 0.12, harmonic: 0.05,
                                        delay: Float(c) * Float.random(in: 0.09...0.16)))
                }
            }
        }
        musicTimer -= bufferTime
        if musicTimer <= 0 {
            musicTimer = Float.random(in: 1.6...3.6)
            let m = smoothed[5]
            if m > 0.02 && voices.count < 40 {
                // Slowly wandering pentatonic chords.
                let roots: [Float] = [196, 220, 174.6, 261.6]
                if Float.random(in: 0...1) < 0.18 { chordIndex = (chordIndex + 1) % roots.count }
                let root = roots[chordIndex]
                let scale: [Float] = [1, 9 / 8, 5 / 4, 3 / 2, 5 / 3, 2, 9 / 4, 5 / 2]
                let note = root * 2 * scale[Int.random(in: 0..<scale.count)]
                voices.append(Voice(freq: note, amp: 0.035 * m, attack: 0.01, decay: 1.6, duration: 4, harmonic: 0.2))
                if Float.random(in: 0...1) < 0.3 {
                    voices.append(Voice(freq: root, amp: 0.03 * m, attack: 1.2, decay: 3.5, duration: 8, harmonic: 0.35))
                }
            }
        }
    }
}
