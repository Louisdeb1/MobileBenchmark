import Foundation

/// CI check, launched with `-verify`: plays each sheet's reference solution through the real
/// game rules, at 60 and 120 frames per second and with uneven frames (a display that stutters),
/// and writes the outcome to Documents/verify.txt.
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
            for pace in Pace.allCases {
                let (phase, used) = play(index, pace: pace, audio: audio, progress: progress)
                ink = used
                switch phase {
                case .won(let stars):
                    outcomes.append("\(pace.label): \(stars)★")
                    if stars < 3 { failures += 1 }
                case .failed(let reason):
                    outcomes.append("\(pace.label): échec (\(reason))")
                    failures += 1
                default:
                    outcomes.append("\(pace.label): sans fin")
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

    /// How the simulated display hands out frames.
    private enum Pace: CaseIterable {
        case hz60, hz120, uneven

        var label: String {
            switch self {
            case .hz60: return "60 Hz"
            case .hz120: return "120 Hz"
            case .uneven: return "à-coups"
            }
        }

        /// Seconds between frame `k` and the next.
        func interval(_ k: Int) -> Double {
            switch self {
            case .hz60: return 1.0 / 60
            case .hz120: return 1.0 / 120
            case .uneven: return [1.0 / 120, 1.0 / 60, 1.0 / 90, 1.0 / 30, 1.0 / 120, 1.0 / 45, 1.0 / 60][(k * 5 + k / 7) % 7]
            }
        }
    }

    /// One run with simulated frames, stopped as soon as the marble wins or fails.
    private static func play(_ index: Int, pace: Pace, audio: TraceAudio, progress: TraceProgress) -> (Phase, Double) {
        let game = TraceGame(index: index, audio: audio, progress: progress)
        for stroke in Reference.solutions[index] { game.loadStroke(stroke.points) }
        game.release()
        var date = Date(timeIntervalSinceReferenceDate: 0)
        var frames = 0
        while game.phase == .running && frames < 120 * 30 {
            game.advance(to: date)
            date += pace.interval(frames)
            frames += 1
        }
        return (game.phase, game.inkUsed)
    }
}
