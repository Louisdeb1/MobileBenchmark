import Foundation

/// CI check, launched with `-verify`: plays each sheet's reference solution through the real
/// game rules, at 60 and 120 frames per second, and writes the outcome to Documents/verify.txt.
enum TraceVerify {
    static var isActive: Bool { ProcessInfo.processInfo.arguments.contains("-verify") }

    static func run(audio: TraceAudio, progress: TraceProgress) {
        audio.enabled = false
        var lines: [String] = []
        var failures = 0
        for index in Levels.all.indices {
            let level = Levels.all[index]
            var outcomes: [String] = []
            var ink = 0.0
            for rate in [60.0, 120.0] {
                let (phase, used) = play(index, rate: rate, audio: audio, progress: progress)
                ink = used
                switch phase {
                case .won(let stars):
                    outcomes.append("\(Int(rate)) Hz: \(stars)★")
                    if stars < 3 { failures += 1 }
                case .failed(let reason):
                    outcomes.append("\(Int(rate)) Hz: échec (\(reason))")
                    failures += 1
                default:
                    outcomes.append("\(Int(rate)) Hz: sans fin")
                    failures += 1
                }
            }
            let number = String(format: "%2d", index + 1)
            lines.append("\(number) \(level.title) | encre \(Int(ink.rounded())) / par \(Int(level.par)) / réserve \(Int(level.ink)) | "
                         + outcomes.joined(separator: " | "))
        }
        lines.append(failures == 0 ? "RESULT OK" : "RESULT FAIL \(failures)")
        let text = lines.joined(separator: "\n") + "\n"
        print(text)
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? text.write(to: docs.appendingPathComponent("verify.txt"), atomically: true, encoding: .utf8)
        }
    }

    /// One run with simulated frames, stopped as soon as the marble wins or fails.
    private static func play(_ index: Int, rate: Double, audio: TraceAudio, progress: TraceProgress) -> (Phase, Double) {
        let game = TraceGame(index: index, audio: audio, progress: progress)
        for stroke in Reference.solutions[index] { game.loadStroke(stroke.points) }
        game.release()
        var date = Date(timeIntervalSinceReferenceDate: 0)
        var frames = 0
        while game.phase == .running && frames < Int(rate) * 30 {
            game.advance(to: date)
            date += 1 / rate
            frames += 1
        }
        return (game.phase, game.inkUsed)
    }
}
