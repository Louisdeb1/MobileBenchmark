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

    private func enqueue(_ v: [Voice], _ n: [NoiseBurst] = []) {
        guard effectsEnabled else { return }
        lock.lock()
        pending += v
        pendingNoise += n
        lock.unlock()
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
        let targets: [Float] = [wind, waves, rain, birds, crickets, musicEnabled ? music : 0]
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
                    v.phase += v.freq * dt
                    if v.phase > 1 { v.phase -= 1 }
                    let env = min(v.t / v.attack, 1) * exp(-v.t / v.decay)
                    s += (sin(v.phase * twoPi) + v.harmonic * sin(v.phase * 2 * twoPi)) * v.amp * env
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
