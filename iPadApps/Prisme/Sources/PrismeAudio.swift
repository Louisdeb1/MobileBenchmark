import AVFoundation
import Foundation

/// Procedural sound: a 128 BPM sequencer whose layers follow the arena's intensity, and synthesized effects.
final class PrismeAudio {
    // Written by the game (main thread), read by the audio thread.
    var intensity: Float = 0       // 0…1, how many layers of music play
    var playing = false            // false on menus: only the arpeggio and pads
    var musicVolume: Float = 0.7
    var effectsVolume: Float = 0.9

    private let audioEngine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let lock = NSLock()
    private var pending: [Voice] = []
    private var pendingNoise: [NoiseBurst] = []
    private var started = false
    private var lastShot: CFTimeInterval = 0

    struct Voice {
        var freq: Float
        var sweep: Float = 0
        var amp: Float
        var attack: Float = 0.004
        var decay: Float
        var duration: Float
        var harmonic: Float = 0.25
        var delay: Float = 0
        var square: Float = 0
        var t: Float = 0
        var phase: Float = 0
    }

    struct NoiseBurst {
        var amp: Float
        var decay: Float
        var duration: Float
        var cutoff: Float
        var delay: Float = 0
        var high = false
        var t: Float = 0
        var lp: Float = 0
    }

    // Audio thread state.
    private var voices: [Voice] = []
    private var bursts: [NoiseBurst] = []
    private var seed: UInt32 = 2024
    private var stepClock: Float = 0
    private var step = 0
    private var smoothIntensity: Float = 0
    private var smoothMusic: Float = 0
    private var playingLevel: Float = 0
    private var echo = [Float](repeating: 0, count: 15_504)
    private var echoIndex = 0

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
        if voices.count + pending.count < 70 {
            pending += v.map { var x = $0; x.amp *= k; return x }
        }
        if bursts.count + pendingNoise.count < 40 {
            pendingNoise += n.map { var x = $0; x.amp *= k; return x }
        }
        lock.unlock()
    }

    // MARK: Effects

    func shot() {
        let now = CACurrentMediaTime()
        guard now - lastShot > 0.075 else { return }
        lastShot = now
        enqueue([Voice(freq: 1900, sweep: -9000, amp: 0.022, decay: 0.03, duration: 0.07, harmonic: 0.2, square: 0.2)])
    }

    func hit() {
        enqueue([Voice(freq: 520, sweep: -900, amp: 0.03, decay: 0.03, duration: 0.07, harmonic: 0.5)])
    }

    func explode(_ kind: EnemyKind) {
        let big = kind == .well
        let small = kind == .sprig || kind == .swarm
        let pitch: Float
        switch kind {
        case .shard: pitch = 330
        case .spindle: pitch = 392
        case .bramble: pitch = 262
        case .sprig, .swarm: pitch = 523
        case .prism: pitch = 659
        case .well: pitch = 98
        }
        let amp: Float = big ? 0.2 : (small ? 0.05 : 0.08)
        enqueue([Voice(freq: pitch, sweep: -pitch * 2.5, amp: amp * 0.6, decay: 0.08, duration: 0.25, harmonic: 0.6, square: 0.25)],
                [NoiseBurst(amp: amp, decay: big ? 0.5 : 0.12, duration: big ? 1.4 : 0.4, cutoff: big ? 0.08 : 0.25)])
    }

    func geom(_ multiplier: Int) {
        let semis = Float(min(multiplier, 48) % 24)
        let f = 784 * pow(2, semis / 24)
        enqueue([Voice(freq: f, amp: 0.025, decay: 0.06, duration: 0.14, harmonic: 0.1)])
    }

    func death() {
        enqueue([Voice(freq: 220, sweep: -180, amp: 0.2, attack: 0.01, decay: 0.9, duration: 2.2, harmonic: 0.7, square: 0.2),
                 Voice(freq: 55, amp: 0.2, attack: 0.01, decay: 1.2, duration: 2.5, harmonic: 0.5)],
                [NoiseBurst(amp: 0.35, decay: 0.9, duration: 2.5, cutoff: 0.05),
                 NoiseBurst(amp: 0.2, decay: 0.15, duration: 0.4, cutoff: 0.6, high: true)])
    }

    func bomb() {
        enqueue([Voice(freq: 80, sweep: 900, amp: 0.12, attack: 0.02, decay: 0.5, duration: 1.0, harmonic: 0.6, square: 0.3),
                 Voice(freq: 40, amp: 0.22, attack: 0.01, decay: 1.0, duration: 2.0, harmonic: 0.4)],
                [NoiseBurst(amp: 0.4, decay: 0.8, duration: 2.0, cutoff: 0.07)])
    }

    func wellBurst() {
        enqueue([Voice(freq: 1200, sweep: -1100, amp: 0.08, decay: 0.3, duration: 0.6, harmonic: 0.3, square: 0.4)],
                [NoiseBurst(amp: 0.25, decay: 0.4, duration: 1.0, cutoff: 0.12)])
    }

    func newEnemy() {
        enqueue([Voice(freq: 440, amp: 0.05, decay: 0.12, duration: 0.25, harmonic: 0.3, square: 0.3),
                 Voice(freq: 660, amp: 0.05, decay: 0.15, duration: 0.3, harmonic: 0.3, delay: 0.12, square: 0.3)])
    }

    func reward() {
        let notes: [Float] = [523.3, 659.3, 784, 1046.5]
        enqueue(notes.enumerated().map { i, f in
            Voice(freq: f, amp: 0.05, decay: 0.2, duration: 0.45, harmonic: 0.2, delay: Float(i) * 0.08)
        })
    }

    func gameOver() {
        let notes: [Float] = [440, 392, 329.6, 261.6]
        enqueue(notes.enumerated().map { i, f in
            Voice(freq: f, amp: 0.06, attack: 0.02, decay: 0.5, duration: 1.2, harmonic: 0.4, delay: Float(i) * 0.22, square: 0.15)
        })
    }

    func click() {
        enqueue([Voice(freq: 900, amp: 0.035, decay: 0.04, duration: 0.1, harmonic: 0.1)])
    }

    func launch() {
        enqueue([Voice(freq: 220, sweep: 600, amp: 0.06, attack: 0.05, decay: 0.4, duration: 0.8, harmonic: 0.4, square: 0.2)],
                [NoiseBurst(amp: 0.12, decay: 0.5, duration: 1.0, cutoff: 0.05)])
    }

    // MARK: Audio thread

    private func noise() -> Float {
        seed = seed &* 1664525 &+ 1013904223
        return Float(seed >> 9) / Float(1 << 23) * 2 - 1
    }

    /// One sixteenth of the sequencer. A minor, F, C, G; two bars each.
    private func sequence() {
        let level = smoothIntensity
        let music = smoothMusic
        guard music > 0.01 else { return }
        let roots: [Float] = [55, 43.65, 65.41, 49]
        let minor: [Float] = [1, 1.189, 1.498, 2, 2.378, 2.997]
        let major: [Float] = [1, 1.26, 1.498, 2, 2.52, 2.997]
        let bar = (step / 16) % 8
        let chordIndex = bar / 2
        let root = roots[chordIndex]
        let chord = chordIndex == 0 ? minor : major
        let s = step % 16
        let p = playingLevel

        // Pad at the start of every bar.
        if s == 0 {
            for (i, r) in [1, 1.498, 2.0, 2.52].enumerated() {
                let ratio = Float(r) * (i == 3 && chordIndex == 0 ? 0.944 : 1)
                voices.append(Voice(freq: root * 4 * ratio, amp: 0.012 * music, attack: 0.6, decay: 1.6, duration: 3.2,
                                    harmonic: 0.35))
            }
        }
        // Arpeggio, always present, brighter as the arena heats up.
        let pattern = [0, 2, 3, 1, 4, 2, 3, 5]
        let note = root * 8 * chord[pattern[s % 8]] * (s >= 8 && level > 0.5 ? 2 : 1)
        voices.append(Voice(freq: note, amp: (0.016 + 0.012 * level) * music, decay: 0.07 + 0.05 * level, duration: 0.2,
                            harmonic: 0.2 + 0.3 * level, square: 0.1 + 0.25 * level))
        guard p > 0.05 else { return }
        // Bass on eighths.
        if s % 2 == 0 {
            let octave: Float = s % 4 == 2 ? 2 : 1
            voices.append(Voice(freq: root * 2 * octave, amp: 0.05 * music * p, decay: 0.09, duration: 0.18,
                                harmonic: 0.6, square: 0.25))
        }
        // Kick on the beat once things heat up.
        if s % 4 == 0 && level > 0.15 {
            voices.append(Voice(freq: 140, sweep: -520, amp: 0.13 * music * p, attack: 0.002, decay: 0.12, duration: 0.24,
                                harmonic: 0))
        }
        // Hats on the off-beats, then sixteenths.
        if (s % 4 == 2 && level > 0.3) || (level > 0.7 && s % 2 == 1) {
            bursts.append(NoiseBurst(amp: 0.022 * music * p, decay: 0.025, duration: 0.05, cutoff: 0.9, high: true))
        }
        // Snare on 2 and 4 near the top.
        if (s == 4 || s == 12) && level > 0.55 {
            bursts.append(NoiseBurst(amp: 0.05 * music * p, decay: 0.08, duration: 0.18, cutoff: 0.5))
            voices.append(Voice(freq: 190, sweep: -200, amp: 0.03 * music * p, decay: 0.06, duration: 0.12, harmonic: 0.3))
        }
    }

    private func render(_ out: UnsafeMutablePointer<Float>, _ count: Int, sampleRate: Float) {
        lock.lock()
        if !pending.isEmpty { voices += pending; pending.removeAll() }
        if !pendingNoise.isEmpty { bursts += pendingNoise; pendingNoise.removeAll() }
        lock.unlock()
        let dt = 1 / sampleRate
        let twoPi: Float = 2 * .pi
        let sixteenth: Float = 60 / 128 / 4
        let targetIntensity = intensity
        let targetMusic = musicVolume
        let targetPlaying: Float = playing ? 1 : 0
        for i in 0..<count {
            if i % 64 == 0 {
                smoothIntensity += (targetIntensity - smoothIntensity) * 0.01
                smoothMusic += (targetMusic - smoothMusic) * 0.02
                playingLevel += (targetPlaying - playingLevel) * 0.01
            }
            stepClock -= dt
            if stepClock <= 0 {
                stepClock += sixteenth
                sequence()
                step += 1
            }
            var s: Float = 0
            let n = noise()
            var j = 0
            while j < voices.count {
                var v = voices[j]
                if v.delay > 0 {
                    v.delay -= dt
                } else {
                    v.t += dt
                    v.freq += v.sweep * dt
                    v.phase += max(v.freq, 1) * dt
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
                    let sample = b.high ? n - b.lp : b.lp
                    s += sample * b.amp * exp(-b.t / b.decay) * 3
                }
                if b.t > b.duration {
                    bursts.swapAt(k, bursts.count - 1)
                    bursts.removeLast()
                    continue
                }
                bursts[k] = b
                k += 1
            }
            // A dotted-eighth echo gives the synths some space.
            let delayed = echo[echoIndex]
            let wet = s + delayed * 0.32
            echo[echoIndex] = wet * 0.55
            echoIndex = (echoIndex + 1) % echo.count
            out[i] = tanh((s + delayed * 0.3) * 0.95)
        }
    }
}
