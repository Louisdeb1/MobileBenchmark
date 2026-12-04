import AVFoundation
import Foundation

/// Small synthesized sounds: pen, knocks, springs, chimes. No music: the sheet stays quiet.
final class TraceAudio {
    var enabled = true

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let lock = NSLock()
    private var pending: [Voice] = []
    private var voices: [Voice] = []
    private var started = false
    private var seed: UInt32 = 99

    struct Voice {
        var freq: Float
        var sweep: Float = 0
        var amp: Float
        var attack: Float = 0.003
        var decay: Float
        var duration: Float
        var harmonic: Float = 0.2
        var noise: Float = 0
        var vibrato: Float = 0
        var delay: Float = 0
        var t: Float = 0
        var phase: Float = 0
        var lp: Float = 0
    }

    func start() {
        guard !started else { return }
        started = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, list -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(list)
            guard let buffer = abl.first, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            self.render(data, Int(frameCount))
            return noErr
        }
        source = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try? engine.start()
    }

    func pause() { engine.pause() }

    func resume() {
        if started { try? engine.start() }
    }

    private func play(_ v: [Voice]) {
        guard enabled else { return }
        lock.lock()
        if voices.count + pending.count < 40 { pending += v }
        lock.unlock()
    }

    // MARK: Sounds

    func pen() {
        play([Voice(freq: 2400, amp: 0.02, decay: 0.05, duration: 0.1, harmonic: 0, noise: 1)])
    }

    func click() {
        play([Voice(freq: 1200, amp: 0.035, decay: 0.03, duration: 0.07, harmonic: 0.1)])
    }

    func release() {
        play([Voice(freq: 300, sweep: 500, amp: 0.04, attack: 0.02, decay: 0.15, duration: 0.3, harmonic: 0.3),
              Voice(freq: 1500, amp: 0.03, decay: 0.1, duration: 0.25, harmonic: 0, noise: 0.7)])
    }

    func tap(strength: Double) {
        let s = Float(strength)
        play([Voice(freq: 380 + 220 * s, sweep: -300, amp: 0.03 + 0.06 * s, decay: 0.035, duration: 0.09, harmonic: 0.6)])
    }

    func bumper() {
        play([Voice(freq: 330, sweep: 420, amp: 0.07, decay: 0.16, duration: 0.35, harmonic: 0.2, vibrato: 24)])
    }

    func portal() {
        let notes: [Float] = [523.3, 784, 1046.5]
        play(notes.enumerated().map { i, f in
            Voice(freq: f, amp: 0.04, decay: 0.12, duration: 0.3, harmonic: 0.3, delay: Float(i) * 0.05)
        })
    }

    func success(stars: Int) {
        let notes: [Float] = [523.3, 659.3, 784, 1046.5, 1318.5]
        play(notes.prefix(stars + 2).enumerated().map { i, f in
            Voice(freq: f, amp: 0.06, attack: 0.005, decay: 0.35, duration: 0.9, harmonic: 0.25, delay: Float(i) * 0.11)
        })
    }

    func fail() {
        play([Voice(freq: 330, sweep: -160, amp: 0.06, decay: 0.2, duration: 0.45, harmonic: 0.5),
              Voice(freq: 247, sweep: -120, amp: 0.05, decay: 0.25, duration: 0.5, harmonic: 0.5, delay: 0.14)])
    }

    // MARK: Audio thread

    private func render(_ out: UnsafeMutablePointer<Float>, _ count: Int) {
        lock.lock()
        if !pending.isEmpty { voices += pending; pending.removeAll() }
        lock.unlock()
        let dt: Float = 1 / 44100
        let twoPi: Float = 2 * .pi
        for i in 0..<count {
            seed = seed &* 1664525 &+ 1013904223
            let n = Float(seed >> 9) / Float(1 << 23) * 2 - 1
            var s: Float = 0
            var j = 0
            while j < voices.count {
                var v = voices[j]
                if v.delay > 0 {
                    v.delay -= dt
                } else {
                    v.t += dt
                    v.freq += v.sweep * dt
                    let f = v.vibrato > 0 ? v.freq * (1 + 0.04 * sin(v.t * v.vibrato * twoPi)) : v.freq
                    v.phase += max(f, 1) * dt
                    if v.phase > 1 { v.phase -= 1 }
                    let env = min(v.t / v.attack, 1) * exp(-v.t / v.decay)
                    var w = sin(v.phase * twoPi) + v.harmonic * sin(v.phase * 2 * twoPi)
                    if v.noise > 0 {
                        v.lp += (n - v.lp) * 0.35
                        w = w * (1 - v.noise) + (n - v.lp) * v.noise
                    }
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
            out[i] = tanh(s)
        }
    }
}
